---
name: retro
description: Look back at how the work was done (not at the product) with six questions, and turn the answers into tasks. Use once at the end of a run-tasks run, or when the user asks to look back, e.g. "振り返り", "retro", "進め方を見直して".
---

# Look back

`round-review` examines the product; this examines the way of working. Answer from the ledger, `git log` and the results, not from memory. "Nothing" is a valid answer; do not invent one.

1. **Progress.** What came closer to its completion condition, and how was that counted?
2. **Product.** What was confirmed outside the test inputs? Which claims rest only on someone's word?
3. **Stops.** Sort each stop: missing tool, procedure not followed, wrong estimate. Name one thing to change, or write "no change" with the reason.
4. **Users.** From the side of the person who receives the output: what was used, what was skipped?
5. **Promises.** Which "we will do this if ..." had its condition met? Is there a task for it?
6. **Rulings.** Which existing ruling contradicts what was observed this time?

Put the answers into the report to the user. For anything to be done, `python3 tools/ledger.py new ... --origin review --next-run`. A ruling to be reconsidered becomes a question in `pending-decision/`. Do not keep a separate file of answers.
