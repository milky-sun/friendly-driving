# Format of the task ledger

For [`tasks.md`](tasks.md) and [`tasks-archive.md`](tasks-archive.md). From the project template: do not edit it in a project. `T-nnnnnn` stands for an ID; the number of digits is `id-width` in `tasks.md`.

- Use `python3 tools/ledger.py` (see `--help`) to add tasks, change their state and sweep. After an edit by hand, run `python3 tools/ledger.py check`. To change the number of digits: `renumber --width <digits>` (shows the plan; `--apply` writes).
- **One section per task**, no tables. Heading: `### T-nnnnnn title`. **IDs are never reused.** Field names are English; titles and texts are Japanese.
- Fields:
  - `status`: `open` (can be started) / `doing` (being worked on now) / `blocked` (waiting for something) / `done` / `dropped` (decided not to do)
  - `blockedBy`: `T-nnnnnn` / `user` (a ruling) / `obs` (a measurement) / `env` (permission, tool, device, network) / `—`. **Only these words, separated by spaces; reasons go into the text.** With anything but `—`, the status must be `blocked`
  - `order`: smaller first. The only place that defines the order. Children come at the place of their parent, in their own order
  - `parent` (optional): the task above. Tasks form a strict tree: one parent, and no task waits for a task above it. A parent closes after all its children are finished and its own acceptance is confirmed
  - `origin`: `design` / `found` (noticed while working) / `review` / `user` (requested)
  - `pending`: names of the question files while waiting for `user`. See [`../pending-decision/README.md`](../pending-decision/README.md)
  - `hold`: `next-run` = noticed during a run, left for the next one
  - Two tasks with one ID (after merging branches): `reassign` gives one of them a new ID
  - `dropped` also needs `alternative` (what was intended), `reason`, `revisit`
  - `body`, **`acceptance`** (completion condition, 完了条件: what must be observed to call it done: the population and the expected value), `SoT` (where the result is written)
- `doing` is only for what is **being worked on now**. Waiting: `blocked`. Paused although it could go on (the user asked to stop, low battery): back to `open` with `stop`, never `blocked`. Leave the reason in the text.
- Move `done` and `dropped` to the archive **at the start of the next session or run** (`sweep`). Before that, hand over any unmet acceptance to another task.
- Numbers (counts and so on) belong only in dated lines (`result`, `note`).
