#!/usr/bin/env python3
"""Run a long command unattended: survive network loss, battery drain and a closed terminal, and leave a record.

  unattended.py check [--host HOST:PORT] [--disk DIR]      print the state of this machine as one JSON line
  unattended.py run STATE_DIR [options] -- COMMAND...      run a command under limits
  unattended.py status STATE_DIR                           is it alive, and what happened last
  unattended.py stop STATE_DIR                             pause: save as soon as possible, then stop
  unattended.py stop STATE_DIR --now                       stop without waiting for a save; also ends an `unwatched` command

The command must be safe to run again: it should skip the work it already finished.

How a job is paused (by `stop`, low battery, --max-sec or low disk):
  1. The file named in the environment variable UNATTENDED_SAVE_FILE appears. The command looks for it as
     often as it could save, saves to disk at once (or at the nearest point where it can) and exits with 75
     (0 = all work finished).
  2. If it is still running after --save-sec, it gets SIGTERM, and SIGKILL after --grace.
A job is over when everything the command started is gone, not only the command itself. While only the rest runs, and if
the job is stopped then, status.json has `command_code`, the exit code of the command.
Too much memory, `stop --now` and a signal to this tool skip step 1.

options of run
  --detach            return at once; the job goes on after the terminal closes (not after a reboot or logout)
  --host HOST:PORT    the job needs this address. While it cannot be reached, wait instead of failing
  --attempts N        tries when the command fails although the network is fine (default 1)
  --deadline SEC      longest single wait for the network (default 86400, one day). Waiting for power has no limit of
                      its own; --max-sec ends every wait
  --max-sec SEC       time limit of the whole job, waits included
  --min-battery PCT   on battery power, stop the command at this level or below (default 10, 0 = off) and wait until
                      mains power is back or the level is 5 points higher
  --battery-every SEC how often the battery is read (default 60)
  --min-free-gb GB    stop when the disk holding STATE_DIR has less free space
  --max-rss-mb MB     stop when the command and its process group use more memory
  --keep-awake        macOS: prevent idle sleep (closing the lid still sleeps)
  --save-sec SEC      time to reach a point that can be saved (default 300; 0 = the command does not know the file)
  --grace SEC         time between SIGTERM and SIGKILL (default 30)

files in STATE_DIR
  status.json   rewritten at every check: state (running, saving, waiting ..., paused = run again to go on, ended), pid, battery, disk, memory, network, time
  events.jsonl  one line per event: start, network_down, network_up, battery_low, power_ok, retry, slept,
                save_requested, saved, not_saved, stopped_leftovers, command_ended_others_run, end
  output.log    what the command printed
`status` adds: dead = nothing runs any more, and no end was written. unwatched = this tool was killed, but the command
still runs, without limits; a second run is refused until it ends or `stop --now` ends it.
Neither JSON file holds the command line, the address or any output, so no secret gets there from this tool.

exit codes: 0 the command succeeded; 75 ended early for a reason that may pass (network, power, disk, STOP, --max-sec):
run the same line again to go on; 2 bad usage; otherwise the exit code of the command (128+N for signal N).
Needs Python 3.9+ only. macOS and Linux. A value that cannot be measured is null, and its limit then does not act.
"""
import argparse
import datetime
import fcntl
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time

TEMPORARY = 75


def output_of(*cmd):
    try:
        r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
        return r.stdout.decode("utf-8", "replace") if r.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def parse_pmset(text):
    level = re.search(r"(\d+)%", text)
    return {"percent": int(level.group(1)), "on_battery": "'Battery Power'" in text} if level else None


def read_sysfs(base):
    """Linux. Several batteries: the fullest one counts, because the machine runs until the last is empty."""
    levels, draining = [], False
    for name in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        def value(key):
            try:
                with open(os.path.join(base, name, key), encoding="utf-8") as f:
                    return f.read().strip()
            except OSError:
                return ""
        if value("type") == "Battery" and value("scope") != "Device" and value("capacity").isdigit():
            levels.append(int(value("capacity")))
            draining = draining or value("status") == "Discharging"
    return {"percent": max(levels), "on_battery": draining} if levels else None


def battery():
    """{"percent", "on_battery"}, or None on a machine without a battery."""
    fake = os.environ.get("UNATTENDED_FAKE_BATTERY")  # tests: a file with "<percent> <battery|ac>"
    if fake:
        with open(fake, encoding="utf-8") as f:
            level, source = f.read().split()
        return {"percent": int(level), "on_battery": source == "battery"}
    if sys.platform == "darwin":
        return parse_pmset(output_of("/usr/bin/pmset", "-g", "batt"))
    return read_sysfs("/sys/class/power_supply")


def reachable(host):
    """True / False, or None when no address was given."""
    if not host:
        return None
    name, _, port = host.rpartition(":")
    try:
        socket.create_connection((name.strip("[]"), int(port)), timeout=5).close()
        return True
    except OSError:
        return False


def free_gb(path):
    try:
        return round(shutil.disk_usage(path).free / 1e9, 1)
    except OSError:
        return None


def free_memory_percent():
    if sys.platform == "darwin":
        m = re.search(r"free percentage: (\d+)%", output_of("/usr/bin/memory_pressure", "-Q"))
        return int(m.group(1)) if m else None
    try:
        with open("/proc/meminfo", encoding="utf-8") as f:
            info = dict(line.split(":", 1) for line in f)
        return round(100 * int(info["MemAvailable"].split()[0]) / int(info["MemTotal"].split()[0]))
    except (OSError, KeyError, ValueError):
        return None


def group_rss_mb(pgid):
    rows = [line.split() for line in output_of("ps", "-A", "-o", "pgid=,rss=").splitlines()]
    return round(sum(int(r[1]) for r in rows if len(r) == 2 and r[0] == str(pgid) and r[1].isdigit()) / 1024) if rows else None


def machine(host=None, disk="."):
    try:
        load = round(os.getloadavg()[0], 1)
    except OSError:
        load = None
    return {"battery": battery(), "network": reachable(host), "disk_free_gb": free_gb(disk),
            "memory_free_percent": free_memory_percent(), "load_1min": load, "cpus": os.cpu_count()}


def now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


class Job:
    def __init__(self, a, cmd):
        self.a, self.cmd, self.dir = a, cmd, a.state
        self.begin, self.signal, self.child, self.lock = time.time(), None, None, None
        self.over = None  # exit code of the command itself while something it started still runs
        self.clock = (time.time(), time.monotonic())
        self.power, self.power_read, self.stopped_for_power = None, None, False

    def path(self, name):
        return os.path.join(self.dir, name)

    def event(self, name, **values):
        try:
            with open(self.path("events.jsonl"), "a", encoding="utf-8") as f:
                f.write(json.dumps(dict({"time": now(), "event": name}, **values)) + "\n")
                f.flush()
                os.fsync(f.fileno())
        except OSError:
            pass  # a full disk must not leave the command without its watcher

    def save(self, state, **values):
        data = {"state": state, "pid": os.getpid(), "time": now(), "epoch": round(time.time()), "interval": self.a.interval,
                "battery": self.power, "disk_free_gb": free_gb(self.dir)}
        if self.over is not None:
            data["command_code"] = self.over
        data.update(values)
        tmp = None
        try:
            fd, tmp = tempfile.mkstemp(dir=self.dir, prefix=".status-")
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(data, f)
            os.replace(tmp, self.path("status.json"))
        except OSError:  # as above; the age in `status` shows that nothing was written
            if tmp and os.path.exists(tmp):
                os.unlink(tmp)

    def stop_now(self):
        return self.signal or os.path.exists(self.path("STOP_NOW"))

    def look(self):
        """Read the machine once. Returns the reason to stop now, or None."""
        wall, mono = time.time(), time.monotonic()
        lost = (wall - self.clock[0]) - (mono - self.clock[1])
        self.clock = (wall, mono)
        if lost > 30:
            self.event("slept", sec=round(lost))
        if self.power_read is None or lost > 30 or mono - self.power_read >= self.a.battery_every:
            self.power, self.power_read = battery(), mono
        if self.signal:
            return "signal"
        if os.path.exists(self.path("STOP")) or os.path.exists(self.path("STOP_NOW")):
            return "stop_requested"
        if self.a.max_sec and wall - self.begin > self.a.max_sec:
            return "max_sec"
        free = free_gb(self.dir)
        if self.a.min_free_gb and free is not None and free < self.a.min_free_gb:
            return "disk_low"
        return None

    def power_low(self, margin=0):
        p = self.power
        return bool(self.a.min_battery and p and p["on_battery"] and p["percent"] <= self.a.min_battery + margin)

    def wait_until(self, ready, state):
        """Wait with growing pauses. Returns the reason to give up, or None when ready."""
        pause, begin = self.a.first_wait, time.monotonic()
        limit = self.a.deadline if state == "waiting for network" else float("inf")
        while True:
            why = self.look()
            if why:
                return why
            if ready():
                return None
            if time.monotonic() - begin >= limit:
                return "deadline"
            self.save(state)
            end = min(time.monotonic() + pause, begin + limit)
            while time.monotonic() < end and not self.stop_now() and not os.path.exists(self.path("STOP")):
                time.sleep(min(1, max(0.01, end - time.monotonic())))
            pause = min(pause * 2, 60 if state == "waiting for power" else 300)

    def get_ready(self):
        """Power first, then network: waiting for a network costs battery too."""
        for low, bad, good, state in ((lambda: self.power_low(4 if self.stopped_for_power else 0), "battery_low", "power_ok", "waiting for power"),
                                      (lambda: reachable(self.a.host) is False, "network_down", "network_up", "waiting for network")):
            why = self.look()
            if why:
                return why
            if low():
                self.event(bad, battery=self.power)
                self.stopped_for_power = self.stopped_for_power or bad == "battery_low"
                why = self.wait_until(lambda: not low(), state)
                if why:
                    return why if why != "deadline" else bad
                self.event(good, battery=self.power)
        self.stopped_for_power = False
        return None

    def others_left(self):
        """Does anything the command started still run? The command itself may be a shell that ended before its children."""
        try:
            os.killpg(self.child.pid, 0)
        except (ProcessLookupError, PermissionError):
            return False
        rows = [line.split() for line in output_of("ps", "-A", "-o", "pgid=,stat=").splitlines()]
        return any(len(r) == 2 and r[0] == str(self.child.pid) and not r[1].startswith("Z") for r in rows)

    def finished(self, timeout):
        """Wait until the command and everything it started are gone. Returns its exit code, or None after `timeout`.
        When it failed, what it left behind is stopped, so that another try does not run next to it."""
        end = time.monotonic() + timeout
        try:
            code = self.child.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            return None
        while self.others_left():
            if code not in (0, TEMPORARY):
                self.event("stopped_leftovers", code=code)
                self.kill()
                break
            if self.over is None:
                self.over = code
                self.event("command_ended_others_run", code=code)
            if time.monotonic() >= end:
                return None
            time.sleep(min(0.5, max(0.01, end - time.monotonic())))
        self.over = None
        return code

    def kill(self):
        for sig, wait in ((signal.SIGTERM, self.a.grace), (signal.SIGKILL, 10)):
            try:
                os.killpg(self.child.pid, sig)
            except (ProcessLookupError, PermissionError):
                pass
            end = time.monotonic() + wait
            while time.monotonic() < end:
                if self.child.poll() is not None and not self.others_left():
                    return
                time.sleep(0.1)

    def pause(self, why):
        """Let the command reach a point it can save, then make sure it is gone. Returns its exit code, or None."""
        if self.a.save_sec > 0 and why not in ("signal", "memory") and not self.stop_now():
            open(self.path("SAVE"), "w").close()
            self.event("save_requested", reason=why)
            end = time.monotonic() + self.a.save_sec
            while time.monotonic() < end and not self.stop_now():
                self.save("saving", child=self.child.pid, reason=why)
                code = self.finished(min(1, self.a.interval))
                if code is None:
                    continue
                self.event("saved" if code in (0, TEMPORARY) else "not_saved", code=code)
                return code
        self.kill()
        self.event("not_saved")
        return None

    def once(self):
        """Run the command once. Returns (reason it was stopped or None, exit code)."""
        self.over = None
        if os.path.exists(self.path("SAVE")):
            os.remove(self.path("SAVE"))
        env = dict(os.environ, UNATTENDED_SAVE_FILE=self.path("SAVE"))
        with open(self.path("output.log"), "ab") as log:
            try:
                self.child = subprocess.Popen(self.cmd, stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True, env=env,
                                              pass_fds=(self.lock.fileno(),))  # the lock stays taken while the command lives
            except OSError as e:
                self.event("cannot_start", error=type(e).__name__)
                return None, 127
        self.event("start", pid=self.child.pid)
        self.save("running", child=self.child.pid)
        while True:
            code = self.finished(self.a.interval)
            if code is not None:
                return None, code if code >= 0 else 128 - code
            why = self.look() or ("battery_low" if self.power_low() else None)
            rss = group_rss_mb(self.child.pid)
            if not why and self.a.max_rss_mb and rss is not None and rss > self.a.max_rss_mb:
                why = "memory"
            self.save("running", child=self.child.pid, rss_mb=rss)
            if why:
                return (None, 0) if self.pause(why) == 0 else (why, None)

    def run(self):
        tries, code, why = 0, None, None
        while True:
            why = self.get_ready()
            if why:
                break
            why, code = self.once()
            if why == "battery_low":
                self.stopped_for_power = True
                continue  # get_ready waits for power, then the command goes on
            if why or code == 0:
                break
            if reachable(self.a.host) is False:
                self.event("failed_without_network", code=code)
                continue  # not the command's fault: does not use up an attempt
            tries += 1
            if tries >= self.a.attempts:
                break
            wait = min(self.a.first_wait * 2 ** (tries - 1), 300)
            self.event("retry", code=code, wait_sec=wait)
            until = time.monotonic() + wait
            why = self.wait_until(lambda: time.monotonic() >= until, "waiting to retry")
            if why:
                break
        result = 128 + self.signal if why == "signal" else TEMPORARY if why and why != "memory" else 1 if why else code
        self.event("end", reason=why or "exit", code=result, sec=round(time.time() - self.begin))
        self.save("paused" if result == TEMPORARY and why else "ended", reason=why or "exit", code=result)
        return result


def cmd_run(a, cmd):
    if not cmd:
        sys.exit("give the command after --")
    if a.host and not re.match(r"^\S+:\d{1,5}$", a.host):
        sys.exit("--host needs HOST:PORT")
    a.state = os.path.abspath(a.state)
    os.makedirs(a.state, exist_ok=True)
    lock, watcher = take(a.state, "lock"), take(a.state, "lock.tool")  # the command holds the first one too
    if not lock or not watcher:
        print("already running in this folder; see: status" if not watcher else
              "the command of an earlier run is still running without its watcher; wait for it, or: stop --now", file=sys.stderr)
        return 2
    for name in ("STOP", "STOP_NOW"):
        if os.path.exists(os.path.join(a.state, name)):
            os.remove(os.path.join(a.state, name))
    Job(a, cmd).save("starting")  # before anything else, so that `status` never shows the end of the run before
    if a.keep_awake and sys.platform == "darwin":
        cmd = ["/usr/bin/caffeinate", "-i"] + cmd
    if a.detach:
        sys.stdout.flush()
        if os.fork():
            print("started; look with: status " + a.state)
            sys.stdout.flush()
            os._exit(0)
        os.setsid()
        if os.fork():
            os._exit(0)
        null = os.open(os.devnull, os.O_RDWR)
        for n in (0, 1, 2):
            os.dup2(null, n)
    job = Job(a, cmd)
    job.lock = lock
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(s, lambda num, _: setattr(job, "signal", num))
    try:
        return job.run()
    except BaseException:
        if job.child and job.child.poll() is None:
            job.kill()
        raise


def take(state, name):
    """The lock file, held until this program ends; None when someone else holds it."""
    f = open(os.path.join(state, name), "a")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return f
    except OSError:
        f.close()
        return None


def held(state, name):
    f = take(state, name)
    if f:
        f.close()
    return not f


def read_status(state):
    """status.json with the real state, or None."""
    try:
        with open(os.path.join(state, "status.json"), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    watched = held(state, "lock.tool")
    if not watched and data["state"] not in ("ended", "paused"):
        data["state"] = "unwatched" if held(state, "lock") else "dead"
    data["alive"] = watched or data["state"] == "unwatched"
    return data


def cmd_stop(a):
    data = read_status(a.state) if os.path.isdir(a.state) else None
    if not data:
        print("no job in " + a.state, file=sys.stderr)
        return 2
    if data["state"] == "unwatched":
        if not a.now:
            open(os.path.join(a.state, "SAVE"), "w").close()
            print("its watcher is gone. Asked the command to save; if `status` does not become dead, use --now")
            return 0
        for sig, wait in ((signal.SIGTERM, 30), (signal.SIGKILL, 5)):
            try:
                os.killpg(data["child"], sig)
            except (KeyError, ProcessLookupError, PermissionError):
                pass
            end = time.monotonic() + wait
            while time.monotonic() < end:
                if not held(a.state, "lock"):
                    print("stopped")
                    return 0
                time.sleep(0.1)
        print("could not stop it", file=sys.stderr)
        return 1
    open(os.path.join(a.state, "STOP_NOW" if a.now else "STOP"), "w").close()
    print("asked to stop now" if a.now else "asked to save and stop; look with: status " + a.state)
    return 0


def cmd_status(a):
    data = read_status(a.state)
    if not data:
        print("no status in " + a.state, file=sys.stderr)
        return 2
    data["age_sec"] = round(time.time() - data["epoch"])
    print(json.dumps(data))
    try:
        with open(os.path.join(a.state, "events.jsonl"), encoding="utf-8") as f:
            print("".join(f.readlines()[-5:]), end="")
    except OSError:
        pass
    return 0


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    cmd = []
    if "--" in argv:
        i = argv.index("--")
        argv, cmd = argv[:i], argv[i + 1:]
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="what", required=True)
    c = sub.add_parser("check")
    c.add_argument("--host")
    c.add_argument("--disk", default=".")
    r = sub.add_parser("run")
    for s in (r, sub.add_parser("status"), sub.add_parser("stop")):
        s.add_argument("state")
    sub.choices["stop"].add_argument("--now", action="store_true")
    r.add_argument("--detach", action="store_true")
    r.add_argument("--keep-awake", action="store_true")
    r.add_argument("--host")
    r.add_argument("--attempts", type=int, default=1)
    for name, default in (("deadline", 86400), ("max-sec", None), ("min-battery", 10), ("battery-every", 60), ("min-free-gb", None),
                          ("max-rss-mb", None), ("save-sec", 300), ("grace", 30), ("interval", 10), ("first-wait", 10)):
        r.add_argument("--" + name, type=float, default=default)
    a = p.parse_args(argv)
    if a.what == "check":
        print(json.dumps(machine(a.host, a.disk)))
        return 0
    return cmd_run(a, cmd) if a.what == "run" else cmd_stop(a) if a.what == "stop" else cmd_status(a)


if __name__ == "__main__":
    sys.exit(main())
