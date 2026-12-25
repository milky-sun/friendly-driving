#!/usr/bin/env python3
"""Task ledger tool for docs/tasks.md and docs/tasks-archive.md.

  ledger.py list                      doing, ready (in order), waiting, blocked, held for the next run, reports
  ledger.py show ID                   the whole text of one task
  ledger.py check                     verify the ledger; exit 1 on any violation
  ledger.py new TITLE --body B --accept A [--parent ID] [--origin O] [--order N] [--sot S] [--next-run]
  ledger.py start ID [--also]         open -> doing. One at a time; --also when another session works on another task
  ledger.py stop ID --note TEXT       doing -> open, with the reason
  ledger.py block ID --by WHAT... --note TEXT    WHAT: user | obs | env | a task ID
  ledger.py unblock ID --note TEXT [--by WHAT...]   WHAT has arrived. Needed when the task waits for several things
                                      or for a task; it stays blocked while something else is left
  ledger.py done ID --result TEXT     needs every child finished; frees the tasks waiting on it. Children held for the
                                      next run do not prevent it: they go on without a parent
  ledger.py drop ID --alternative A --reason R --revisit V
  ledger.py parent ID --to ID|none    move a task under another parent
  ledger.py order ID N                change the order
  ledger.py accept ID --text TEXT     set the acceptance, before the task is started (`—` = not written yet: cannot be started)
  ledger.py note ID --text TEXT       add a dated line, e.g. a ruling or a repair plan
  ledger.py run start|round|end       the run-tasks run: `start` refuses while another run is alive (--take-over if the user
                                      says it is dead); `round` leaves a sign of life and prints PAUSE when one was asked for
  ledger.py release                   a new run begins: make the tasks held by --next-run ready
  ledger.py reassign ID --title TITLE two tasks got the same ID (branches): give the one with this title a new ID
  ledger.py sweep                     move done / dropped tasks to the archive
  ledger.py renumber --width N [--apply]   rewrite IDs across the project (dry run by default)

The ID width lives in one place: the `id-width:` line of docs/tasks.md. IDs of any width are read.
A child is listed at the place of its parent, whatever its own order is.
Tasks form a tree: one parent at most, and a task never waits for a task above it.
Commands wait for each other, and nothing is written if the ledger was changed by hand in the meantime.
Blocking on `user` needs the question file pending-decision/<ID>-<k>.md to exist first.
pending-decision/report-<ID>-<k>.md is an after-the-fact report: it blocks nothing, and the user deletes it.
Exit codes: 0 ok, 1 violations found, 2 wrong usage or unreadable ledger (nothing written).
"""
import argparse
import datetime
import fcntl
import os
import re
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OPEN_FILE, ARCHIVE_FILE, PENDING_DIR = "docs/tasks.md", "docs/tasks-archive.md", "pending-decision"
STATUSES = ("open", "doing", "blocked", "done", "dropped")
FINISHED = ("done", "dropped")
WAITS = ("user", "obs", "env")
ORIGINS = ("design", "found", "review", "user")
NONE, NEXT_RUN = "—", "next-run"
ACTIVE_HEAD = ("## Active tasks", "## 未完了のタスク")  # the second form: ledgers made before 1.1.0
FINISHED_HEAD = ("## Finished", "## 完了", "## 済")
QUESTION, REPORT = re.compile(r"^T-(\d+)-\d+\.md$"), re.compile(r"^report-T-(\d+)-\d+\.md$")
HEADING = re.compile(r"^### T-(\d+) +(\S.*)$")
FIELD = re.compile(r"^- ([^\s:：][^:：]*?) ?[:：] ?(.*)$")
WIDTH = re.compile(r"^(- id-width: *)(\d+)\s*$", re.M)
ID = re.compile(r"(?:(?<![\w-])|(?<=\breport-))T-(\d+)(?![\w])")
SKIP_DIRS = {".git", "third_party", "reference", "node_modules", ".venv", "venv", "target", ".build", "Pods",
             "vendor", "__pycache__", ".claude", ".template"}  # the last two: from the template, compared with it later
SKIP_FILES = {"tools/ledger.py", "docs/ledger-format.md"}  # sample IDs, not references


class LedgerError(Exception):
    pass


class Task:
    def __init__(self, num, raw, title, lines, where):
        self.num, self.raw, self.title, self.lines, self.where = num, raw, title, lines, where

    def below(self, i):
        """Index after the indented lines under line i: a value may be a list that starts on the next line."""
        end = i + 1
        while end < len(self.lines) and self.lines[end].strip() and self.lines[end][0] in " \t":
            end += 1
        return end

    def get(self, *names):
        for i, line in enumerate(self.lines[1:], 1):
            m = FIELD.match(line)
            if m and m.group(1) in names:
                value = m.group(2).strip() or " ".join(x.strip() for x in self.lines[i + 1:self.below(i)])
                return value.strip("`").strip()
        return None

    @property
    def unwritten(self):
        return self.get("受入", "acceptance") == NONE

    def put(self, name, value, after="blockedBy"):
        """Set a field, or add it after another one. value=None removes it."""
        new = None if value is None else "- %s: %s" % (name, value)
        spot = 1
        for i, line in enumerate(self.lines[1:], 1):
            m = FIELD.match(line)
            if m and m.group(1) == name:
                end = i + 1 if m.group(2).strip() else self.below(i)  # a value on the next lines goes with it
                self.lines[i:end] = [] if new is None else [new]
                return
            if m and m.group(1) == after:
                spot = i + 1
        if new is not None:
            self.lines.insert(spot, new)

    def add(self, text):
        end = len(self.lines)
        while end > 1 and not self.lines[end - 1].strip():
            end -= 1
        self.lines.insert(end, "- " + one_line(text))

    @property
    def status(self):
        return self.get("status")

    @property
    def blockers(self):
        return [w.strip("`") for w in (self.get("blockedBy") or "").split() if w.strip("`") != NONE]

    @property
    def order(self):
        try:
            return (0, int(self.get("order") or ""))
        except ValueError:
            return (1, 0)


def one_line(text):
    text = " ".join(text.split())
    if not text:
        raise LedgerError("text must not be empty")
    return text


def number(text):
    m = re.match(r"^(?:T-)?(\d+)$", text)
    if not m:
        raise LedgerError("not a task ID: " + text)
    return int(m.group(1))


def write(path, text):
    """Replace a file in one step, so an interruption never leaves half a file."""
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".ledger-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, os.stat(path).st_mode & 0o777 if os.path.exists(path) else 0o644)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


class Ledger:
    def __init__(self, root):
        self.root = root
        self.parts, self.tasks, self.seen = {}, [], {}
        for rel in (OPEN_FILE, ARCHIVE_FILE):
            try:
                with open(os.path.join(root, rel), encoding="utf-8", newline="") as f:
                    text = f.read()
            except (OSError, UnicodeDecodeError) as e:
                raise LedgerError("cannot read %s: %s" % (rel, e))
            self.seen[rel] = text
            self.parts[rel] = self.split(text, rel)
        widths = WIDTH.findall(self.text(OPEN_FILE))
        if len(widths) != 1 or int(widths[0][1]) < 1:
            raise LedgerError("%s needs exactly one line '- id-width: <digits>'" % OPEN_FILE)
        self.width = int(widths[0][1])

    def split(self, text, rel):
        """A list of strings (plain lines) and Task objects, in file order."""
        parts, task, fence, opened = [], None, "", ""
        for line in text.split("\n"):
            mark = re.match(r"^\s*(`{3,})([^`]*)$", line)
            if mark and not fence:
                fence, opened = mark.group(1), "T-" + task.raw if task else "the text before the tasks"
            elif mark and len(mark.group(1)) >= len(fence) and not mark.group(2).strip():
                fence = ""
            m = None if fence else HEADING.match(line)
            if m:
                task = Task(int(m.group(1)), m.group(1), m.group(2), [line], rel)
                parts.append(task)
                self.tasks.append(task)
            elif not fence and re.match(r"^(#{1,3} |---\s*$)", line):
                if re.match(r"^### +T-", line):
                    raise LedgerError("%s: malformed task heading: %s" % (rel, line))
                task = None
                parts.append(line)
            elif task:
                task.lines.append(line)
            else:
                parts.append(line)
        if fence:  # everything below it would be read as text, and its IDs given out again
            raise LedgerError("%s: a ``` in %s is never closed" % (rel, opened))
        return parts

    def text(self, rel):
        return "\n".join("\n".join(p.lines) if isinstance(p, Task) else p for p in self.parts[rel])

    def save(self, *rels):
        for rel in rels:
            with open(os.path.join(self.root, rel), encoding="utf-8", newline="") as f:
                if f.read() != self.seen[rel]:
                    raise LedgerError("%s was changed by another program just now; nothing written, run the command again" % rel)
        for rel in rels:
            write(os.path.join(self.root, rel), self.text(rel))

    def id(self, num):
        return "T-" + str(num).zfill(self.width)

    def find(self, text):
        hits = [t for t in self.tasks if t.num == number(text)]
        if len(hits) != 1:
            raise LedgerError("%s: %d tasks have this ID%s" % (text, len(hits), "; see reassign" if hits else ""))
        return hits[0]

    def insert(self, rel, head, task):
        parts = self.parts[rel]
        spots = [i for i, p in enumerate(parts) if isinstance(p, str) and p.startswith(head)] if head else [len(parts) - 1]
        if len(spots) != 1:
            raise LedgerError("%s needs exactly one heading '%s'" % (rel, head[0]))
        i = spots[0] + 1
        while head and i < len(parts) and not (isinstance(parts[i], str) and parts[i].startswith("## ")):
            i += 1
        while i > 0 and isinstance(parts[i - 1], str) and not parts[i - 1].strip():
            i -= 1
        body = task.lines[:]
        while body and not body[-1].strip():
            body.pop()
        before = parts[i - 1] if i else ""
        gap = [] if isinstance(before, Task) and not before.lines[-1].strip() else [""]
        task.lines = body + ([""] if i < len(parts) and isinstance(parts[i], str) and parts[i].strip() else [])
        parts[i:i] = gap + [task]
        task.where = rel

    def remove(self, task):
        self.parts[task.where].remove(task)

    def decision_files(self, kind):
        """(file name, task number) of every question or report."""
        folder = os.path.join(self.root, PENDING_DIR)
        names = sorted(os.listdir(folder)) if os.path.isdir(folder) else []
        return [(n, int(m.group(1))) for n in names for m in [kind.match(n)] if m]

    def pending_files(self, num):
        return [n for n, owner in self.decision_files(QUESTION) if owner == num]

    def place(self, task):
        """Sort key: the orders from the topmost parent down to the task."""
        by, keys = {t.num: t for t in self.tasks}, []
        while task and len(keys) <= len(self.tasks):
            keys.append((task.order, task.num))
            up = task.get("parent") or ""
            task = by.get(number(up)) if re.match(r"^T-\d+$", up) else None
        return keys[::-1]

    def stray(self):
        """Text that a heading or a line of --- cut off from the task above it."""
        out, task, free = [], None, True
        for p in self.parts[OPEN_FILE]:
            if isinstance(p, Task):
                task, free = p, False
            elif p.startswith(ACTIVE_HEAD + FINISHED_HEAD):
                free = True
            elif re.match(r"^---\s*$", p):
                continue
            elif task and not free and p.strip():
                out.append("%s: a heading or --- cuts off the text below it; use #### or bold: %s" % (self.id(task.num), p[:40]))
                free = True
        return out

    def problems(self):
        out, seen = self.stray(), {}
        for rel in (OPEN_FILE, ARCHIVE_FILE):
            if re.search(r"^(<{7}|>{7}) ", self.text(rel), re.M):
                out.append("%s: conflict marks of a merge are left" % rel)
        for t in self.tasks:
            if t.num in seen:
                out.append("%s: duplicate ID (%s and %s); see reassign" % (self.id(t.num), seen[t.num].where, t.where))
            seen.setdefault(t.num, t)
        for t in self.tasks:
            def bad(msg):
                out.append("%s (%s): %s" % (self.id(t.num), t.where, msg))
            if len(t.raw) < self.width:
                bad("ID is shorter than id-width %d; run renumber" % self.width)
            names = [m.group(1) for m in map(FIELD.match, t.lines[1:]) if m]
            for name in ("status", "blockedBy", "order", "parent", "origin", "pending", "hold"):
                if names.count(name) > 1:
                    bad("field '%s' appears more than once" % name)
            if t.status not in STATUSES:
                bad("unknown status: %s" % t.status)
                continue
            if not t.get("受入", "acceptance"):
                bad("acceptance is missing or empty (`%s`: to be written before it is started)" % NONE)
            elif t.unwritten and t.status in ("doing", "done"):
                bad("acceptance is `%s`, but the task is %s" % (NONE, t.status))
            if t.get("origin") and t.get("origin") not in ORIGINS:
                bad("unknown origin: " + t.get("origin"))
            if t.get("hold") and (t.get("hold") != NEXT_RUN or t.status != "open"):
                bad("hold must be `%s`, and only on an open task" % NEXT_RUN)
            for w in t.blockers:
                if re.match(r"^T-\d+$", w):
                    other = seen.get(number(w))
                    if other is None:
                        bad("blockedBy names a missing task: " + w)
                    elif t.status not in FINISHED and other.status in FINISHED:
                        bad("blockedBy names a finished task: %s (%s)" % (w, other.status))
                elif w not in WAITS:
                    bad("unknown word in blockedBy: " + w)
            if t.status == "blocked" and not t.blockers:
                bad("blocked, but blockedBy is empty")
            if t.status in ("open", "doing") and t.blockers:
                bad("has a blocker, so status must be blocked")
            files = self.pending_files(t.num)
            if t.status == "blocked" and "user" in t.blockers and not files:
                bad("waits for the user, but no question file in %s/" % PENDING_DIR)
            if files and not (t.status == "blocked" and "user" in t.blockers):
                bad("question file left over: " + " ".join(files))
            if t.get("parent"):
                try:
                    parent = seen.get(number(t.get("parent")))
                except LedgerError:
                    parent = None
                if parent is None:
                    bad("parent is missing: " + t.get("parent"))
                elif parent.status in FINISHED and t.status not in FINISHED:
                    bad("parent %s is finished, but this child is not" % self.id(parent.num))
            if t.where == ARCHIVE_FILE:
                if t.status not in FINISHED:
                    bad("unfinished task in the archive")
                if not re.match(r"^\d{4}-\d{2}-\d{2}$", t.get("archived") or ""):
                    bad("archived date is missing")
            if t.status == "dropped" and not all(t.get(n) for n in ("alternative", "reason", "revisit")):
                bad("dropped needs alternative, reason and revisit")
        for n, owner in self.decision_files(QUESTION) + self.decision_files(REPORT):
            if owner not in seen:
                out.append("%s/%s: no such task" % (PENDING_DIR, n))
        out += self.cycles(seen, "blockedBy", lambda t: [number(w) for w in t.blockers if re.match(r"^T-\d+$", w)])
        out += self.cycles(seen, "parent", lambda t: [number(p) for p in [t.get("parent") or ""] if re.match(r"^T-\d+$", p)])
        if not any(" cycle among: " in line for line in out) and self.deadlock():
            out.append(self.deadlock())
        return out

    def deadlock(self):
        """A task finishes after what it waits for and after its children. Tasks that then need each other never finish."""
        live = {t.num: t for t in self.tasks if t.status not in FINISHED}
        kids = {}
        for t in live.values():
            if re.match(r"^T-\d+$", t.get("parent") or "") and not t.get("hold"):
                kids.setdefault(number(t.get("parent")), []).append(t.num)
        found = self.cycles(live, "waiting", lambda t: [number(w) for w in t.blockers if re.match(r"^T-\d+$", w)] + kids.get(t.num, []))
        return found[0] + ": a task cannot wait for a task above it" if found else None

    def cycles(self, seen, name, nexts):
        """Peel off tasks that nothing points at, or that point at nothing; what is left is in a cycle."""
        edges = {n: {x for x in nexts(t) if x in seen} for n, t in seen.items()}
        while True:
            targets = set().union(*edges.values()) if edges else set()
            loose = [n for n in edges if not edges[n] or n not in targets]
            if not loose:
                break
            for n in loose:
                del edges[n]
            for n in edges:
                edges[n] -= set(loose)
        return ["%s cycle among: %s" % (name, " ".join(self.id(n) for n in sorted(edges)))] if edges else []


def today():
    return datetime.date.today().isoformat()


def cmd_list(led, a):
    def show(title, tasks):
        print("%s (%d)" % (title, len(tasks)))
        for t in tasks:
            extra = "  <- " + " ".join(t.blockers) if t.blockers else ""
            up = "  parent " + t.get("parent") if t.get("parent") else ""
            print("  %s %s%s%s%s" % (self_id(led, t), t.title, up, extra, "  (acceptance not written yet)" if t.unwritten else ""))
    def self_id(led, t):
        return led.id(t.num)
    live = sorted((t for t in led.tasks if t.status not in FINISHED), key=led.place)
    unfinished = {number(t.get("parent")) for t in live if re.match(r"^T-\d+$", t.get("parent") or "") and not t.get("hold")}
    show("doing", [t for t in live if t.status == "doing"])
    free = [t for t in live if t.status == "open" and not t.get("hold")]
    show("ready", [t for t in free if t.num not in unfinished])
    show("waiting for children", [t for t in free if t.num in unfinished])
    show("blocked", [t for t in live if t.status == "blocked"])
    held = [t for t in live if t.get("hold")]
    if held:
        show("held for the next run", held)
    reports = led.decision_files(REPORT)
    if reports:
        print("reports for the user (%d)\n%s" % (len(reports), "\n".join("  %s/%s" % (PENDING_DIR, n) for n, _ in reports)))
    return report(led, quiet=True)


def report(led, quiet=False):
    bad = led.problems()
    for line in bad:
        print("VIOLATION " + line, file=sys.stderr)
    if bad or not quiet:
        print("checked %d tasks, %d violations" % (len(led.tasks), len(bad)), file=sys.stderr if bad else sys.stdout)
    return 1 if bad else 0


def cmd_show(led, a):
    t = led.find(a.id)
    print("\n".join(t.lines).rstrip() + "\n(in %s)" % t.where)


def cmd_check(led, a):
    return report(led)


def cmd_new(led, a):
    num = max([t.num for t in led.tasks] or [0]) + 1
    parent = led.find(a.parent) if a.parent else None
    if parent and parent.status in FINISHED:
        raise LedgerError("the parent is already finished")
    used = [t.order[1] for t in led.tasks if t.order[0] == 0]
    order = a.order if a.order is not None else max(used or [0]) + 1
    unordered = a.order is None and any(t.order[0] for t in led.tasks if t.status not in FINISHED)  # a number would put it before those
    lines = ["### %s %s" % (led.id(num), one_line(a.title)), "", "- status: `open`", "- blockedBy: `%s`" % NONE,
             ] + ([] if unordered else ["- order: %d" % order])
    if parent:
        lines.append("- parent: `%s`" % led.id(parent.num))
    lines += ["- origin: `%s`" % a.origin, "- body: " + one_line(a.body), "- acceptance: " + one_line(a.accept)]
    if a.next_run:
        lines.append("- hold: `%s`" % NEXT_RUN)
    if a.sot:
        lines.append("- SoT: " + one_line(a.sot))
    task = Task(num, str(num).zfill(led.width), a.title, lines, OPEN_FILE)
    led.insert(OPEN_FILE, ACTIVE_HEAD, task)
    led.tasks.append(task)
    led.save(OPEN_FILE)
    print(led.id(num))


def expect(task, *statuses):
    if task.status not in statuses:
        raise LedgerError("status is %s; this needs %s" % (task.status, " or ".join(statuses)))


def cmd_start(led, a):
    t = led.find(a.id)
    expect(t, "open")
    up = led.find(t.get("parent")) if t.get("parent") else None
    if up and up.status == "doing":
        raise LedgerError("put the parent back first: stop %s --note ..." % led.id(up.num))
    below = [x for x in led.tasks if x.get("parent") and number(x.get("parent")) == t.num and x.status not in FINISHED and not x.get("hold")]
    if below:
        raise LedgerError("its children come first: " + " ".join(led.id(x.num) for x in below))
    if t.unwritten:
        raise LedgerError("write the acceptance first: accept %s --text ..." % led.id(t.num))
    others = [x for x in led.tasks if x.status == "doing"]
    if others and not a.also:
        raise LedgerError("%s is doing; stop or finish it first (--also: another session works on it)" % led.id(others[0].num))
    t.put("status", "`doing`")
    t.put("hold", None)
    led.save(OPEN_FILE)


def cmd_stop(led, a):
    t = led.find(a.id)
    expect(t, "doing")
    t.put("status", "`open`")
    t.add("progress %s: %s" % (today(), one_line(a.note)))
    led.save(OPEN_FILE)


def cmd_block(led, a):
    t = led.find(a.id)
    expect(t, "open", "doing", "blocked")
    words = t.blockers[:]
    for w in a.by:
        if w not in WAITS:
            other = led.find(w)
            if other is t or other.status in FINISHED:
                raise LedgerError("cannot wait for " + w)
            w = led.id(other.num)
        if w not in words:
            words.append(w)
    if "user" in words:
        files = led.pending_files(t.num)
        if not files:
            raise LedgerError("write the question first: %s/%s-1.md" % (PENDING_DIR, led.id(t.num)))
        t.put("pending", " ".join("`%s`" % f for f in files))
    t.put("status", "`blocked`")
    t.put("hold", None)
    t.put("blockedBy", " ".join("`%s`" % w for w in words), after="status")
    t.add("progress %s: %s" % (today(), one_line(a.note)))
    if led.cycles({x.num: x for x in led.tasks}, "blockedBy",
                  lambda x: [number(w) for w in x.blockers if w.startswith("T-")]):
        raise LedgerError("this would make the tasks wait for each other")
    if led.deadlock():
        raise LedgerError("a task cannot wait for a task above it, directly or through others. If it needs a ruling asked "
                          "there, make the question a child task of its own and wait for that one")
    led.save(OPEN_FILE)


def cmd_unblock(led, a):
    t = led.find(a.id)
    expect(t, "blocked")
    if not a.by and (len(t.blockers) > 1 or t.blockers[0] not in WAITS):
        raise LedgerError("waits for %s; name what has arrived with --by" % " ".join(t.blockers))
    gone = [w if w in WAITS else led.id(number(w)) for w in a.by or t.blockers]
    if set(gone) - set(t.blockers):
        raise LedgerError("it does not wait for " + " ".join(sorted(set(gone) - set(t.blockers))))
    if "user" in gone:
        if led.pending_files(t.num):
            raise LedgerError("record the decision in the task, then delete: " + " ".join(led.pending_files(t.num)))
        t.put("pending", None)
    rest = [w for w in t.blockers if w not in gone]
    t.put("blockedBy", " ".join("`%s`" % w for w in rest) or "`%s`" % NONE)
    if rest:
        print("still blocked: " + " ".join(rest))
    else:
        t.put("status", "`open`")
    t.add("progress %s: %s" % (today(), one_line(a.note)))
    led.save(OPEN_FILE)


def finish(led, t):
    kids = [k for k in led.tasks if k.get("parent") and number(k.get("parent")) == t.num and k.status not in FINISHED]
    held = [k for k in kids if k.get("hold")]
    kids = [k for k in kids if k not in held]
    if kids:
        raise LedgerError("unfinished children: " + " ".join(led.id(k.num) for k in kids))
    if led.pending_files(t.num):
        raise LedgerError("question file left over: " + " ".join(led.pending_files(t.num)))
    for k in held:
        k.put("parent", None)
        k.add("progress %s: was under %s, which closed first" % (today(), led.id(t.num)))
        print("%s: goes on without a parent" % led.id(k.num))


def cmd_done(led, a):
    t = led.find(a.id)
    expect(t, "doing")
    finish(led, t)
    t.put("status", "`done`")
    t.add("result %s: %s" % (today(), one_line(a.result)))
    for w in led.tasks:
        mine = [b for b in w.blockers if b.startswith("T-") and number(b) == t.num]
        if mine and w.status == "blocked":
            rest = [b for b in w.blockers if b not in mine]
            w.put("blockedBy", " ".join("`%s`" % b for b in rest) or "`%s`" % NONE)
            if not rest:
                w.put("status", "`open`")
            print("%s: %s" % (led.id(w.num), "still blocked" if rest else "now ready"))
    led.save(OPEN_FILE)


def cmd_drop(led, a):
    t = led.find(a.id)
    expect(t, "open", "doing", "blocked")
    finish(led, t)
    waiting = [w for w in led.tasks if w.status == "blocked" and any(b.startswith("T-") and number(b) == t.num for b in w.blockers)]
    if waiting:
        raise LedgerError("other tasks wait for it: " + " ".join(led.id(w.num) for w in waiting))
    t.put("status", "`dropped`")
    t.put("hold", None)
    t.put("blockedBy", "`%s`" % NONE)
    t.put("pending", None)
    for name, value in (("revisit", a.revisit), ("reason", a.reason), ("alternative", a.alternative)):
        t.put(name, one_line(value))
    led.save(OPEN_FILE)


def cmd_parent(led, a):
    t = led.find(a.id)
    expect(t, "open", "doing", "blocked")
    if a.to == "none":
        t.put("parent", None)
    else:
        up = led.find(a.to)
        if up.status in FINISHED:
            raise LedgerError("the parent is already finished")
        t.put("parent", "`%s`" % led.id(up.num), after="order")
        if led.cycles({x.num: x for x in led.tasks}, "parent", lambda x: [number(x.get("parent"))] if x.get("parent") else []):
            raise LedgerError("this would make a task its own ancestor")
        if led.deadlock():
            raise LedgerError("it waits for a task above its new place")
    led.save(OPEN_FILE)


def cmd_order(led, a):
    t = led.find(a.id)
    expect(t, "open", "doing", "blocked")
    t.put("order", str(a.n))
    led.save(OPEN_FILE)


def cmd_note(led, a):
    t = led.find(a.id)
    expect(t, "open", "doing", "blocked")
    t.add("note %s: %s" % (today(), one_line(a.text)))
    led.save(OPEN_FILE)


def cmd_accept(led, a):
    t = led.find(a.id)
    expect(t, "open", "blocked")
    t.put("受入" if t.get("受入") else "acceptance", one_line(a.text), after="body")
    led.save(OPEN_FILE)


def cmd_run(led, a):
    folder = os.path.join(led.root, ".unattended")
    alive, stop = os.path.join(folder, "run-tasks.running"), os.path.join(folder, "run-tasks.stop")
    if a.what == "start" and os.path.exists(alive) and not a.take_over:
        raise LedgerError("a run is active; its last round began %d minutes ago. If the user says it is dead: --take-over"
                          % ((time.time() - os.path.getmtime(alive)) / 60))
    if a.what == "end":  # the second is the answer to whoever asked for a pause
        gone = (alive, stop)
    else:
        os.makedirs(folder, exist_ok=True)
        with open(alive, "w", encoding="utf-8") as f:
            f.write(datetime.datetime.now().astimezone().isoformat(timespec="seconds") + "\n")
        gone = (stop,) if a.what == "start" else ()
        if a.what == "round" and os.path.exists(stop):
            print("PAUSE was asked for: go to \"Pausing\"")
    for path in gone:
        if os.path.exists(path):
            os.remove(path)


def cmd_release(led, a):
    held = [t for t in led.tasks if t.get("hold")]
    for t in held:
        t.put("hold", None)
        print("%s: now open" % led.id(t.num))
    if held:
        led.save(OPEN_FILE)
    print("released %d tasks" % len(held))


def cmd_reassign(led, a):
    same = [t for t in led.tasks if t.num == number(a.id)]
    mine = [t for t in same if t.title.strip() == a.title.strip()]
    if len(same) < 2:
        raise LedgerError("only one task has this ID; nothing to do")
    if len(mine) != 1:
        raise LedgerError("%d of them have this title. If both are the same task (a sweep was interrupted), "
                          "delete the copy in %s by hand" % (len(mine), OPEN_FILE))
    t, num = mine[0], max(x.num for x in led.tasks) + 1
    old = led.id(t.num)
    t.num, t.raw = num, str(num).zfill(led.width)
    t.lines[0] = "### %s %s" % (led.id(num), t.title)
    t.add("progress %s: was %s until two tasks had that ID" % (today(), old))
    led.save(t.where)
    print(led.id(num))
    for rel, path in project_files(led.root):
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = [n for n, line in enumerate(f, 1) if any(int(m.group(1)) == number(old) for m in ID.finditer(line))]
        if lines or re.match(r"^(report-)?%s-" % old, os.path.basename(rel)):
            print("look whether this means %s now: %s %s" % (led.id(num), rel, " ".join("line %d" % n for n in lines[:10])))


def cmd_sweep(led, a):
    if report(led, quiet=True):
        raise LedgerError("fix the violations first")
    moved = [t for t in led.tasks if t.where == OPEN_FILE and t.status in FINISHED]
    for t in moved:
        led.remove(t)
        t.put("archived", today(), after="status")
        led.insert(ARCHIVE_FILE, None, t)
    # The archive goes first: a crash in between leaves a duplicate that check reports, never a lost task.
    if moved:
        led.save(ARCHIVE_FILE, OPEN_FILE)
    print("moved %d tasks" % len(moved))


def project_files(root):
    try:
        out = subprocess.run(["git", "-C", root, "ls-files", "-z", "-co", "--exclude-standard"],
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True).stdout
        names = [os.fsdecode(n) for n in out.split(b"\0") if n]
    except (OSError, subprocess.CalledProcessError):
        names = [os.path.relpath(os.path.join(d, f), root) for d, subs, fs in os.walk(root)
                 if not subs.__setitem__(slice(None), [s for s in subs if s not in SKIP_DIRS]) for f in fs]
    for rel in sorted(set(names)):
        path = os.path.join(root, rel)
        if rel not in SKIP_FILES and not SKIP_DIRS & set(rel.split(os.sep)[:-1]) and os.path.isfile(path) and not os.path.islink(path):
            yield rel, path


def cmd_renumber(led, a):
    if not 1 <= a.width <= 12:
        raise LedgerError("width must be 1 to 12")
    known, unknown, edits, moves = {t.num for t in led.tasks}, {}, [], []
    if len(known) != len(led.tasks):
        raise LedgerError("duplicate IDs; fix them first")

    for rel, path in project_files(led.root):
        with open(path, "rb") as f:
            raw = f.read()
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            continue
        if "\0" in text:
            continue
        ours = rel in (OPEN_FILE, ARCHIVE_FILE) or os.path.dirname(rel) == PENDING_DIR

        def swap(m):  # elsewhere, "T-2" may be the name of something else
            if int(m.group(1)) in known and (ours or len(m.group(1)) >= led.width):
                return "T-" + str(int(m.group(1))).zfill(a.width)
            unknown.setdefault(rel, set()).add(m.group(0))
            return m.group(0)
        new = re.sub(r"(?:(?<![\w-])|(?<=\breport-))T-n+(?![\w])", "T-" + "n" * a.width, ID.sub(swap, text))
        if rel == OPEN_FILE:
            new = WIDTH.sub(lambda m: m.group(1) + str(a.width), new)
        if new != text:
            edits.append((rel, path, text, new))
        m = re.match(r"^((?:report-)?)T-(\d+)(-\d+\.md)$", os.path.basename(rel))
        if m and int(m.group(2)) in known and os.path.dirname(rel) == PENDING_DIR:
            name = m.group(1) + "T-" + str(int(m.group(2))).zfill(a.width) + m.group(3)
            if name != os.path.basename(rel):
                dest = os.path.join(os.path.dirname(path), name)
                if os.path.lexists(dest):
                    raise LedgerError("already exists: " + name)
                moves.append((rel, path, dest))
    for rel, _, old, new in edits:
        n = sum(x != y for x, y in zip(old.split("\n"), new.split("\n")))
        print("%s: %d lines" % (rel, n))
    for rel, _, dest in moves:
        print("%s -> %s" % (rel, os.path.basename(dest)))
    for rel in sorted(unknown):
        print("left as is (not an ID of the ledger, or shorter than id-width) %s: %s" % (rel, " ".join(sorted(unknown[rel]))))
    if not a.apply:
        print("dry run: %d files, %d renames. Add --apply to write. Commit messages keep the old IDs." % (len(edits), len(moves)))
        return
    # Every step is safe to repeat: after an interruption, run the same command again.
    for _, path, _, new in edits:
        write(path, new)
    for _, path, dest in moves:
        os.rename(path, dest)
    print("rewrote %d files, renamed %d" % (len(edits), len(moves)))


def parser():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--root", default=ROOT, help=argparse.SUPPRESS)
    sub = p.add_subparsers(dest="cmd", required=True)

    def add(name, func, *texts, **kw):
        s = sub.add_parser(name)
        s.set_defaults(func=func)
        if kw.get("id", True):
            s.add_argument("id")
        for t in texts:
            s.add_argument("--" + t, required=True)
        return s
    add("list", cmd_list, id=False)
    add("show", cmd_show)
    add("check", cmd_check, id=False)
    s = add("new", cmd_new, "body", "accept", id=False)
    s.add_argument("title")
    s.add_argument("--parent")
    s.add_argument("--origin", choices=ORIGINS, default="found")
    s.add_argument("--order", type=int)
    s.add_argument("--sot")
    s.add_argument("--next-run", action="store_true")
    add("start", cmd_start).add_argument("--also", action="store_true")
    add("stop", cmd_stop, "note")
    add("block", cmd_block, "note").add_argument("--by", nargs="+", required=True)
    add("unblock", cmd_unblock, "note").add_argument("--by", nargs="+")
    add("done", cmd_done, "result")
    add("drop", cmd_drop, "alternative", "reason", "revisit")
    add("parent", cmd_parent, "to")
    add("order", cmd_order).add_argument("n", type=int)
    add("accept", cmd_accept, "text")
    add("note", cmd_note, "text")
    s = add("run", cmd_run, id=False)
    s.add_argument("what", choices=("start", "round", "end"))
    s.add_argument("--take-over", action="store_true")
    add("release", cmd_release, id=False)
    add("reassign", cmd_reassign, "title")
    add("sweep", cmd_sweep, id=False)
    s = add("renumber", cmd_renumber, id=False)
    s.add_argument("--width", type=int, required=True)
    s.add_argument("--apply", action="store_true")
    return p


def main(argv=None):
    a = parser().parse_args(argv)
    try:
        try:
            lock = os.open(os.path.join(a.root, "docs"), os.O_RDONLY)
        except OSError as e:
            raise LedgerError("cannot read docs: %s" % e)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX)  # from reading to writing; freed when this program ends in any way
            return a.func(Ledger(a.root), a) or 0
        finally:
            os.close(lock)
    except LedgerError as e:
        print("ERROR " + str(e).encode("utf-8", "replace").decode(), file=sys.stderr)
        return 2
    except UnicodeEncodeError:
        print("ERROR the text holds broken characters (not UTF-8); nothing was written", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
