#!/usr/bin/env python3
"""Stop personal names and secrets before they get into this project's files or commits.

  pii_gate.py                       Claude Code hook (.claude/settings.json): reads the tool call from stdin
  pii_gate.py pre-commit            git hook: the staged changes
  pii_gate.py commit-msg FILE       git hook: the commit message
  pii_gate.py post-merge            git hook: what a merge or pull brought in; it can only report
  pii_gate.py pre-push              git hook: the commits that no remote has yet, e.g. from before a name was added
  pii_gate.py init                  create .pii-names.ini if missing, and install the git hooks (tools/setup.py calls this)
  pii_gate.py add-names FILE        copy the names in FILE (one per line) into .pii-names.ini; prints only how many
  pii_gate.py scan [--history] [--all]   check every file of the project, e.g. after adding a name; or every commit.
                                    With --all each place is listed, not only the first ones and the number per file

The git hooks are what decides: they see exactly what git is about to record, however the command was written.
The Claude Code hook gives an earlier answer for files, checks the texts of PRs and issues, which no git hook sees, and
refuses to commit while the git hooks are missing or switched off. It guards against accidents, not against intent.
It covers only the project it lies in. The names come from .pii-names.ini in the project folder, which git must
never contain. Found values are never printed, only the place and the kind.
Two grades. Stopped: everything in the list (names, hosts, IP addresses), home folders of the user of this machine,
secrets, MAC addresses. The address of this repo itself (owner/repo of origin) is allowed. Only reported: other IP addresses and other home folders, because ordinary code is full of them.
The user of this machine is the login name, and each `git config pii.user NAME` (kept in .git/config, never in a file).
Only new lines are checked, so old text does not block work. Not checked: files git ignores, and external code in
third_party/ (only its README.md is), and binary files (archives, databases, encrypted files): those are named in a report. What
is binary is decided by the content, not by .gitattributes: there, anything could be called binary. PR texts are checked when they are
in the command or in a file it names; a web page or another program that sends text is not seen.
Folders of published material (papers) can be listed under [exempt]: names in the text of those files are let through. Everything else
is checked there too: hosts, secrets, home folders, and the names of the files.
In a git worktree the list of the main folder counts.
What `setup.py --check` says about this machine and the user accepts: `git config --add pii.accept gitleaks` (or hooks).
gitleaks is used for secrets if installed; otherwise a few well-known forms are recognized.
Exit codes: 0 nothing found, 1 found or could not check, 2 wrong usage.
"""
import collections
import functools
import getpass
import ipaddress
import json
import os
import re
import shutil
import subprocess
import sys
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
LIST = ".pii-names.ini"
CONTROL = bytes(b for b in range(1, 32) if not 7 <= b <= 15 and b != 27) + b"\x7f"  # no text encoding uses these; NUL is judged in decode
SAMPLE = """# Names that must not appear in the files, commits and PRs of this project.
# One per line. Lines starting with # or ; are comments. Never put this file under git.
# Upper and lower case are the same. "Ann Example" also finds ann_example, AnnExample and ann.example,
# but not "Example Ann" or "Example" alone: give those their own lines.

[allow]
# text that is allowed although a check finds it: a regular expression between slashes, e.g. /build-\d+/

# A section [exempt], above [names], takes folders with published material, one per line, e.g. reference/papers/
# Names in the text of the files there are let through, nothing else.

[hosts]
# host names, login names and IP addresses of real machines

[names]
# people, companies, accounts. If there is really nothing to keep out, write: none
"""
MY_HOME = "home folder of the user"
KINDS = {"names": "name in the list", "hosts": "host in the list"}
EXTERNAL, INVENTORY = "third_party" + os.sep, os.path.join("third_party", "README.md")
DOC_NETS = [ipaddress.ip_network(n) for n in ("192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24")]
CGNAT = ipaddress.ip_network("100.64.0.0/10")
WELL_KNOWN = {"1.1.1.1", "1.0.0.1", "8.8.8.8", "8.8.4.4", "169.254.169.254"}
BLOCKS = {"10.0.0.0", "172.16.0.0", "192.168.0.0", "169.254.0.0", "100.64.0.0"}  # names of whole ranges
V4 = re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?!\.?\d)")
VERSION_BEFORE = re.compile(r"(?:\bv|\bversion\W{0,4}|[=<>~!]= ?|\^)$", re.I)
V6 = re.compile(r"(?<![\w:.])(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}(?![\w:])")
V6_KNOWN = {"fe80::1", "2001:4860:4860::8888", "2001:4860:4860::8844", "2606:4700:4700::1111", "2606:4700:4700::1001"}
MAC = re.compile(r"(?<![\w:-])[0-9A-Fa-f]{2}([:-])(?:[0-9A-Fa-f]{2}\1){4}[0-9A-Fa-f]{2}(?![\w:-])")
# ordinary accounts of containers and examples are nobody's name
NOBODY = {"shared", "root", "runner", "user", "username", "name", "you", "me", "node", "app", "appuser", "vscode", "ubuntu", "ec2-user",
          "codespace", "linuxbrew", "jovyan"}
FOREIGN_HOME = re.compile(r"(?:(?<=://)|(?<=://file)|(?<![\w./~])|(?<=[A-Za-z]:))[/\\]+(?:mnt/[a-z]/)?(?:Users|home)[/\\]+([A-Za-z0-9_][\w.-]*)[/\\]")
SECRET_FILE = re.compile(r"(?:^|/)\.secret/|(?:^|/)(?:\.env(?:\.(?!example$|sample$|template$|dist$)[^/]*)?|[^/]+\.(?:pem|key|p12|pfx)|id_(?:rsa|dsa|ecdsa|ed25519)"
                         r"|\.netrc|\.pgpass)$", re.I)
URL_LOGIN = re.compile(r"\b[a-z][a-z0-9+.-]*://([^\s/:@]*):([^\s/@]+)@([\w.-]*)", re.I)
EXAMPLE_HOST = re.compile(r"(?:^|\.)(?:example(?:\.(?:com|net|org))?|test|invalid)$", re.I)  # reserved for documents and tests
PLACEHOLDER = re.compile(r"[<${*%]|x+$|(?:pass|password|pw|secret|changeme|example)$", re.I)
NOTES = []  # what is reported without stopping
PLACE_FOR_SECRETS = re.compile(r"(?:\.secret/|(?:.*/)?\.env(?:\.[^/]*)?$)")  # git ignores these; if one is added all the same, the commit stops
MEDIA = re.compile(r"\.(?:png|jpe?g|gif|ico|icns|webp|bmp|tiff?|woff2?|ttf|otf|eot|mp[34]|m4a|mov|wav|webm|pyc)$", re.I)
EVENTS = ("pre-commit", "commit-msg", "post-merge", "pre-push")
CONFIG_HOOKS = (2, 54)  # from this version on, git also runs hooks written in its config, next to those in a folder, each with its own input
TAILNET = re.compile(r"\b[\w-]+(?:\.[\w-]+)*\.ts\.net\b", re.I)
SECRET = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----|\bAGE-SECRET-KEY-|\bgh[pousr]_[A-Za-z0-9]{30,}|\bgithub_pat_\w{40,}"
                    r"|\bglpat-[\w-]{20,}|\bAKIA[0-9A-Z]{16}\b|\bAIza[\w-]{35}|\bxox[abprs]-[\w-]{10,}|\bsk-[\w-]{20,}")
COMMIT = re.compile(r"\bgit\b[^|;&\n]*?\s(?:commit|merge|push)\b")
HEREDOC = re.compile(r"(<<-?\s*(['\"]?)(\w+)\2[^\n]*)\n.*?^\s*\3\s*?$", re.S | re.M)
SENDS = re.compile(r"\bgit\b[^|;&\n]*?\s(?:push|tag)\b")
UNCHECKED = re.compile(r"--no-verify\b|core\.hookspath|\bcommit\b[^|;&\n]*\s-(?!u)[a-zA-Z]*n[a-zA-Z]*(?=\s|$)", re.I)
QUOTED = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"", re.S)
FORGE = re.compile(r"\b(?:gh\s+(?:pr|issue|release)|glab\s+(?:mr|issue|release))\s+(?:create|edit|comment|review|note|update|close|merge)\b"
                   r"|\b(?:gh|glab)\s+api\b|\bcurl\b[^\n]*(?:github|gitlab)", re.I)
TEXT_FILE = re.compile(r"(?:--(?:body|notes|message|description)-file|--input|--file|(?<=\s)-F)(?:\s+|=)(\"[^\"]+\"|'[^']+'|[^\s;&|]+)"
                       r"|(?:--data(?:-\w+)?|(?<=\s)-d)(?:\s+|=)(\"@[^\"]+\"|'@[^']+'|@[^\s;&|]+)")
DIRS = re.compile(r"(?:\bcd|\s-C)\s+(\"[^\"]+\"|'[^']+'|[^\s;&|]+)")


class Refused(Exception):
    """A command that would go around the check."""


def git(*args):
    try:
        return subprocess.run(["git", "-C", ROOT] + list(args), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    except OSError:
        return subprocess.CompletedProcess(args, 127, b"", b"")


def bytes_of(*args):
    r = git(*args)
    if r.returncode != 0:
        raise RuntimeError("git %s failed" % args[0])
    return r.stdout


def text_of(*args):
    return bytes_of(*args).decode("utf-8", "replace")


def list_path():
    """The list of this folder; in a git worktree, the one of the main folder."""
    common = git("rev-parse", "--git-common-dir").stdout.decode().strip()
    top = git("rev-parse", "--show-toplevel").stdout.decode().strip()
    if common and top:
        main = os.path.join(os.path.dirname(os.path.realpath(os.path.join(ROOT, common))), os.path.relpath(ROOT, os.path.realpath(top)), LIST)
        if os.path.exists(main):
            return main
    return os.path.join(ROOT, LIST)


class Rules:
    def __init__(self):
        self.words, self.allow, self.folders, self.missing, self.none = [], [], [], False, False
        try:
            login = getpass.getuser()
        except Exception:
            login = ""
        mine = [login, os.path.basename(os.path.expanduser("~"))] + git("config", "--get-all", "pii.user").stdout.decode("utf-8", "replace").split("\n")
        me = "|".join(re.escape(m) for m in sorted({m.strip().lower() for m in mine if m.strip()} - NOBODY)) or r"(?!)"
        # also the form in ~/.claude/projects/, where every / is a -
        self.my_home = re.compile(r"[/\\](?:Users|home)[/\\]+(?:%s)(?![\w-]|\.\w)|-(?:Users|home)-(?:%s)(?![A-Za-z0-9_])" % (me, me), re.I)
        self.my_login = re.compile(r"(?<![\w.+-])(?:%s)@" % me, re.I)
        try:
            with open(list_path(), encoding="utf-8-sig") as f:
                lines = f.read().splitlines()
        except FileNotFoundError:
            self.missing, lines = True, []
        own = re.search(r"[/:]([^/:]+/[^/]+?)(?:\.git)?/?$", git("config", "--get", "remote.origin.url").stdout.decode("utf-8", "replace").strip())
        if own:  # the address of this repo itself may be written: owner/repo
            self.allow.append(re.compile(r"(?<![\w.-])%s(?![\w-])" % re.escape(own.group(1)), re.I))
        section = None
        for n, line in enumerate(lines, 1):
            full = line.strip()
            line = re.split(r"\s[#;]", line)[0].strip() if not re.match(r"\s*[#;]", line) else ""
            if not line:
                continue
            m = re.match(r"^\[(\w+)\]$", line)
            if m:
                section = m.group(1).lower()
                if section not in ("names", "hosts", "allow", "exempt"):
                    raise RuntimeError("%s line %d: unknown section" % (LIST, n))
            elif section is None:
                raise RuntimeError("%s line %d: write it under [names], [hosts], [allow] or [exempt]" % (LIST, n))
            elif section == "allow":
                m = re.match(r"^/(.+)/(?:\s+[#;].*)?$", full)
                try:
                    self.allow.append(re.compile(m.group(1)))
                except (AttributeError, re.error):  # most likely a name in the wrong section
                    raise RuntimeError("%s line %d: [allow] takes regular expressions between slashes; names go under [names]" % (LIST, n))
            elif section == "exempt":
                if not line.endswith("/") or re.search(r"[*?\[\\]", line) or set(line[:-1].split("/")) & {"", ".", "..", "~"}:  # or a name in the wrong section
                    raise RuntimeError("%s line %d: [exempt] takes folders of this project that end with /; names go under [names]" % (LIST, n))
                self.folders.append(line)
            elif line == "none":
                self.none = True
            else:
                self.words.append((KINDS[section], self.pattern(line)))

    @staticmethod
    def pattern(word):
        word = unicodedata.normalize("NFKC", word)
        try:
            ipaddress.ip_address(word)
            return re.compile(r"(?<![\w.:])" + re.escape(word) + r"(?![\w:]|\.\d)", re.I)
        except ValueError:
            pass
        if word.isascii():  # a short word must not match inside a longer one
            parts = [re.escape(p) for p in re.split(r"[\s._-]+", word) if p] or [re.escape(word)]
            return re.compile(r"(?<![A-Za-z0-9])" + r"[\s._-]*".join(parts) + r"(?![A-Za-z0-9])", re.I)
        return re.compile(r"\s*".join(re.escape(c) for c in word if not c.isspace()), re.I)

    def rest(self, text):
        """The text without what [allow] permits."""
        for a in self.allow:
            text = a.sub(" ", text)
        return text

    def exempt(self, rel):
        return rel.startswith(tuple(self.folders))

    def file_name(self, name):
        return self.scan(name) + (["file that holds secrets"] if SECRET_FILE.search(self.rest(name)) else [])

    def scan(self, text, where=None, names=True):
        """The kinds that must be stopped. With `where`, the kinds that are only reported go to NOTES. names=False: in an exempt folder."""
        text = self.rest(text)
        wide = unicodedata.normalize("NFKC", text)
        found = {kind for kind, p in self.words if (names or kind != KINDS["names"]) and p.search(wide)}
        if any(bad_mac(m.group(0)) for m in MAC.finditer(text)):
            found.add("MAC address")
        if self.my_home.search(text):
            found.add(MY_HOME)
        if TAILNET.search(text):
            found.add("tailnet name")
        if SECRET.search(text) or any(login_in_url(m) for m in URL_LOGIN.finditer(text)):
            found.add("secret")
        if where and not found:
            if any(bad_v4(m.group(0), text[:m.start()]) for m in V4.finditer(text)) or any(bad_v6(m.group(0)) for m in V6.finditer(text)):
                NOTES.append(where + "  IP address that is not in the list")
            if any(m.group(1).lower() not in NOBODY for m in FOREIGN_HOME.finditer(text)):
                NOTES.append(where + "  path to a home folder")
            if self.my_login.search(text):
                NOTES.append(where + "  login name of the user")
        return sorted(found)


    def tally(self, text):
        """How often each word of the list, and each other kind, occurs. Tells whether an edit brought something new."""
        lines = [self.rest(l) for l in text.split("\n")]
        out = collections.Counter(kind for l in lines for kind in self.scan(l) if kind not in KINDS.values())
        for n, (kind, p) in enumerate(self.words):
            out[kind, n] = sum(len(p.findall(unicodedata.normalize("NFKC", l))) for l in lines)
        return +out


def login_in_url(m):
    user, password, host = m.groups()
    return len(password) > 3 and not PLACEHOLDER.match(password) and user != password and not EXAMPLE_HOST.search(host)


def bad_v4(value, before):
    try:
        ip = ipaddress.ip_address(value)
    except ValueError:
        return False
    if value in WELL_KNOWN or value in BLOCKS or ip.is_loopback or ip.is_unspecified or ip.is_multicast:
        return False
    if value.startswith("255.") or any(ip in n for n in DOC_NETS):
        return False
    if ip.is_private or ip in CGNAT:
        return True
    small = max(map(int, value.split("."))) <= 30  # mostly numbers of sections and versions
    return not small and not VERSION_BEFORE.search(before) and not value.endswith(".0.0")


def bad_v6(value):
    try:
        ip = ipaddress.ip_address(value)
    except ValueError:
        return False
    if value.lower() in V6_KNOWN or value.endswith("::") or ip in ipaddress.ip_network("2001:db8::/32"):
        return False
    return any(ip in ipaddress.ip_network(n) for n in ("2000::/3", "fc00::/7", "fe80::/10"))


def bad_mac(value):
    value = value.lower().replace("-", ":")
    return len(set(value.split(":"))) > 1 and not value.startswith("00:00:5e:00:53:")  # that range is for documents


def gitleaks_path():
    return shutil.which("gitleaks") or next((p for p in ("/opt/homebrew/bin/gitleaks",) if os.path.exists(p)), None)


def gitleaks(text):
    """The numbers of the lines with a secret; [0] when gitleaks does not say where."""
    exe = gitleaks_path()
    if not text or not exe:
        return []
    r = subprocess.run([exe, "stdin", "--redact=100", "--no-banner", "--exit-code", "42", "--report-format", "json", "--report-path", "-"], input=text.encode("utf-8", "replace"),
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300)
    if b"unknown command" in r.stderr:  # before 8.19 it cannot read stdin: as if it were not installed
        return []
    if r.returncode not in (0, 42):
        raise RuntimeError("gitleaks failed (exit code %d)" % r.returncode)
    if r.returncode == 0:
        return []
    try:
        return sorted({int(f["StartLine"]) for f in json.loads(r.stdout.decode("utf-8", "replace"))}) or [0]
    except (ValueError, KeyError, TypeError):
        return [0]


def read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def decode(data):
    """(text, is it surely read right). Binary data (archives, databases) gives no text: words of two letters would be found by chance."""
    if data[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return data.decode("utf-16", "replace"), True
    for name in ("iso2022_jp",) if b"\x1b$" in data else ("utf-8", "euc_jp", "cp932"):  # Japanese files from elsewhere
        try:
            return data.decode(name), b"\0" not in data
        except UnicodeDecodeError:
            if b"\0" in data:
                return "", False
    return data.decode("utf-8", "replace"), False


def scrambled(data):
    """Is this a binary file without a NUL, e.g. a small encrypted one? It has control characters of many kinds; text has none,
    whatever its encoding, or one or two kinds that separate fields."""
    kinds = [data.count(c) for c in CONTROL]
    return len(kinds) - kinds.count(0) >= 10 and sum(kinds) > len(data) * 0.02


def readable(raw):
    """What somebody could read in a line of a binary file: the whole line, or longer pieces, e.g. the author in a PDF or a key.
    Shorter ones are there by chance."""
    try:
        if len(raw) >= 8 and raw.translate(None, CONTROL + b"\0") == raw:
            return raw.decode("utf-8")
    except UnicodeDecodeError:
        pass
    return "\t".join(p.decode() for p in re.findall(rb"[ -~]{12,}", raw))


def skipped(rel):
    return rel.startswith(EXTERNAL) and rel != INVENTORY


def check_rows(rows, rules):
    """rows: (file, line number, text). Line 0: the text is the file name. Line -1: the file is not surely text."""
    rows = [r for r in rows if not skipped(r[0])]
    hits = ["%s: this list must never be committed" % name for name, n, _ in rows if n == 0 and os.path.basename(name) == LIST]
    shown = functools.lru_cache(None)(lambda name: "(a file whose name must not be shown)" if rules.scan(name) else name)
    for name, n, line in rows:
        if n == -1:
            if not MEDIA.search(name):
                NOTES.append("%s  not plain text, so its content was not checked, or not reliably" % shown(name))
            continue
        for k in rules.scan(line, "%s:%s" % (shown(name), n), not rules.exempt(name)) if n else rules.file_name(line):
            hits.append("%s:%s  %s" % (shown(name), n, k) if n else "file name  " + k)
    lines = [r for r in rows if r[1]]
    for n in gitleaks("\n".join(rules.rest(r[2]) for r in lines)):
        hits.append("%s:%s  secret (gitleaks)" % (shown(lines[n - 1][0]), lines[n - 1][1]) if 0 < n <= len(lines) else "secret (gitleaks)")
    return hits


def content_rows(name, data):
    text, sure = decode(data)
    if not sure and text and scrambled(data):
        return [(name, -1, "")] + [(name, n, readable(l)) for n, l in enumerate(data.split(b"\n"), 1)]
    return ([] if sure else [(name, -1, "")]) + [(name, n, l) for n, l in enumerate(text.split("\n"), 1)]


def path_in(l, side):
    """The path in a line of a diff, `b/x` or, when the name holds a quote, a backslash or a control character, `"b/x\\"y"`. "" for /dev/null."""
    l = l.rstrip("\t")  # git adds one after a name with a space; a tab in the name itself is written \\t
    if l == "/dev/null":
        return ""
    if l.startswith('"') and l.endswith('"'):
        named = {"a": "\a", "b": "\b", "t": "\t", "n": "\n", "v": "\v", "f": "\f", "r": "\r"}
        l = re.sub(r"\\([0-7]{3}|.)", lambda m: chr(int(m.group(1), 8)) if len(m.group(1)) == 3 else named.get(m.group(1), m.group(1)), l[1:-1])
    if not l.startswith(side + "/"):  # guessing would check it as if it were another file
        raise RuntimeError("cannot read the name of a file in the output of git")
    return l[2:]


def only_renamed(command, rules):
    """{old name: new name} of files that `git diff` finds renamed and otherwise unchanged, and that were checked in the old place too."""
    out = text_of(*command, "--relative", "-M100%", "--name-status", "--diff-filter=R", "-z").split("\0")
    return {old: new for old, new in zip(out[1::3], out[2::3]) if not skipped(old) and (rules.exempt(new) or not rules.exempt(old))}


def diff_rows(*command, rules):
    """Added lines and the names of the files below ROOT, from `git diff ...` or `git log -p ...`. A line that the same diff
    takes away elsewhere was only moved: it is no new text and is left out, wherever it went. What comes out of third_party/ or an exempt folder is new.
    --relative keeps it to this folder when the repo is larger."""
    out = bytes_of("-c", "core.quotepath=off", *command, "--relative", "-U0", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames",
                   "--src-prefix=a/", "--dst-prefix=b/")
    rows, path, line, body, commit, gone, renamed = [], "", 0, False, "", collections.Counter(), {}
    raws, unsure = collections.defaultdict(list), set()  # the added lines of each file, as they are; the files with lines that are not surely text
    if command[0] == "diff":
        names = text_of(*command, "--relative", "--name-only", "--diff-filter=ACR", "-z")
        rows = [(n, 0, n) for n in names.split("\0") if n]
        renamed = only_renamed(command, rules)
    for raw in out.split(b"\n"):
        l, sure = decode(raw)
        if l.startswith("\1"):  # see history_rows
            commit, body = " in commit " + l[1:], False
        elif l.startswith("diff --git "):
            body, path, deleted = False, "", False
        elif not body and l.startswith("deleted file mode "):
            deleted = True
        elif not body and l.startswith("--- "):
            path = path_in(l[4:], "a")  # stays the path when the file is deleted
        elif not body and l.startswith("+++ "):
            path = path_in(l[4:], "b") or path
            if commit and not deleted:
                rows.append((path, 0, path))
        elif not body and l.startswith("Binary files ") and not deleted:
            both = l[len("Binary files "):-len(" differ")]  # `/dev/null and b/x`, or `a/x and b/x`, where both halves are equally long
            path = path_in(both[len("/dev/null and "):] if both.startswith("/dev/null and ") else both[(len(both) - 5) // 2 + 5:], "b")
            if "--cached" not in command:
                rows += [(path, 0, path), (path, -1, "")]
            elif path not in renamed.values():
                rows += content_rows(path, bytes_of("show", ":./" + path))
        elif l.startswith("@@ "):
            body, line = True, int(re.search(r"\+(\d+)", l).group(1))
        elif body and (path in renamed if l.startswith("-") else path in renamed.values()):
            pass  # nothing new, and nothing that is gone
        elif body and l.startswith("+"):
            rows += ([] if sure else [(path, -1, "")]) + [(path, "%d%s" % (line, commit), l[1:], raw[1:])]
            raws[path, commit].append(raw[1:])
            if not sure:
                unsure.add((path, commit))
            line += 1
        elif body and l.startswith("-") and not skipped(path):
            gone[commit, rules.exempt(path), l[1:]] += 1
    binary, out = {key for key in unsure if scrambled(b"\n".join(raws[key]))}, []
    for row in rows:
        if len(row) == 4:
            commit = re.match(r"\d+(.*)", row[1]).group(1)
            moved = next((key for key in ((commit, True, row[2]), (commit, False, row[2])) if gone[key] > 0 and (rules.exempt(row[0]) or not key[1])), None)
            if moved:
                gone[moved] -= 1
                continue
            if (row[0], commit) in binary:
                row = (row[0], row[1], readable(row[3]))
        out.append(row[:3])
    return out


def history_rows(*commits, rules):
    rows, commit = [], ""
    for l in text_of("log", "--format=%x01%h%n%B", *commits).split("\n"):
        if l.startswith("\1"):
            commit = l[1:]
        else:
            rows.append(("commit message", "in " + commit, l))
    return rows + diff_rows("log", "-p", "--format=%x01%h", *commits, rules=rules)


def file_rows(names):
    for name in names:
        yield name, 0, name
        path = os.path.join(ROOT, name)
        if not os.path.islink(path) and os.path.isfile(path):
            with open(path, "rb") as f:
                yield from content_rows(name, f.read())


def check_write(tool, given, cwd):
    raw = given.get("file_path") or given.get("notebook_path")
    if not raw:
        return []
    path = os.path.realpath(os.path.join(cwd, os.path.expanduser(raw)))
    rel = os.path.relpath(path, ROOT)
    if rel.startswith("..") or rel == LIST or skipped(rel) or rel.startswith(".git" + os.sep) or PLACE_FOR_SECRETS.match(rel) \
            or git("check-ignore", "-q", path).returncode == 0:
        return []
    rules = Rules()
    hits = [] if os.path.exists(path) else ["a file name  " + k for k in rules.file_name(rel)]
    if tool == "Write":
        before, after = read(path), given.get("content") or ""
    elif tool == "Edit":
        before, after = given.get("old_string") or "", given.get("new_string") or ""
    else:
        before, after = "", given.get("new_source") or ""
    old = collections.Counter(before.split("\n"))
    new = None  # in an Edit, a line rewritten with the same name in it is not new
    if tool == "Edit":
        new = {k[0] if isinstance(k, tuple) else k for k in rules.tally(after) - rules.tally(before)}
    added = []
    for n, line in enumerate(after.split("\n"), 1):
        if old[line] > 0:
            old[line] -= 1
            continue
        added.append(line)
        # In an Edit, rewriting a line that already had it is not new
        hits += ["%s (line %d of the new text)  %s" % (rel, n, kind) for kind in rules.scan(line, "%s (line %d of the new text)" % (rel, n), not rules.exempt(rel))
                 if new is None or kind in new]
    return hits + (["%s  secret (gitleaks)" % rel] if gitleaks(rules.rest("\n".join(added))) else [])


def segment(command, start):
    """The part of a shell command from `start` to its end: an unquoted ; | & or line end."""
    quote, i = "", start
    while i < len(command):
        c = command[i]
        if c == "\\" and quote != "'":
            i += 1
        elif quote:
            quote = "" if c == quote else quote
        elif c in "'\"":
            quote = c
        elif c in ";|&\n":
            break
        i += 1
    return command[start:i]


def check_command(command, cwd):
    plain = QUOTED.sub('""', HEREDOC.sub(r"\1", command))  # texts in quotes and in <<EOF are not commands
    commits, sends = COMMIT.search(plain), SENDS.search(plain) or FORGE.search(command)
    if not commits and not sends:
        return []
    top = git("rev-parse", "--show-toplevel").stdout.decode().strip()
    places = [cwd] + [os.path.join(cwd, os.path.expanduser(os.path.expandvars(d.strip("\"'")))) for d in DIRS.findall(command)]
    home = os.path.realpath(top or ROOT)
    if not any((os.path.realpath(p) + os.sep).startswith(home + os.sep) for p in places):
        return []
    if commits:
        if UNCHECKED.search(plain):
            raise Refused("this would switch the git hooks off, and they are what checks a commit. Do that only when the user says so. "
                          "If only the message mentions it: write the message into a file and use `git commit -F FILE`")
        state = hooks()
        if state in ("absent", "no repo"):
            raise Refused("the git hooks that check commits are not installed here. In commands of their own, first: %spython3 tools/setup.py"
                          % ("git init; " if state == "no repo" else ""))
    rules, hits = Rules(), []
    if commits and state == "impossible":  # then this is all that can be done; files made by this same command are not seen
        rows = diff_rows("diff", "--cached", rules=rules) + diff_rows("diff", rules=rules)
        hits += check_rows(rows + (history_rows("HEAD", "--not", "--remotes", rules=rules) if "push" in commits.group(0) else []), rules)
    if sends or hits or (commits and state == "impossible"):
        where = "the command text"
        hits += [where + "  " + k for k in rules.scan(DIRS.sub(" ", command)) if k != MY_HOME]  # a path in a command is not a text
        for m in FORGE.finditer(command):
            part = segment(command, m.start())
            hits += [where + "  " + k for k in rules.scan(TEXT_FILE.sub(" ", part), where) if k == MY_HOME]
            for f in TEXT_FILE.finditer(part):
                hits += check_text_file((f.group(1) or f.group(2)).strip("\"'"), command, places, rules)
    return hits


def check_text_file(name, command, places, rules):
    """A text that leaves this machine from a file, e.g. gh pr create --body-file FILE."""
    if "=" in name:  # gh api -F key=@FILE; without @ the value is in the command itself
        name = name.split("=", 1)[1]
        if not name.startswith("@"):
            return []
    name = name.lstrip("@")
    if name in ("", "-"):
        return []
    paths = [os.path.join(p, os.path.expanduser(os.path.expandvars(name))) for p in places]
    path = next((p for p in paths if os.path.isfile(p)), None)
    if not path:  # written by this same command: its text is in the command and was checked there
        return [] if re.search(r">\s*[\"']?" + re.escape(name), command) else \
            ["the file with the text could not be read before the command runs; write it first, in a command of its own"]
    text = read(path)
    return ["the file with the text:%d  %s" % (n, k) for n, l in enumerate(text.split("\n"), 1)
            for k in rules.scan(l, "the file with the text:%d" % n)] \
        + (["the file with the text  secret (gitleaks)"] if gitleaks(rules.rest(text)) else [])


def report(hits, everything=False):
    hits = list(dict.fromkeys(hits))
    more = []
    if len(hits) > 30 and not everything:
        files = collections.Counter(re.split(r":\d+| +", h)[0] for h in hits).most_common()
        more = ["... and %d more. In all:" % (len(hits) - 30)] + ["%6d  %s" % (n, f) for f, n in files[:30]] + ["..."] * (len(files) > 30)
    return ("pii_gate: this must not be written here (values are not shown)\n  " + "\n  ".join((hits if everything else hits[:30]) + more)
            + "\nName people by role and machines by alias; write paths relative or with ~; keep secrets outside git."
              "\nChange [allow] or [exempt] in " + LIST + ", or go around this check, only when the user says so.")


def reported(everything=False):
    lines = list(dict.fromkeys(NOTES))
    more = []
    if len(lines) > 10 and not everything:  # by file and kind, so that one address in a note is not lost among a hundred in the tests
        files = collections.Counter(re.sub(r":\d+(?=  )", "", n) for n in lines).most_common()[::-1]
        more = ["... and %d more. In all:" % (len(lines) - 10)] + ["%6d  %s" % (n, f) for f, n in files[:60]] + ["..."] * (len(files) > 60)
    return ("pii_gate: not stopped, but look at it (values are not shown)\n  " + "\n  ".join((lines if everything else lines[:10]) + more)
            + "\nIf it belongs to a real machine or person, replace it and tell the user, who can add it to " + LIST + ".") if lines else ""


def git_hook(args):
    everything, args = args[0] == "scan" and "--all" in args, [a for a in args if a != "--all"]
    try:
        rules = Rules()
        if args[0] == "commit-msg":
            lines = read(args[1]).split("\n# ------------------------ >8")[0].rstrip("\n").split("\n")
            notes = len(lines)  # git's own notes in the editor: the block of # lines at the end. With -m git keeps such lines
            while notes > 1 and lines[notes - 1].startswith("#"):
                notes -= 1
            if len(lines) - notes >= 3:
                lines = lines[:notes]
            hits = ["commit message:%d  %s" % (n, k) for n, l in enumerate(lines, 1)
                    for k in rules.scan(l, "commit message:%d" % n)]
        elif args[0] == "scan" and "--history" in args:
            hits = check_rows(history_rows("--all", rules=rules), rules)
        elif args[0] == "pre-push":
            hits = check_push(rules)
            NOTES.clear()  # they were shown at the commit
        elif args[0] == "post-merge":
            hits = check_rows(diff_rows("diff", "ORIG_HEAD", "HEAD", rules=rules), rules)
        elif args[0] == "scan":
            r = git("ls-files", "-co", "--exclude-standard", "-z")
            names = r.stdout.decode("utf-8", "replace").split("\0") if r.returncode == 0 else \
                [os.path.relpath(os.path.join(d, f), ROOT) for d, _, fs in os.walk(ROOT) for f in fs if f != LIST]
            names = [n for n in names if not PLACE_FOR_SECRETS.match(n)] if r.returncode else names
            names = sorted(n for n in set(names) if n and os.path.exists(os.path.join(ROOT, n)))
            hits = check_rows(file_rows(names), rules)
            free = sum(map(rules.exempt, names))
            if free:
                print("names were not looked for in %d files: their folders are under [exempt] in %s" % (free, LIST))
        else:
            hits = check_rows(diff_rows("diff", "--cached", rules=rules), rules)
            if not rules.words and not rules.none:
                print("pii_gate: %s has no names, so names were not checked" % LIST, file=sys.stderr)
    except Exception as e:  # a check that could not run is not a pass
        hits = ["could not check: %s: %s" % (type(e).__name__, e)]
    if reported():
        print(reported(everything), file=sys.stderr)
    if hits:
        print(report(hits, everything), file=sys.stderr)
        if args[0] == "scan" and not everything:
            print("Each place, not only the first: the same command with --all", file=sys.stderr)
        if args[0] in ("pre-push", "post-merge") or "--history" in args:
            print("This is in commits already. Correct the files in a new commit; whether to rewrite the history%s is for the user to say."
                  % (" before anything is pushed" if args[0] == "pre-push" else ""), file=sys.stderr)
    elif args[0] == "scan":
        print("nothing found" + ("" if rules.words else " (no names in the list)"))
    return 1 if hits else 0


def check_push(rules):
    hits, tips, known = [], [], []
    for line in sys.stdin.read().splitlines():
        _, sha, ref, remote = (line.split() + [""] * 4)[:4]
        if sha.strip("0"):
            tips.append(sha)
            hits += ["the branch name  " + k for k in rules.scan(ref)]
        if remote.strip("0") and git("cat-file", "-e", remote).returncode == 0:
            known.append(remote)
    return hits + (check_rows(history_rows(*tips, "--not", "--remotes", *known, rules=rules), rules) if tips else [])


def hook_line(name):
    return 'if [ -f tools/pii_gate.py ]; then python3 tools/pii_gate.py %s "$@" || exit 1; fi' % name


def hook_config(name):
    return (("hook.project-pii-%s.event" % name, name),
            ("hook.project-pii-%s.command" % name, 'f() { [ ! -f tools/pii_gate.py ] || python3 tools/pii_gate.py %s "$@"; }; f' % name))


def hooks():
    """ready / absent (tools/setup.py installs them) / impossible (nested, or a shared folder with an older git) / no repo"""
    folder, own = hook_folder()
    if not folder:
        return "impossible" if git("rev-parse", "--show-toplevel").stdout else "no repo"
    if not own and not config_hooks_work():
        return "impossible"
    return "ready" if all(own and hook_line(n) in read(os.path.join(folder, n)) or in_config(n) for n in EVENTS) else "absent"


def config_hooks_work():
    m = re.search(r"(\d+)\.(\d+)", git("--version").stdout.decode())
    return bool(m) and (int(m.group(1)), int(m.group(2))) >= CONFIG_HOOKS


def in_config(name):
    return config_hooks_work() and all(git("config", "--local", k).stdout.decode().strip() == v for k, v in hook_config(name))


def put_in_config(name):
    for key, value in hook_config(name):
        text_of("config", "--local", key, value)


def hook_folder():
    """(folder, is it this repo's own), or (None, False) when this project is not the top of a git repo."""
    top = git("rev-parse", "--show-toplevel").stdout.decode().strip()
    if not top or os.path.realpath(top) != ROOT:
        return None, False
    folder = os.path.realpath(os.path.join(ROOT, text_of("rev-parse", "--git-path", "hooks").strip()))
    own = os.path.realpath(os.path.join(ROOT, text_of("rev-parse", "--git-common-dir").strip()))
    return folder, any((folder + os.sep).startswith(p + os.sep) for p in (own, ROOT))


def missing():
    """What keeps the check from working fully here, one short text each."""
    out = []
    rules = Rules()
    if not rules.words and not rules.none:
        out.append("no names in %s, so names are not checked" % LIST)
    accepted = set(git("config", "--get-all", "pii.accept").stdout.decode().split())
    state = hooks()
    if state == "absent":
        out.append("the git hooks are not installed, or not all of them")
    elif state == "impossible" and hook_folder()[0] and "hooks" not in accepted:
        out.append("git takes its hooks from a folder shared with other repos (core.hooksPath) and is older than %d.%d, so commits made "
                   "outside Claude are not checked (to accept that: git config --add pii.accept hooks)" % CONFIG_HOOKS)
    if not gitleaks_path() and "gitleaks" not in accepted:
        out.append("gitleaks is not installed, so only well-known forms of secrets are found "
                   "(to accept that: git config --add pii.accept gitleaks)")
    return out


def init():
    path, result = list_path(), 0
    if not os.path.exists(path):
        with open(path, "x", encoding="utf-8") as f:
            f.write(SAMPLE)
        os.chmod(path, 0o600)
        print("created " + LIST)
    folder, own = hook_folder()
    if not folder:
        print("git hooks not installed: this folder is not the top of a git repo. Run this again after `git init`")
        return 0
    if not own:  # a folder shared with other repos is not touched; newer versions of git can take hooks from the config of this repo
        if hooks() == "impossible":
            print("git hooks not installed: git takes them from a folder shared with other repos (core.hooksPath), which was not touched. "
                  "Git %d.%d or newer could run them next to the shared ones" % CONFIG_HOOKS)
            return 0
        for name in EVENTS:
            put_in_config(name)
        print("installed the hooks in the git config of this repo; the shared ones keep running")
        return 0
    os.makedirs(folder, exist_ok=True)
    for name in EVENTS:
        hook, line = os.path.join(folder, name), hook_line(name)
        if os.path.lexists(hook):
            if line in read(hook) or in_config(name):
                continue
            if config_hooks_work():
                put_in_config(name)
                print("installed %s in the git config of this repo; the hook that was there stays and keeps running" % name)
            else:
                print("%s exists already and was not changed. Add this line directly below its first line: %s%s" % (name, line, "" if name != "pre-push"
                      else "  - git gives this hook the list of commits only once: if the old hook reads it too (git-lfs does), both need a copy"))
                result = 1
            continue
        if in_config(name):
            continue
        with open(hook, "x", encoding="utf-8") as f:
            f.write("#!/bin/sh\n" + line + "\n")
        os.chmod(hook, 0o755)
        print("installed " + name)
    return result


def add_names(source):
    path, line_of = list_path(), {}
    if git("rev-parse", "--is-inside-work-tree").stdout.strip() == b"true" and git("check-ignore", "-q", path).returncode != 0:
        print("nothing was copied: git does not ignore %s yet. Add it to .gitignore first" % LIST)
        return 1
    with open(source, encoding="utf-8-sig") as f:
        for n, word in enumerate(f.read().splitlines(), 1):
            word = word.strip()
            if word and not re.match(r"[#;]", word):
                if re.match(r"\[|none$", word) or re.search(r"\s[#;]", word):
                    print("nothing was copied: line %d of the source would not be read as a name" % n)
                    return 1
                line_of.setdefault(word, n)
    old = read(path) if os.path.exists(path) else SAMPLE
    there = {l.strip() for l in old.splitlines()}
    new = [w for w in line_of if w not in there]
    if new:
        sections = re.findall(r"^\s*\[(\w+)\]\s*$", old, re.M)
        text = old.rstrip("\n") + "\n" + ("" if sections and sections[-1].lower() == "names" else "\n[names]\n") + "\n".join(new) + "\n"
        with open(os.open(path + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(path + ".new", path)
    Rules()  # can it be read?
    print("%d names copied, %d were there already" % (len(new), len(line_of) - len(new)))
    return 0


def claude_hook():
    try:
        data = json.load(sys.stdin)
        tool, given = data.get("tool_name", ""), data.get("tool_input") or {}
        cwd = data.get("cwd") or os.getcwd()
        hits = check_command(given.get("command") or "", cwd) if tool == "Bash" else check_write(tool, given, cwd)
        why = report(hits) if hits else None
    except Refused as e:
        why = "pii_gate: %s." % e
    except Exception as e:  # a check that could not run is not a pass
        why = report(["could not check: %s: %s" % (type(e).__name__, e)])
    if why:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": why}}))
    elif reported():
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": reported()}}))
    return 0


def main(args):
    if not args:
        return claude_hook()
    if args == ["init"]:
        return init()
    if len(args) == 2 and args[0] == "add-names":
        return add_names(args[1])
    if args == ["pre-commit"] or (args[0] == "scan" and sorted(args[1:]) in ([], ["--all"], ["--history"], ["--all", "--history"])) or (args[0] == "commit-msg" and len(args) == 2) \
            or args[0] in ("post-merge", "pre-push"):
        return git_hook(args)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
