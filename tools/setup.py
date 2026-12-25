#!/usr/bin/env python3
"""Prepare this copy of the project on this machine. Safe to run again at any time.

  setup.py           the place of auto-memory, the list of names and the git hooks (tools/pii_gate.py init)
  setup.py --check   hook at the start of a session (.claude/settings.json): one message if something is missing

Run it after `git init`, after a clone and after moving the folder. These things differ between machines, so git does
not carry them: .claude/settings.local.json, .pii-names.ini and the hooks inside .git.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import external_skills  # noqa: E402
import pii_gate  # noqa: E402

ROOT = pii_gate.ROOT
LOCAL, KEY = os.path.join(ROOT, ".claude", "settings.local.json"), "autoMemoryDirectory"


def read_local():
    if not os.path.exists(LOCAL):
        return {}
    with open(LOCAL, encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError("not a JSON object")
    return data


def memory_is_set():
    value = read_local().get(KEY)
    if not value:
        return False
    path = os.path.realpath(os.path.expanduser(value))
    common = pii_gate.git("rev-parse", "--git-common-dir").stdout.decode().strip()
    main = os.path.dirname(os.path.realpath(os.path.join(ROOT, common))) if common else ROOT  # a worktree may use the main folder's
    return path in (os.path.join(ROOT, "memory"), os.path.join(main, "memory"))


def set_memory():
    data, home, path = read_local(), os.path.realpath(os.path.expanduser("~")), os.path.join(ROOT, "memory")
    data[KEY] = "~" + path[len(home):] if path.startswith(home + os.sep) else path  # it must not be relative
    os.makedirs(os.path.dirname(LOCAL), exist_ok=True)
    with open(LOCAL + ".new", "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(LOCAL + ".new", LOCAL)
    print("auto-memory: memory/ of this folder (from the next session on)")


def place():
    """What is wrong with where the folder lies."""
    out = []
    top = pii_gate.git("rev-parse", "--show-toplevel").stdout.decode().strip()
    if not top:
        out.append("it is not a git repo, so commits are not checked and run-tasks cannot save (ask the user whether to run `git init`)")
    elif os.path.realpath(top) != ROOT:
        out.append("it lies inside a larger git repo, so its git hooks cannot be installed and commits made outside Claude are not checked; a project should be a repo of its own")
    if external_skills.is_external(ROOT, external_skills.external_names()):
        out.append("it lies below a folder whose name is excluded in claudeMdExcludes, so its CLAUDE.md is not loaded; move it")
    return out


def check():
    try:
        out = place() + pii_gate.missing()
        if not memory_is_set():
            out.append("auto-memory does not go to memory/ of this folder")
    except Exception as e:
        out = ["could not check: %s: %s" % (type(e).__name__, e)]
    if out:
        text = "This copy of the project is not fully set up: " + "; ".join(out) + ". Run python3 tools/setup.py" \
            + (" and write the names into .pii-names.ini (or the word none)" if any("names" in o for o in out) else "") + "."
        print(json.dumps({"systemMessage": text, "hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext":
                          text + " Tell the user once. Never fill in names yourself."}}))
    return 0


def main(args):
    if args == ["--check"]:
        return check()
    if args:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        if not memory_is_set():
            set_memory()
    except ValueError as e:
        print(".claude/settings.local.json cannot be read and was not changed: %s" % e, file=sys.stderr)
        return 1
    return pii_gate.init()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
