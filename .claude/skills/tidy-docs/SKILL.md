---
name: tidy-docs
description: Bring the documents of this project back to one place per fact - the present state in the text, the past in git and the ledger, open work in the ledger - and remove contradictions between documents. Use when documents are long, outdated, repeat each other or disagree, and when an existing project was fitted to the template, e.g. "文書を整理して", "ドキュメントが古い", "情報がばらばら", "どれが正しいのか分からない", "設計書が長すぎる".
---

# Tidy the documents

The aim is that a reader reaches the present state quickly, not that there are fewer lines. Start with no uncommitted change in the documents, so that every step can be undone.

## 1. Look, change nothing yet

- List the documents (`git ls-files '*.md'`) and compare with `docs/README.md`: what is missing there, what does not exist any more?
- For each fact that appears in several places (numbers, names, states, commands, rules): where, and do they agree? Check the real thing (code, command, device), not only the other document.
- The same short sign (`D2`, `A3`) for different things? Put a word before it (`design D2`). Do not rename it: other files and commits refer to it.

Show the user what you found and where each thing will go before moving much.

## 2. One place per fact

| What the text is | Where it goes |
| --- | --- |
| How it is now: specification, procedure, reason for a choice still in force | stays, stated as it is now, without "formerly" and "was corrected" |
| A warning needed while doing something | stays at that step, as "do not ... because ..." |
| How it used to be, what was corrected | out: git has it. If the reason would be asked for again, one line at the decision it explains |
| Something still to do, a state, a next step | a task (`python3 tools/ledger.py new ...`) |
| A question for the user | `pending-decision/`, with its task |
| A lesson about the way of working | `memory/` |
| Old handover notes, session records | stay where they are, unchanged; first move open work and rulings that stand only there into the ledger. Mark the folder in `docs/README.md` as a record |

A fact needed in two documents is written in one and linked from the other. Text removed from an uncommitted or untracked file is lost: commit the file first, or ask.

Leave alone: anything in `third_party/` and `reference/`, files with a checksum (database migrations), generated files, and the files of the template (`.claude/rules/work.md`, `docs/ledger-format.md`).

## 3. Check

- Every link and every file named exists; `docs/README.md` lists every document.
- `python3 tools/ledger.py check` passes.
- Read the diff of removed lines once: is there a fact that now stands nowhere?

Report: what moved where, contradictions found and which side was right, what you could not check.
