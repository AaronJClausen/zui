"""Checks what a change reaches, natively and in Debug, before it is pushed.

    python3 tools/ci/gate.py                      # the working tree against its upstream
    python3 tools/ci/gate.py --base HEAD          # only what is not committed yet
    python3 tools/ci/gate.py --head HEAD --base origin/main
    python3 tools/ci/gate.py --all --list

It runs formatting, `check` for this machine (and for freestanding and
big-endian targets when core is reached), `check-all` for this machine,
Windows and macOS, and `test-all`, each in the packages the change reaches,
stopping at the first that fails. With `--head`, the commit is checked where
it is checked out cleanly, or else in a worktree of the gate's own.
"""

import argparse
import fcntl
import os
import pathlib
import shlex
import shutil
import subprocess
import sys
import time

AFFECTED_PACKAGES = pathlib.Path(".github/scripts/affected_packages.py")
CORE = "core"
PACKAGES_NOT_CHECKED_FOR_MACOS_FROM_HERE = {
    "renderers/sokol": "sokol compiles Objective-C against Metal and AppKit, whose headers only macOS's SDK has",
}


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
    parser.add_argument("--list", action="store_true", help="print the commands that would run, and run none")
    return parser.parse_args()


def tree_is_clean_at(commit):
    return git("status", "--porcelain") == "" and commit_of("HEAD") == commit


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


def gate_commands(reached, every_package_reached):
    def in_packages(packages):
        return [] if every_package_reached and packages == reached else [f"-Dpackages={','.join(packages)}"]

    commands = [["zig", "build", "fmt-check"], ["zig", "build", "check"]]
    if CORE in reached:
        commands.append(["zig", "build", "check", "-Dtarget=wasm32-freestanding"])
        commands.append(["zig", "build", "check", "-Dtarget=powerpc-linux"])
    if reached:
        commands.append(["zig", "build", "check-all", *in_packages(reached)])
        commands.append(["zig", "build", "check-all", *in_packages(reached), "-Dtarget=x86_64-windows"])
        checked_for_macos = [package for package in reached if package not in PACKAGES_NOT_CHECKED_FOR_MACOS_FROM_HERE]
        if checked_for_macos:
            commands.append(["zig", "build", "check-all", *in_packages(checked_for_macos), "-Dtarget=aarch64-macos"])
        commands.append(["zig", "build", "test-all", *in_packages(reached)])
    return commands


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
        gate_worktree_lock = (state / "gate-lock").open("w")
        try:
            fcntl.flock(gate_worktree_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("gate: waiting for another run, which uses the same worktree", flush=True)
            fcntl.flock(gate_worktree_lock, fcntl.LOCK_EX)
        directory = prepare_gate_worktree(state, head)
        environment["ZIG_GLOBAL_CACHE_DIR"] = str(state / "gate-global-cache")
        # A local cache named outside the worktree would be shared with every other checkout.
        environment.pop("ZIG_LOCAL_CACHE_DIR", None)

    reached, root_build_reached, every_package_reached = reached_by_change(directory, base, head)
    if not reached and not root_build_reached:
        print("gate: the change reaches no package and not the root's build, so there is nothing to check", flush=True)
        return 0
    print(f"gate: checking {'every package' if every_package_reached else ', '.join(reached) or 'the root build alone'} in {directory}", flush=True)
    skipped_for_macos = [package for package in reached if package in PACKAGES_NOT_CHECKED_FOR_MACOS_FROM_HERE]
    for package in skipped_for_macos:
        print(f"gate: {package} is not checked for macOS: {PACKAGES_NOT_CHECKED_FOR_MACOS_FROM_HERE[package]}", flush=True)

    for command in gate_commands(reached, every_package_reached):
        print(f"gate: {shlex.join(command)}", flush=True)
        if arguments.list:
            continue
        started = time.monotonic()
        exit_code = subprocess.run(command, cwd=directory, env=environment).returncode
        print(f"gate: {'passed' if exit_code == 0 else 'failed'} in {time.monotonic() - started:.0f} s", flush=True)
        if exit_code != 0:
            return exit_code
    return 0


if __name__ == "__main__":
    sys.exit(main())
