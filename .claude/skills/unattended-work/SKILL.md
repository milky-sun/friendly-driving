---
name: unattended-work
description: Prepare work that must go on without this session - long measurements, batches, crawls, downloads, transfers, inference, anything on another machine or over ssh - so that network loss, an empty battery, sleep or a closed terminal does not lose it, and so that a log explains what happened. Use before starting any job expected to run longer than a few minutes or to depend on a network, and when such a job stopped or went silent, e.g. "リモートで動かす", "長時間の処理", "回線が切れても", "バッテリー", "夜の間に", "無人で".
---

# Work that goes on by itself

Assume that the network drops, the battery runs out and the terminal closes. Decide the points below before starting, and write the answers into the task. "Not needed, because ..." is an answer; silence is not.

## What to decide

| Point | Question |
| --- | --- |
| Resume | After a stop at any moment, does the same command go on where it left off? How does it know what is finished? |
| Partial results | Are results written completely or not at all (write to a temporary name, then rename)? |
| Network | Which steps need it? Do they wait and try again with growing pauses, or fail? Is it reachable only from one network (office LAN, VPN)? |
| Independence | Does the job run where the data is? A remote job must not depend on the connection that started it. |
| Power | Battery or mains? At what level should it stop? Does the machine sleep? |
| Resources | Memory, CPU, disk now, and what else runs there? What is left for others? |
| Log | Can someone who was not here tell when, why and in what state it stopped? No secrets and no personal data in it. |
| Alive or dead | How do you tell "slow" from "dead" - by a time stamp that must move, not by a process name? |
| Stop | When asked to stop at any time, can the state be saved at once? If not, where is the nearest point where it can, and how long does it take to get there? How are its children stopped? |
| Return | Where does the result appear, and who looks at it when? |

**Get the user's review before running anything on another machine.**

## The tool

`${CLAUDE_SKILL_DIR}/scripts/unattended.py` covers network, power, limits, log, alive-or-dead and stop for any command. Resume and partial results must be handled by the command itself. `--help` explains the options.

```bash
U="${CLAUDE_SKILL_DIR}/scripts/unattended.py"
python3 "$U" check --host example.com:443          # this machine now: battery, network, disk, memory, load
python3 "$U" run .unattended/fetch --detach --host example.com:443 --attempts 5 \
    --min-free-gb 10 --max-sec 14400 -- python3 fetch.py
python3 "$U" status .unattended/fetch              # alive? last events
python3 "$U" stop .unattended/fetch
```

- `.unattended/` is ignored by git. Use one folder per job.
- A job is over when everything the command started is gone, not only the command itself. `command_code` in `status` is the exit code of the command while only the rest still runs.
- **`stop` works at any time, not only when the battery is low.** The job saves to disk and stops: at once if its state can be saved as it is, otherwise at the nearest point where it can. For that the command must cooperate: as often as it could save, at least between items, look whether the file in `UNATTENDED_SAVE_FILE` exists; if so, save and exit with 75. If it cannot, pass `--save-sec 0`, and make sure a kill at any moment loses little.

  ```python
  if os.path.exists(os.environ.get("UNATTENDED_SAVE_FILE", "")):
      save(); sys.exit(75)
  ```
- `paused` means: saved or stopped, nothing is wrong, the same line goes on from there. The event `saved` or `not_saved` tells which. A paused job does not make its task `blocked`.
- On battery power it pauses the command in the same way at 10% and goes on when mains power is back (or at 15%), however long that takes. It reads the battery once a minute. `--min-battery` changes the level, `0` turns it off.
- It waits for the network up to one day at a time (`--deadline`), then ends as `paused`. `--max-sec` limits everything, waits included.
- Exit code 75 means a reason that may pass. Nothing starts it again by itself: run the same line again.
- `status` says `dead` when the job was killed or the machine restarted, and `unwatched` when only this tool was killed: the command still runs, but without limits. Wait for it, or end it with `stop --now`; a second start is refused. The tool does not start by itself after a restart or logout; for that, register the same line with launchd (macOS) or systemd (Linux), after asking the user.
- On another machine: copy this one file there and start it with `--detach` over ssh. Read `status` and the logs later over a new connection. A failed connection means "unknown", not "stopped"; never start a second copy because of it.
- `--host` on a remote machine must name what the *job* needs, seen from there.

## Transfers

Use a method that resumes (`rsync -a --partial --timeout=60 SRC DST`) inside `run --host ... --attempts N`. Before using the result, compare the number of files, sizes and contents (`rsync -a --checksum --dry-run --itemize-changes SRC DST` prints nothing), and run `PRAGMA integrity_check` on SQLite files. Never copy a live database directly.

## When a job stopped

Read `status`, then `events.jsonl`, then the end of `output.log`. Write the time, the reason and the last values into the task before starting it again. If the same reason returns, look for the cause instead of raising the limits.
