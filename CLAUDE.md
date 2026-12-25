# CLAUDE.md — friendly-driving

## Overview

A driving simulator for a licensed driver who has hardly driven since: scenes that feel frightening can be repeated until confidence returns. The core is the feel for where the corners of the car are.

- Principles, scope of the first complete version, how to run, keys: [README.md](README.md). The principles there win over convenience in every design decision.
- Design, decisions with their dates, stages M1 to M5, what is left out: [DESIGN.md](DESIGN.md)
- Built with Godot 4.3 (GDScript in `scripts/`). Reference calculations in Rust with a Python mirror in `verification/`; both sides read the car data in `data/cars/`.
- Done: M1 (car and driver's view), M2 (map, collision, signals, slopes). What is open: the ledger.

## Rules of this project only

- The repo is public. Everything committed here can be read by anyone.
- Never commit `data/display_calibration.json` as a side effect: the sim rewrites it with the values of one person's screen. Add files to git by name, not with `-A`, `.` or `commit -a`. How it will be solved: the ledger, "display_calibration".
- Who works where (user, 2026-12-26): the agent in charge implements M3 and later from another environment, changes the ledger, and pushes directly to `origin/main`. On the user's Mac, only checks on the real machine and work the user asks for; do not start other tasks of the ledger there. Before starting on either side, `git fetch` and compare; only one side at a time changes the ledger.
- Pushing straight to `origin/main` is allowed after checking (user, 2026-12-25); no PR. Check first: `git fetch` shows nothing new on the other side, the commits to be pushed are the ones you mean, and `python3 tools/pii_gate.py scan` finds nothing. Never force.
- Documents that existed before the template keep their language (mostly Japanese).
- Checks: `cargo test` in `verification/`, `python3 verification/python/verify.py`; with Godot also `-- --self-test` and `-- --drive-test` (see README.md and docs/M1.md).

## Rules of work

They are in [.claude/rules/work.md](.claude/rules/work.md), which Claude Code loads by itself; any other agent reads it now. That file comes from the template and is replaced when the template changes, so do not edit it. Write what differs here under "Rules of this project only": this file wins.
