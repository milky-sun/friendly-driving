# pending-decision — questions and reports for the user

The only description of how to write and clear them. Write the files themselves in Japanese; the reader has not seen the session.

If the user is present, ask in the conversation instead and write the ruling into the task.

## Questions: `T-nnnnnn-k.md` (k from 1, one question per file)

Write the file first, then block the task:

```bash
python3 tools/ledger.py block <ID> --by user --note "what ruling it waits for"
```

- The question
- Background: enough to decide from this file alone, **with a concrete example** (what happens with which input or on which day)
- Choices, what each one solves, and what it costs. If an existing ruling must change: quote it, say when it was made, and what it does not fit
- Recommendation and reason
- The user's answer (left empty): `- user の答え:`

When it is answered: write the ruling (when, what, why) into the task, delete the file, then `python3 tools/ledger.py unblock <ID> --by user --note "the ruling in short"`.

Meanwhile, go on with everything that does not depend on the ruling.

## Reports after the fact: `report-T-nnnnnn-k.md`

For decisions the agent made alone, such as an operation that cannot be undone, or an acceptance that could be read in two ways. A report blocks nothing.

- What was decided and done, and when
- Why: the root cause, the plans compared, the fact that decided
- What was measured beforehand (sandbox, copy, dry run) and what was observed afterwards
- What cannot be undone, and how to change course if the user disagrees

Also when another agent rules in place of the user, who looks at it afterwards: the task no longer waits, so the question becomes a report. Write the ruling into the task, rename the file (`T-nnnnnn-k.md` to `report-T-nnnnnn-k.md`), put at its top who ruled and that the user has not confirmed it, then `unblock` with a note that says the same.

The user deletes a report after reading it, or writes an objection into it. An objection becomes a new task.
