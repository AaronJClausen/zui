"""Runs a build when the machine has room for it, so builds in several worktrees do not swap.

    python3 tools/ci/build_slot.py zig build test -Dtest-filter=layout

Every worktree of the repository shares the same few slots. The command gets
ten minutes of its own, which waiting for a slot does not use up.
"""

import os
import pathlib
import signal
import subprocess
import sys
import time

from exclusive_lock import RETRY_SECONDS, try_lock

THREADS_FOR_A_BUILD = 8
COMMAND_LIMIT_SECONDS = 600
EXIT_CODE_PAST_THE_LIMIT = 124
HELD_BY_AN_OUTER_COMMAND = "ZUI_BUILD_SLOT_HELD"


def slot_count():
    return max(1, (os.cpu_count() or 1) // THREADS_FOR_A_BUILD)


def hold_build_slot(directory, slots, waiting_message):
    """Returns the open file of a free slot, held until it is closed or the process ends."""
    directory.mkdir(parents=True, exist_ok=True)
    slot_files = [open(directory / str(slot), "w") for slot in range(slots)]
    waiting = False
    while True:
        for slot_file in slot_files:
            if try_lock(slot_file):
                for other in slot_files:
                    if other is not slot_file:
                        other.close()
                return slot_file
        if not waiting:
            print(waiting_message, file=sys.stderr, flush=True)
            waiting = True
        time.sleep(RETRY_SECONDS)


def run_together(commands, **options):
    running = [subprocess.Popen(command, **options) for command in commands]
    return [process.wait() for process in running]


def run_in_build_slot(commands, state, env, **options):
    """Runs the commands together in one slot, or in the slot of the command that started this one, and returns their exit codes."""
    if HELD_BY_AN_OUTER_COMMAND in env:
        return run_together(commands, env=env, **options)
    with hold_build_slot(state / "build-slots", slot_count(), "build slot: waiting for a build in another worktree"):
        return run_together(commands, env={**env, HELD_BY_AN_OUTER_COMMAND: "1"}, **options)


def run_within_limit(command):
    process = subprocess.Popen(command, start_new_session=os.name == "posix")

    def stop():
        if os.name == "posix":
            os.killpg(process.pid, signal.SIGKILL)
        else:
            process.kill()
        process.wait()

    try:
        return process.wait(timeout=COMMAND_LIMIT_SECONDS)
    except subprocess.TimeoutExpired:
        stop()
        print(f"build slot: stopped after {COMMAND_LIMIT_SECONDS} s, the limit of every command", file=sys.stderr, flush=True)
        return EXIT_CODE_PAST_THE_LIMIT
    except BaseException:
        stop()
        raise


def main():
    command = sys.argv[1:]
    if not command or command[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if command else 2
    if HELD_BY_AN_OUTER_COMMAND in os.environ:
        return run_within_limit(command)
    git_directory = subprocess.run(
        ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], check=True, capture_output=True, text=True
    ).stdout.strip()
    state = pathlib.Path(git_directory) / "local-ci"
    with hold_build_slot(state / "build-slots", slot_count(), "build slot: waiting for a build in another worktree"):
        os.environ[HELD_BY_AN_OUTER_COMMAND] = "1"
        return run_within_limit(command)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(128 + signal.SIGTERM))
    sys.exit(main())
