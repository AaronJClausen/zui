"""Checks what a change reaches, natively and in Debug, before it is pushed.

    python3 tools/ci/gate.py                      # the working tree against its upstream
    python3 tools/ci/gate.py --base HEAD          # only what is not committed yet
    python3 tools/ci/gate.py --head HEAD --base origin/main
    python3 tools/ci/gate.py --all --list

It runs formatting, `check` (also freestanding and big-endian when core is
reached), `check-all` for this machine, Windows and macOS, and `test-all`,
in the packages the change reaches, and stops at the first failure. With
`--head`, the commit is checked in place when the tree is clean at it, or else
in a worktree of the gate's own. A command that passed on the same committed
files, in any worktree, is not run again; `--again` runs it.
"""

import argparse
import os
import pathlib
import shlex
import shutil
import subprocess
import sys
import time

from build_slot import run_in_build_slot
from exclusive_lock import hold_exclusive_lock
from passed_commands import PassedCommands

AFFECTED_PACKAGES = pathlib.Path(".github/scripts/affected_packages.py")
CORE = "core"


def git(*arguments, cwd=None):
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True, cwd=cwd).stdout.strip()


def commit_of(revision):
    return git("rev-parse", "--verify", f"{revision}^{{commit}}")


def upstream_commit():
    try:
        return git("rev-parse", "--verify", "--quiet", "@{upstream}")
    except subprocess.CalledProcessError:
        return ""


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--base", help="what the change is compared with; the branch's upstream by default")
    parser.add_argument("--head", help="check this commit instead of the working tree")
    parser.add_argument("--all", action="store_true", help="check every package, whatever the change")
    parser.add_argument("--again", action="store_true", help="also run the commands that passed on the same committed files")
    parser.add_argument("--list", action="store_true", help="print the commands that would run, and run none")
    return parser.parse_args()


def tree_is_clean_at(commit, directory=None):
    return git("status", "--porcelain", cwd=directory) == "" and git("rev-parse", "HEAD", cwd=directory) == commit


def prepare_gate_worktree(state, commit):
    worktree = state / "gate-worktree"
    git("worktree", "prune")
    if not (worktree / ".git").exists():
        shutil.rmtree(worktree, ignore_errors=True)
        git("worktree", "add", "--detach", str(worktree), commit)
    git("checkout", "--detach", "--force", commit, cwd=worktree)
    git("clean", "-ffdxq", "-e", ".zig-cache", "-e", "zig-pkg", cwd=worktree)
    return worktree


def reached_by_change(directory, base, head):
    change = ["--head", head] if head else ["--working-tree"]
    output = subprocess.run(
        [sys.executable, str(AFFECTED_PACKAGES), base, *change],
        check=True,
        capture_output=True,
        text=True,
        cwd=directory,
    ).stdout
    lines = dict(line.partition("=")[::2] for line in output.splitlines())
    reached = [package for package in lines["affected"].split(",") if package]
    every_package = [name for name, value in lines.items() if value in ("true", "false") and name != "root-build"]
    return reached, lines["root-build"] == "true", len(reached) == len(every_package)


def root_build_commands(core_reached):
    commands = [["zig", "build", "check"]]
    if core_reached:
        commands.append(["zig", "build", "check", "-Dtarget=wasm32-freestanding"])
        commands.append(["zig", "build", "check", "-Dtarget=powerpc-linux"])
    return commands


def package_commands(reached, every_package_reached):
    def in_packages(packages):
        return [] if every_package_reached and packages == reached else [f"-Dpackages={','.join(packages)}"]

    commands = [
        ["zig", "build", "check-all", *in_packages(reached)],
        ["zig", "build", "check-all", *in_packages(reached), "-Dtarget=x86_64-windows"],
    ]
    commands.append(["zig", "build", "check-all", *in_packages(reached), "-Dtarget=aarch64-macos"])
    commands.append(["zig", "build", "test-all", *in_packages(reached)])
    return commands


def gate_command_groups(reached, every_package_reached):
    """The commands in order, those of a group together: a check of the root is one compiler, which leaves most cores idle."""
    groups = [[["zig", "build", "fmt-check"]], root_build_commands(CORE in reached)]
    if reached:
        groups += [[command] for command in package_commands(reached, every_package_reached)]
    return groups


def main():
    arguments = parse_arguments()
    os.chdir(git("rev-parse", "--show-toplevel"))
    state = pathlib.Path(git("rev-parse", "--path-format=absolute", "--git-common-dir")) / "local-ci"
    head = commit_of(arguments.head) if arguments.head else None
    base = "" if arguments.all else commit_of(arguments.base) if arguments.base else upstream_commit()
    if not base and not arguments.all:
        print("gate: the branch has no upstream, so every package is checked", flush=True)

    directory = pathlib.Path.cwd()
    environment = dict(os.environ)
    if head and not tree_is_clean_at(head) and not arguments.list:
        state.mkdir(exist_ok=True)
        gate_worktree_lock = hold_exclusive_lock(
            state / "gate-lock", "gate: waiting for another run, which uses the same worktree"
        )
        directory = prepare_gate_worktree(state, head)
        # A local cache named outside the worktree is shared by every checkout.
        environment.pop("ZIG_LOCAL_CACHE_DIR", None)

    reached, root_build_reached, every_package_reached = reached_by_change(directory, base, head)
    if not reached and not root_build_reached:
        print("gate: the change reaches no package and not the root's build, so there is nothing to check", flush=True)
        return 0
    print(f"gate: checking {'every package' if every_package_reached else ', '.join(reached) or 'the root build alone'} in {directory}", flush=True)

    state.mkdir(exist_ok=True)
    checked_commit = head or commit_of("HEAD")
    zig_version = subprocess.run(["zig", "version"], check=True, capture_output=True, text=True, cwd=directory).stdout.strip()
    passed_commands = PassedCommands(state / "gate-passed", git("rev-parse", f"{checked_commit}^{{tree}}"), zig_version)
    for group in gate_command_groups(reached, every_package_reached):
        if arguments.list:
            for command in group:
                print(f"gate: {shlex.join(command)}", flush=True)
            continue
        committed = tree_is_clean_at(checked_commit, directory)
        waiting = []
        for command in group:
            passed_before = committed and not arguments.again and passed_commands.includes(command)
            print(f"gate: {shlex.join(command)}{' passed before on the same files' if passed_before else ''}", flush=True)
            if not passed_before:
                waiting.append(command)
        if not waiting:
            continue
        started = time.monotonic()
        exit_codes = run_in_build_slot(waiting, state, environment, cwd=directory)
        failed = [command for command, exit_code in zip(waiting, exit_codes) if exit_code != 0]
        for command in failed:
            print(f"gate: failed: {shlex.join(command)}", flush=True)
        print(f"gate: {'failed' if failed else 'passed'} in {time.monotonic() - started:.0f} s", flush=True)
        if committed and tree_is_clean_at(checked_commit, directory):
            for command in waiting:
                if command not in failed:
                    passed_commands.add(command)
        if failed:
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
