---
name: pause-tasks
description: Only for a run of the run-tasks skill. Ask it to save its state to disk and stop, from this session or from another one opened in the same project, then confirm that it was saved. Use when the user wants the run to stop for now, e.g. "/pause-tasks", "止めて", "中断して", "一旦停止", "Pause", "Stop", "保存して止めて". Also cancels such a request ("やっぱり続けて"). Not for marking a task as blocked, and not for stopping anything else (a server, a command, an answer).
---

# Pause the run

A pause is not `blocked`: the task could go on, so it returns to `open` with a note.

## Are you the one running the ledger?

**Yes** (this conversation runs `run-tasks`, or did until it was interrupted): follow "Pausing" in `../run-tasks/SKILL.md` now. No file is needed. After an interruption, look at `git status` and `git diff` first: a command may have stopped halfway.

**No** (another session or terminal runs it): change nothing in the project except the request file. The other session has the work in hand; two writers would damage it.

1. See what is running: `python3 tools/ledger.py list; cat .unattended/run-tasks.running`. Note the ID under `doing`. The second file holds the time of the run's last round. If there is neither, no run is active: say so and stop here. Otherwise make the request, from the project folder:

   ```bash
   mkdir -p .unattended; touch .unattended/run-tasks.stop
   ```

2. Wait for the answer. The run removes the file after it has saved and committed. A hook tells it about the file after each tool call, so a long command delays it:

   ```bash
   for i in $(seq 30); do [ -e .unattended/run-tasks.stop ] || break; sleep 3; done; [ -e .unattended/run-tasks.stop ] && echo "not yet" || echo "saved"
   ```

   Repeat this up to three times. If nothing was under `doing`, once is enough: there is probably no run. Do not stop the other process yourself.
3. `saved`: check with `python3 tools/ledger.py show ID`, `git status --short` and `git log -1`. Report, in the user's language: what the task has done so far, the next move from the lowest `progress` line (the newest), the last commit.
4. Still `not yet`: say so, with what is in `doing`. If the time in `run-tasks.running` is hours old, the run probably died: say so, and remove the request. Otherwise leave it: it takes effect when the current command ends. Ctrl+C in the other terminal stops at once without saving; `/pause-tasks` entered there afterwards saves.

**Cancel** a request: `rm .unattended/run-tasks.stop` while the file still exists. If it is gone, the run has already stopped; start `run-tasks` again.

## Which way to ask

Tell the user when it helps:

- In the conversation that runs the ledger: write "止めて" as an ordinary message. It arrives when the current tool call ends. A slash command there waits until the run is over; this is accepted. To be served at once, interrupt with Ctrl+C and then enter `/pause-tasks`: the run is no longer busy, and this skill saves what the interruption left.
- From another terminal: `/pause-tasks` in a second Claude Code session of the same project, or `mkdir -p .unattended; touch .unattended/run-tasks.stop`.
