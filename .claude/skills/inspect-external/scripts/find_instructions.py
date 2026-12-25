#!/usr/bin/env python3
"""Find files and folders that may carry instructions for an AI, by name only. No file is opened.

usage: find_instructions.py <folder>...
exit codes: 0 = everything was checked (read the output for findings), 2 = some places could not be checked
"""
import os
import sys

# lower-case name -> kind
FILES = {
    "claude.md": "Claude", "claude.local.md": "Claude", "skill.md": "skill",
    "agents.md": "AGENTS", "agent.md": "AGENTS", "agents.override.md": "AGENTS",
    "gemini.md": "Gemini", "qwen.md": "Qwen", "copilot-instructions.md": "Copilot",
    ".cursorrules": "Cursor", ".windsurfrules": "Windsurf", ".clinerules": "Cline", ".roorules": "Roo",
    ".mcp.json": "MCP settings",
}
DIRS = {
    ".claude": "Claude", ".claude-plugin": "Claude plugin", ".agents": "AGENTS", ".codex": "Codex",
    ".gemini": "Gemini", ".cursor": "Cursor", ".windsurf": "Windsurf", ".clinerules": "Cline", ".roo": "Roo",
}
SUFFIXES = {".instructions.md": "Copilot", ".prompt.md": "Copilot", ".mdc": "Cursor"}
ARCHIVES = (".zip", ".tar", ".tgz", ".tar.gz", ".tar.xz", ".tar.bz2", ".whl", ".crate", ".jar")


def kind(name, is_dir):
    low = name.lower()
    if is_dir:
        return DIRS.get(low)
    return FILES.get(low) or next((k for s, k in SUFFIXES.items() if low.endswith(s)), None)


def safe(path):
    """Print a path on one line, even if the name hides line breaks, invisible characters or a long text."""
    text = "".join(c if c.isprintable() else "\\u{:04x}".format(ord(c)) for c in path)
    return text if len(text) <= 200 else text[:200] + "... (cut)"


def walked(root, link):
    """True when the link leads to a folder that this scan visits anyway, such as .venv/lib64 -> lib."""
    top, real = os.path.realpath(root), os.path.realpath(link)
    return real.startswith(top + os.sep) and ".git" not in os.path.relpath(real, top).split(os.sep)


def scan(root):
    found, errors, archives = [], [], 0
    if not os.path.isdir(root):
        return found, [root + " (no such folder)"], archives
    root = os.path.realpath(root) if os.path.islink(root) else root
    base = os.path.basename(os.path.abspath(root))
    if kind(base, True):
        found.append((kind(base, True), root + "/"))
    for here, dirs, files in os.walk(root, onerror=lambda e: errors.append(str(e.filename))):
        if ".git" in dirs:
            dirs.remove(".git")
        for name in dirs + files:
            path = os.path.join(here, name)
            k = kind(name, name in dirs)
            if k:
                found.append((k, path + ("/" if name in dirs else "")))
            if name in dirs and os.path.islink(path) and not walked(root, path):
                errors.append(path + " (symlink, not followed)")
            archives += name in files and name.lower().endswith(ARCHIVES)
    return found, errors, archives


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    incomplete = False
    for root in sys.argv[1:]:
        found, errors, archives = scan(root)
        print("== {}: {} found (by name only, not opened)".format(safe(root), len(found)))
        for k, path in sorted(found, key=lambda x: (x[1].rstrip("/").count("/"), x[1])):
            print("{}\t{}".format(k, safe(path)))
        if archives:
            print("archives not unpacked: {} (contents not checked)".format(archives))
        for e in errors:
            print("INCOMPLETE\t{}".format(safe(e)))
        incomplete = incomplete or bool(errors)
    sys.exit(2 if incomplete else 0)


if __name__ == "__main__":
    main()
