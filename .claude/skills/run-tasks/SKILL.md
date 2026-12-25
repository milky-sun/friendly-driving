---
name: run-tasks
description: Work through the task ledger (docs/tasks.md) without stopping, one task after another - pick the top ready task, implement, have a separate agent judge the acceptance, commit, take the next - until every task is done or blocked, or the user says stop. Use only when the user starts it, e.g. "run-tasks", "台帳を進めて", "タスクを自動で進めて", "全部 blocked になるまで続けて", "残りのタスクを片付けて". Not for a single named task.
---

# Run the ledger

Only the user starts a run. It ends when no task can be started, and it pauses when the user says stop (停止・Pause・Stop) or the battery is low. Nothing else ends it: do not stop to report progress or to ask whether to go on. If the user set a limit at the start (number of tasks, time), keep to it.

`L` below stands for `python3 tools/ledger.py`. Write it out: a shell variable holding the whole command does not work in zsh. If a ledger command fails, fix that before touching the work.

## Before the first task

1. `L run start`. If it refuses, another run is active, or died: ask the user, change nothing. It also takes back an earlier request to pause.
2. The place is ready. Ask the user about anything missing now, in one message; during the run nobody answers.
   - `git rev-parse --show-prefix` prints an empty line: this folder is the top of a repo. If it is not a repo, ask whether to run `git init`; then run `python3 tools/setup.py` and commit.
   - `python3 tools/setup.py --check` prints nothing.
   - `L check` passes. If not, fix the ledger first.
   - `git status --short` prints nothing. Changes that belong to no `doing` task are the user's: ask. Without an answer leave them alone and commit only your own files, by name.
3. `L list` shows `doing`? Compare it with `git status` and `git diff`. If the changes belong to that task, continue it. Never throw changes away. If you cannot tell where they came from, leave them and ask.
4. `L sweep` and `L release`, and commit the ledger. Tasks held for the next run become ready: this is that run. Name them in your first message and in the final report. One that would change `CLAUDE.md`, a skill or a rule needs a ruling: block it with a question instead of starting it.
5. Questions with an answer in `pending-decision/`: write the ruling into the task, delete the question file, `L unblock ID --by user --note "the ruling"`. It stays blocked if it waits for something else too.
6. A blank value in `docs/review-profile.md` will stop the review at the end. Unless the ledger already has one, add a task for it now, write the question with recommended values, and block it; the other tasks go on.
7. Tasks blocked by `obs` or `env`: look whether the thing has arrived. Do this again whenever nothing is `ready`.
   - The job (`unattended.py status`) `ended`: write the result with `L unblock ID --by obs --note "the result"`. `paused`: start it again with the same line; but if it shows `command_code` 0, the command itself had finished, so look at `output.log` first. `dead`: find out why from `events.jsonl` and `output.log` first. Still running: leave it.
   - The permission, tool, device or network is there now: `L unblock ID --by env --note "..."`.

## One round

1. **Look**, in every round: `L run round` (a sign of life; pause if it prints `PAUSE`) and `python3 .claude/skills/unattended-work/scripts/unattended.py check` (pause at 10% or less on battery; `battery` null: there is none). Write them exactly so, as two commands: then no permission is asked.
   **Read** the first task under `ready` in `L list`: body, acceptance and `progress` (the lowest line is the newest and overrides the others). If it already meets a condition for blocking, block it and read the next one.
2. **Take** it: `L start ID`, commit. Every commit message of the task begins with its ID and a colon, `T-nnnnnn: `; other IDs only later in the text. If something looks broken, find the root cause before changing anything.
3. **Implement.** Problems you notice on the way are recorded, not repaired (see below).
4. **Judge.** If one command decides the acceptance, and you did not write in this task what it checks, run it and use its output. Otherwise (also when the tests are your own) start a fresh agent and give it only the acceptance text and the changes of this task (`git log -p --reverse --grep='^<ID>:' -- . ':!docs/tasks*.md' ':!pending-decision'`, after committing; it also covers work from before a pause; if the result is only in the ledger, the text of the task from `L show ID`) - not your report, not your reasons. An implementer is a poor judge of their own work. For a new or changed check that is to stop something, the judge also makes a copy in `.unattended/judge-<ID>/` (git ignores it), sees the check pass there, breaks what it guards in its own way, reports which check turned red, and removes the copy; it writes nowhere else. For a second way of breaking it, it makes the copy anew. Its answer arrives by itself; do not close the task before.
5. **Close**: `L done ID --result "what was observed"`, commit. When this was the last child of a parent that has no parent itself, use the `round-review` skill on the parent, once; repairs that come out of this review do not start another. It covers everything below the parent, so a parent inside another parent is closed without a review of its own. To close a parent, `L start` it again, judge its acceptance (changes: its own ID and those of all tasks below it, one `--grep='^<ID>:'` each), then `L done`. If the review cannot start because `docs/review-profile.md` has blank values, the parent is not closed: block it with `--by` the task that asks for the values.
6. The next round. A hook also reports a request to pause after each tool call, but only if Claude Code was started in this folder; so look yourself in step 1 too. Before a command that takes minutes, look at the power again.

Do not change the acceptance after starting. If it turns out wrong, block the task.

## Problems noticed on the way

First search the ledger for the same problem. Then find where it belongs:

| The new task | Command | Handled |
| --- | --- | --- |
| is part of the current task | `L new ... --parent <current>`, then `L stop <current> --note "waits for its children"` | in this run, before the current task |
| stops the current task | `L new ... --order <order of the current task>`, then `L block <current> --by <new> --note "..."` | in this run |
| belongs to another unfinished task | `L new ... --parent <that task> --next-run` | in the next run |
| belongs to no task | `L new ... --next-run` | in the next run |

For the last two, read the titles and bodies of the unfinished tasks before deciding: a task under the wrong parent is closed with the wrong work. `L parent ID --to ID` corrects a mistake. The review of the parent looks at its held children again: those that are harm are repaired before it closes, the others go on without a parent. Holding them back keeps a run from feeding itself forever.

## Blocked is not paused

| | Blocked | Paused |
| --- | --- | --- |
| What is it about? | one task | the whole run |
| Why? | this task cannot go on until something outside it changes: a ruling, a permission, a measurement | the user asked, or the battery is low; the task itself could go on |
| Then | take the next task | take no further task |
| Ledger | `L block`: `blocked` + `blockedBy` | `L stop`: back to `open`, with a note |
| Continues when | the thing in `blockedBy` arrives | the next run starts |

Never use `blocked` for a pause: the task would wait for something that never comes. Never pause because a task is blocked. A network drop that passes by waiting is neither; wait and try again. It becomes `blocked` (`env`) only when waiting will not bring it back.

## When to block

Block, and take the next task, when:

| Condition | `--by` |
| --- | --- |
| The root cause stays unknown even after going back to the design | `user` |
| The cause is known, but the material at hand yields no plan at all | `user` |
| Every plan solves it only halfway, cannot be completed later, or misses the measured target | `user` |
| It cannot proceed without changing a ruling or rule that already exists | `user` |
| The user has kept the decision for themselves, even if it could be changed later | `user` |
| Acceptance missing, or failed twice: depends on its kind, see below | `user` or `obs` |
| A permission, tool, device or network is missing | `env` |
| The result needs time (see below) | `obs` |
| It depends on the ruling of a blocked task | that task's ID. Never a task above it: put the question into a child task of its own, and let the others wait for that one |

For new work, read "root cause" as "purpose and acceptance". In every other case choose the best plan that removes the root cause, and go on.

**Not reasons to block:**

- *A choice that can be changed later.* Choose, and leave the reason in one line.
- *A partial solution that can be completed later.* Go on, and record the rest as a task.
- *The acceptance can be read in two ways.* Treat each reading as a plan: root cause, comparison, ruling, then a report after the fact.
- *An operation that cannot be undone or that reaches outside.* First run it in a sandbox (a copy, a dry run, a throwaway folder) and look at what it changed; listing the targets is not enough. Then decide, and report after the fact.
  Before deleting, confirm where the thing came from by more than one sentence in a document: the program that makes it, the history, or the contents. If that is not possible, its origin is unknown.
  **Exception:** where `CLAUDE.md` asks for the user's explicit permission (PR, merge, installing a skill, plugin or package, deleting something of unknown origin), permission is still needed. A sandbox shows what happens; it does not grant permission. Finish everything around it, then block with the question.

**Acceptance missing or failed twice.** Acceptance is the completion condition (完了条件). It is missing when the field is empty, or when it cannot be observed ("easy to use"). After a first failure, look for the root cause again before the second try. Then, by kind:

| Kind of acceptance | Missing | Failed twice |
| --- | --- | --- |
| 1. A command decides (all tests pass) | write one from the body, go on, report after the fact | compare other plans; block (`user`) when none is left |
| 2. A measured value decides (100 items in 60 s) | as 1 | block (`user`): the value, the target, the gap |
| 3. The content of the result decides (another agent can work from the guide) | as 1 | as 1 |
| 4. Human eyes or a real device are needed (the screen is easy to read) | build as far as possible, then block (`user`): what to look at, and how | block (`user`) with both versions side by side |
| 5. Time or an outside event decides (no crash for a week) | choose the value and the deadline, start measuring, block (`obs`) | look for the cause, then block (`user`). Do not just measure again |

Write a missing acceptance into the task before `L start` (`L accept ID --text ...`).

**A task that needs time to measure:** start the measurement so that it continues without this session (`unattended-work` skill), and block with `--by obs`, writing where the result will appear.
If another machine does the work, take the next task. If this machine does, first run `unattended.py check`; take a next task only if memory, CPU, disk and battery leave room and the two do not disturb each other's measurement. Otherwise wait.

## Choosing between plans

When two or more plans remain and the choice is hard to change later (data formats, public interfaces, several tasks affected), read `references/compare-plans.md`. If a trial or a measurement can decide, do that instead of arguing.

## Questions and reports

Both go to `pending-decision/`; its `README.md` gives the contents. Write them in the user's language.

- **Question** `T-nnnnnn-k.md`: needed before `L block --by user`. The reader has not seen this session: explain the situation with a concrete example, then the solutions and what each costs.
- **Report** `report-T-nnnnnn-k.md`: after you decided one of the cases above by yourself. It blocks nothing.

## Saving

Save at every change of state, not at the end: start, block and done each write the ledger and commit. Before a long step, write the next move into the task (`L note ID --text ...`). A crash then loses one step at most. Do not keep state in any other file.

Do not push, open a PR or merge, unless the project's `CLAUDE.md` allows it.

## Ending the run

When no task can be started:

1. Look at the tasks waiting for `obs` and `env` once more (step 7 above). Check that no task is left in `doing`, and that everything is committed.
2. Use the `round-review` skill once, with one perspective, on the tasks finished in this run that no parent review covered. What it finds is recorded for the next run, not repaired now.
3. Use the `retro` skill once.
4. Commit what steps 2 and 3 wrote. Changes in `docs/tasks*.md`, `pending-decision/` and `memory/` come from the run itself: commit them, also in between. Then `L run end`.
5. Report: finished tasks with what was observed, blocked tasks with their reason, questions and reports waiting in `pending-decision/`, tasks held for the next run.

## Pausing

Requests: the user says so, at any time; the file `.unattended/run-tasks.stop` exists (made from another session with the `pause-tasks` skill, or with `touch`); or on battery power the level is 10% or less (`unattended.py check` of the `unattended-work` skill). Words in the conversation arrive only between tool calls, so keep single commands short.

1. **Can the present state be saved as it is?** It can when files are complete, nothing is half replaced, temporary changes (such as a mutation in a test) are undone, and what is done can be told in one or two sentences. A step missing from the task (a file made, its line in the index not yet) does not prevent saving; write it down as the next move. **If so, go to step 2 at once; do no further work.** Only if not, go on to the nearest point where it can, a few minutes at most. Start nothing new, and do not try to finish the task.
2. **Save to disk**: `L stop ID --note "what is done, what is not, the next move, last known test result"`. Do not run tests only for the note; "not run" is a valid answer. Commit, unfinished work included, and say in the message that it is unfinished. If the task happens to be finished, close it normally.
3. Jobs of this run that run on this machine: `unattended.py stop`; wait until `status` says `paused`. A task `blocked` on `obs` for such a job stays blocked; add to its text that the job is paused, with the line that starts it again. Jobs on other machines go on, unless the user wants them stopped too.
4. `L run end`. It removes the request, which is the answer to whoever asked: saved and stopped. Never do it before the commit.
5. Report as in "Ending the run", step 5, and say where the next run will go on.

If the user wants it stopped immediately, skip step 1. In a pause, skip the review and the retro, and say so.
