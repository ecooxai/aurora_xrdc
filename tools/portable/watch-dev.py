#!/usr/bin/env python3
"""Rebuild on project edits and supervise the development desktop."""

import os
from pathlib import Path
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Event
from time import monotonic

ROOT = Path(__file__).resolve().parents[2]
WATCHED = (
    "src", "web", "vendor", "Cargo.toml", "Cargo.lock", "rust-toolchain.toml",
    "build.rs", "build-dist.sh", "run.sh", "tools/portable/package.py",
)
INTERVAL = 0.5
RESTART_DELAY = 2
MAX_RESTART_DELAY = 30


def snapshot():
    files = {}
    for name in WATCHED:
        source = ROOT / name
        for path in source.rglob("*") if source.is_dir() else (source,):
            try:
                stat = path.stat()
                if path.is_file():
                    files[path] = (stat.st_mtime_ns, stat.st_ctime_ns, stat.st_size)
            except FileNotFoundError:
                continue
    return files


def stop_process(process, *, group=False):
    if process is None or process.poll() is not None:
        return
    try:
        if group:
            os.killpg(process.pid, signal.SIGTERM)
        else:
            process.terminate()
    except ProcessLookupError:
        pass
    process.wait()


def build(stopping, package):
    print("[watch] building portable release...", flush=True)
    with subprocess.Popen(
        [ROOT / "build-dist.sh", "--out", package], start_new_session=True,
    ) as process:
        while process.poll() is None:
            if stopping.wait(INTERVAL):
                stop_process(process, group=True)
        return process.returncode == 0 and not stopping.is_set()


def launch(args, package=None):
    env = os.environ.copy()
    if package is not None:
        env["AURORA_LAUNCHER_BIN"] = str(package / "current/aurora")
    return subprocess.Popen([ROOT / "run.sh", *args], env=env)


def main(args):
    stopping = Event()
    for sig in (signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, lambda *_: stopping.set())

    baseline = snapshot()
    output = ROOT / ".output"
    output.mkdir(exist_ok=True)
    desktop = None
    running_package = None
    with TemporaryDirectory(prefix="dev-watch-", dir=output) as work:
        try:
            if os.environ.get("AURORA_DEV_SKIP_BUILD") == "1":
                desktop = launch(args)
            else:
                running_package = TemporaryDirectory(dir=work)
                package = Path(running_package.name)
                if not build(stopping, package):
                    return 0 if stopping.is_set() else 1
                desktop = launch(args, package)
            print("[watch] watching project files", flush=True)
            started_at = monotonic()
            retry_delay = RESTART_DELAY
            retry_at = 0
            while not stopping.wait(INTERVAL):
                if desktop is not None and desktop.poll() is not None:
                    now = monotonic()
                    if now - started_at >= MAX_RESTART_DELAY:
                        retry_delay = RESTART_DELAY
                    retry_at = now + retry_delay
                    print(f"[watch] desktop exited ({desktop.returncode}); retrying in {retry_delay}s", flush=True)
                    retry_delay = min(retry_delay * 2, MAX_RESTART_DELAY)
                    desktop = None
                changed = snapshot()
                if changed == baseline:
                    if desktop is None and monotonic() >= retry_at:
                        package = Path(running_package.name) if running_package is not None else None
                        desktop = launch(args, package)
                        started_at = monotonic()
                    continue
                if stopping.wait(INTERVAL):
                    continue
                if changed != snapshot():
                    continue
                baseline = changed
                candidate = TemporaryDirectory(dir=work)
                try:
                    package = Path(candidate.name)
                    if not build(stopping, package):
                        if not stopping.is_set():
                            print("[watch] build failed; waiting for the next edit", flush=True)
                        continue
                    if snapshot() != baseline:
                        print("[watch] files changed during build; rebuilding", flush=True)
                        continue
                    print("[watch] restarting the desktop", flush=True)
                    stop_process(desktop)
                    if stopping.is_set():
                        break
                    desktop = launch(args, package)
                    started_at = monotonic()
                    retry_delay = RESTART_DELAY
                    if running_package is not None:
                        running_package.cleanup()
                    running_package, candidate = candidate, None
                finally:
                    if candidate is not None:
                        candidate.cleanup()
        finally:
            stop_process(desktop)
            if running_package is not None:
                running_package.cleanup()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
