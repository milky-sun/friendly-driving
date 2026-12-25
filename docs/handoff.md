# Entry point for resuming — find the state from here

> **Always resume a session from this file.** 〈user ruling 2026-12-24〉
> **Read both this file and the records left by Claude's own mechanisms.** This file only decides how things are placed inside the project. It does not change Claude's mechanisms (auto-memory, agent memory, session records, resumed or summarized conversations).
> It says only *where to look*. A copy of the state would disagree as soon as the original changes.

## Resuming, in this order

| What you want to know | Where to look |
| --- | --- |
| What is being built | "Overview" in [`../CLAUDE.md`](../CLAUDE.md) |
| What Claude recorded earlier | [`../memory/MEMORY.md`](../memory/MEMORY.md) and what it points to; also session records by an agent and the summary of a resumed conversation, if any |
| Unfinished changes | `git status --short`, `git stash list`, `git worktree list` |
| Recent changes | `git log --oneline -20` |
| Current and next tasks | the ledger, see below |
| Questions waiting for the user, and reports | `ls pending-decision/` |
| Is this copy set up on this machine? | the message at the start of the session, or `python3 tools/setup.py --check` (no output: yes) |
| Jobs running without a session | `ls .unattended/` and `status` of the `unattended-work` skill |
| Acceptance and results of finished tasks | search [`tasks-archive.md`](tasks-archive.md) for `T-nnnnnn` |
| Details of an earlier conversation | normally not needed. If so, search Claude Code's records (`~/.claude/projects/`); if older ones are kept elsewhere on this machine, ask the user where |

**The ledger**: run this. Look at `doing` first; otherwise start from the top of `ready`. On `VIOLATION`, correct the ledger first.

```bash
python3 tools/ledger.py list
```

Claude's records were true when written. If they disagree with the present state, trust git and the ledger, and correct the old memory.
Before starting, check that `doing` agrees with git. If not, git is right; correct the ledger.

## Ending a session

Do not add to this file. Everything has its own place:

| What | Where |
| --- | --- |
| State of a task, why it stopped, what comes next | the task in `docs/tasks.md` (new work: a new task) |
| Rulings by the user, with reasons | the task or the design document |
| Questions waiting for a ruling | `pending-decision/` |
| Lessons to keep | `memory/` |
| What was changed | the commit message |

No hand-written handover notes are added to this project. If it has a `sessions/` folder from before, that is a record of the past: read it only for history, add nothing. Records by Claude's own mechanisms may stay as before. Claude Code also keeps the conversations, for a time set on each machine.

## Changing this file

Only when a place or command changes. Never write numbers, dated states or "next steps" here.
