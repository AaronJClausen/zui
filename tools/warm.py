"""Builds what the gate and local CI build, so that a run after `zig build clean` starts warm.

    python3 tools/warm.py           # the caches the gate builds in this checkout, a package at a time
    python3 tools/warm.py --ci      # and then local CI's: its container image, then a few legs at a time
    python3 tools/warm.py --list    # name the commands, and run none
"""

import argparse
import os
import pathlib
import re
import shlex
import signal
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "ci"))

from gate import CORE, package_commands, root_build_commands

COMMAND_LIMIT_SECONDS = 600
STOP_GRACE_SECONDS = 30
# A test's run is cached under the seed it is given, and zig build picks a new one each time unless told.
UNCHANGING_TEST_SEED = ["--seed", "0"]
LOCAL_CI = pathlib.Path("tools/ci/local_ci.py")


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--ci", action="store_true", help="also warm local CI's caches, by running every leg of HEAD")
    parser.add_argument(
        "--jobs", "-j", type=int, default=max(2, (os.cpu_count() or 4) // 4), help="local CI's legs run at once, and so in each command"
    )
    parser.add_argument("--list", action="store_true", help="print the commands that would run, and run none")
    return parser.parse_args()


def git(*arguments):
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True).stdout.strip()


def every_package():
    output = subprocess.run(
        [sys.executable, ".github/scripts/affected_packages.py", "", "--working-tree"], check=True, capture_output=True, text=True
    ).stdout
    lines = dict(line.partition("=")[::2] for line in output.splitlines())
    return [package for package in lines["affected"].split(",") if package]


def gate_warming_commands():
    """The gate's commands with every package reached, split so that each builds one package and fits the limit cold."""
    commands = root_build_commands(core_reached=True)
    for package in every_package():
        commands += package_commands([package], every_package_reached=False)
    return [[*command, *UNCHANGING_TEST_SEED] for command in commands]


def local_ci_warming_commands(legs_at_once):
    listed = subprocess.run(["uv", "run", "--quiet", "--script", str(LOCAL_CI), "--all", "--list"], check=True, capture_output=True, text=True)
    legs = [line.split(None, 1)[1] for line in listed.stdout.splitlines() if line.split(None, 1)[0] in ("container", "here")]
    commands = [["uv", "run", "--quiet", "--script", str(LOCAL_CI), "--build-image"]]
    for first in range(0, len(legs), legs_at_once):
        names = legs[first : first + legs_at_once]
        only = "^(" + "|".join(re.escape(name) for name in names) + ")$"
        commands.append(["uv", "run", "--quiet", "--script", str(LOCAL_CI), "--all", "--jobs", str(legs_at_once), *UNCHANGING_TEST_SEED, "--only", only])
    return commands


def run_within_limit(command):
    """The command's exit code, or None when it outlived the limit and was stopped with every process it started."""
    process = subprocess.Popen(command, start_new_session=True)
    try:
        return process.wait(timeout=COMMAND_LIMIT_SECONDS)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()
        return None
    except KeyboardInterrupt:
        stop_process_group(process)
        raise


def stop_process_group(process):
    """Asks the command to stop, as local CI needs to stop its containers, and kills it on a second Ctrl+C or after a grace period."""
    print("\nwarm: stopping the command; Ctrl+C again kills it at once", flush=True)
    os.killpg(process.pid, signal.SIGINT)
    try:
        process.wait(timeout=STOP_GRACE_SECONDS)
    except (subprocess.TimeoutExpired, KeyboardInterrupt):
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()


def main():
    arguments = parse_arguments()
    os.chdir(git("rev-parse", "--show-toplevel"))
    commands = gate_warming_commands()
    if arguments.ci:
        commands += local_ci_warming_commands(arguments.jobs)

    failed, outlived, started = [], [], time.monotonic()
    for command in commands:
        print(f"warm: {shlex.join(command)}", flush=True)
        if arguments.list:
            continue
        command_started = time.monotonic()
        exit_code = run_within_limit(command)
        seconds = time.monotonic() - command_started
        if exit_code is None:
            print(f"warm: stopped after {seconds:.0f} s, over the limit of {COMMAND_LIMIT_SECONDS} s", flush=True)
            outlived.append(command)
        else:
            print(f"warm: {'passed' if exit_code == 0 else 'failed'} in {seconds:.0f} s", flush=True)
            if exit_code != 0:
                failed.append(command)
    if arguments.list:
        return 0

    for command in failed:
        print(f"warm: failed, though what it built is cached: {shlex.join(command)}", flush=True)
    for command in outlived:
        print(f"warm: outlived {COMMAND_LIMIT_SECONDS} s cold, so it needs splitting: {shlex.join(command)}", flush=True)
    print(f"warm: {len(commands) - len(failed) - len(outlived)} of {len(commands)} commands passed in {time.monotonic() - started:.0f} s", flush=True)
    return 1 if failed or outlived else 0


if __name__ == "__main__":
    sys.exit(main())
