# Index of documents

This project builds a driving simulator with which a licensed but unpractised driver regains confidence (overview: [`../CLAUDE.md`](../CLAUDE.md)).

The only index. When you add a document, add a line here.

| File | Contents |
| --- | --- |
| [tasks.md](tasks.md) | Task ledger: the source of truth for state, dependencies and acceptance |
| [ledger-format.md](ledger-format.md) | Format of the ledger |
| [tasks-archive.md](tasks-archive.md) | Finished tasks moved out of the ledger |
| [handoff.md](handoff.md) | Entry point for resuming a session. How to find the state, not the state itself |
| [review-profile.md](review-profile.md) | Values of this project that a review needs. The user decides them |
| [../README.md](../README.md) | Principles, scope, how to run, keys, FOV calibration |
| [../DESIGN.md](../DESIGN.md) | Design: decisions with dates, stages M1 to M5, what is undecided or left out |
| [M1.md](M1.md) | Record of M1: car, driver's view, cabin, mirrors |
| [M2.md](M2.md) | Record of M2: map, collision, signals, slopes |
| [physics.md](physics.md) | Vehicle physics: model, parameters, simplifications, measured results |
| [vision.md](vision.md) | Human field of view, the FOV modes, mirrors |
| [research-driving-school-course.md](research-driving-school-course.md) | Research: dimensions of driving-school courses |
| [research-sienta-dimensions.md](research-sienta-dimensions.md) | Research: dimensions of the Sienta class |
| [../assets/README.md](../assets/README.md) | Exterior model of the car: source, regeneration, how the sim uses it |

## Where to put things

- `docs/` holds design and operation documents. Keep it flat; a project that had folders before keeps them, and lists each folder or its own index above.
- When procedures or plans multiply, add a folder per kind and list it above.
- Material to read goes to `../reference/`, external code to `../third_party/`.
- Raw answers from outside research go to `research/` (list it above when created). Only what was verified moves into a document.
