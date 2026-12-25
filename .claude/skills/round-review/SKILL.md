---
name: round-review
description: Have separate agents examine finished work for real harm, one perspective each, and repair only after the whole review is complete. Use before closing a parent task that has no parent itself, at the end of a run-tasks run, or when the user asks for a review of a design, a document or a set of changes, e.g. "レビューして", "周回レビュー", "見直して", "round-review".
---

# Review in rounds

**Nothing is repaired until the review is complete.** A repair made halfway changes what the other reviewers look at, and treats a symptom before the whole picture is visible. Findings are recorded first.

## Preparation

Read `docs/review-profile.md`. If a value is blank, do not start and do not fill it in yourself. Ask the user; inside a run, where you cannot ask, add a task for it, write the question with recommended values to `pending-decision/`, block that task, and report that the work was not reviewed. What counts as harm is the user's decision. "None" is a valid value.

## A round

1. **Review.** Start one fresh agent per perspective, in parallel. Give each: the rules below, one file from `perspectives/`, the profile, and the place to look at. The premises in the profile come first: without them, reviewers report what cannot happen here, round after round. Do not give the history, earlier findings or your own opinion: they steer the reviewer. Tell it not to look for them in the ledger or the log either.
   - Before closing a parent task: `design.md`, `self-consistency.md`, `code-only.md`.
   - At the end of a run, for tasks without a parent: one of them, whichever fits the changes.
2. **Record.** When all have finished, pass every finding through two gates: Is it already in the ledger? Does it really happen - can you reproduce it or point to the exact place? Record what passes with `python3 tools/ledger.py new ... --origin review` and:
   - before closing a parent task: `--parent <task under review>`. It is repaired in this run. If the parent is `doing`, `stop` it first.
     Everything done below that parent belongs to it: a fault that an earlier child made is repaired now too. Tasks already in the ledger under this parent count as findings of this round, also when they were held for the next run: those that are harm by the profile are repaired now (`start` takes them out of the hold).
   - at the end of a run: first make one task for the repair (`--next-run`), then each finding with `--parent <that task> --next-run`. The reviewed tasks are finished and cannot take children; the next run repairs. Steps 3 and 4 are still done now, step 5 is not.
   - harm in work that does not belong to the task under review: `--next-run`, under its own parent if there is one.
3. **Look at the whole.** Read all recorded findings together. Go back over the work from coarse to fine: purpose and requirements, then design, then interfaces and data, then implementation. Ask at each level whether several findings share one cause there. A cause in the design is not repaired in the code.
4. **Plan the repair.** Write the plan into the parent task (at the end of a run: the task for the repair) with `python3 tools/ledger.py note ID --text ...`, and set the order of the findings with `order ID N`: causes, the order (design first), which findings each step removes, and how that will be observed. Merge or drop findings that the plan makes unnecessary.
5. **Repair**, following the plan. Each finding is a task: start it, repair, close it with what was observed, like any other task. Then reread the repaired lines together with what depends on them.

After the repair, look once more: one agent, one perspective, only at the repaired changes, because repairs bring new faults. If it finds harm, record it and start another full round. Inside `run-tasks` two rounds at most: harm found after the second is recorded with `--next-run`, not repaired, and the parent is blocked with a question. A parent is closed only when no harm by the profile is open below it. "Fewer findings than last time" is not a reason to stop, and "no findings" from a single perspective is not proof.

## Rules for the reviewing agent

- Examine only. Change nothing. To try something, make a copy in `.unattended/review-<name>/` of the project (git ignores it), write nowhere else, and remove it at the end.
- Report only harm of the kinds listed in the profile. Anything else: at most one line at the end.
- Outside the premises of the profile, nothing is harm. One line at the end if the user should know.
- For each finding: the place (file and name or heading, plus the commit; no line numbers, they move), what happens, with which input, how you confirmed it. Say "not confirmed" when you did not.
- Take claims in comments and documents as claims. Check them.
- End with what this review could not see: screens, real devices, production values, other machines.

## Report to the user

Harm found, repaired and still open; what could not be seen; findings that were not harm, one line each.
