"""Deletes the build output and Zig caches of this checkout, which the next build makes again.

    python3 tools/clean.py              # every package's zig-out, .zig-cache and zig-pkg
    python3 tools/clean.py --ci         # and local CI's caches in .git/local-ci
    python3 tools/clean.py --trim       # only the caches past their limits; run by hand, no workflow runs it
    python3 tools/clean.py --trim --limit 12    # and this checkout's least recently built caches until they fit 12 GiB
    python3 tools/clean.py --dry-run    # name what it would delete, and delete nothing
"""

import argparse
import os
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "ci"))

from exclusive_lock import try_lock
from zig_caches import (
    GIB,
    NOISE_BANDS_IN_ROOT_CACHE,
    PACKAGE_CACHE_IDLE_DAYS,
    PACKAGE_CACHE_LIMIT_BYTES,
    Removal,
    container_caches,
    days_since,
    disk_usage,
    format_size,
    git,
    last_build_time,
    local_ci_state,
    local_ci_worktree_caches,
    oldest_until_within,
    package_directories,
    trim_local_ci_caches,
)

BUILD_DIRECTORIES = (".zig-cache", "zig-out", "zig-pkg")


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--ci", action="store_true", help="also delete local CI's caches, which no run is using")
    parser.add_argument(
        "--trim",
        action="store_true",
        help=f"delete only a package's .zig-cache unbuilt for {PACKAGE_CACHE_IDLE_DAYS} days or over {format_size(PACKAGE_CACHE_LIMIT_BYTES)}, "
        "and local CI's caches past their limit",
    )
    parser.add_argument("--limit", type=float, metavar="GIB", help="with --trim, what this checkout's caches may hold together")
    parser.add_argument("--dry-run", action="store_true", help="name what would be deleted, and delete nothing")
    arguments = parser.parse_args()
    if arguments.limit is not None and not arguments.trim:
        parser.error("--limit needs --trim")
    return arguments


def ancestor_pids():
    """This process and those that started it, such as the `zig build clean` that runs it."""
    pids, pid = set(), os.getpid()
    while pid > 1 and pid not in pids:
        pids.add(pid)
        try:
            pid = int(pathlib.Path(f"/proc/{pid}/stat").read_text().rpartition(")")[2].split()[1])
        except (OSError, IndexError, ValueError):
            break
    return pids


def working_directories_of_other_zig_processes():
    proc = pathlib.Path("/proc")
    if not proc.is_dir():
        return []
    own = ancestor_pids()
    directories = []
    for entry in proc.iterdir():
        if not entry.name.isdigit() or int(entry.name) in own:
            continue
        try:
            if (entry / "comm").read_text().strip() == "zig":
                directories.append(os.readlink(entry / "cwd"))
        except OSError:
            continue
    return directories


def is_within(path, directory):
    return path == str(directory) or path.startswith(str(directory) + os.sep)


def limit_packages(checkout, removal, limit_bytes):
    zig_directories = working_directories_of_other_zig_processes()
    caches = [package / ".zig-cache" for package in package_directories(checkout) if (package / ".zig-cache").is_dir()]
    for cache in oldest_until_within(caches, limit_bytes):
        if any(is_within(directory, cache.parent) for directory in zig_directories):
            print(f"skipping {cache.parent}: a zig process is running in it", flush=True)
            continue
        kept_names = (NOISE_BANDS_IN_ROOT_CACHE,) if cache.parent == checkout else ()
        removal.remove(cache, f"the least recently built while this checkout's caches are over {format_size(limit_bytes)}", keeping=kept_names)


def clean_packages(checkout, removal, trim):
    zig_directories = working_directories_of_other_zig_processes()
    for package in package_directories(checkout):
        kept_names = (NOISE_BANDS_IN_ROOT_CACHE,) if package == checkout else ()
        if any(is_within(directory, package) for directory in zig_directories):
            print(f"skipping {package}: a zig process is running in it", flush=True)
            continue
        cache = package / ".zig-cache"
        if not trim:
            for name in BUILD_DIRECTORIES:
                removal.remove(package / name, "build output", keeping=kept_names if name == ".zig-cache" else ())
        elif cache.is_dir():
            idle_days = days_since(last_build_time(cache, kept_names))
            if idle_days > PACKAGE_CACHE_IDLE_DAYS:
                removal.remove(cache, f"no build for {idle_days:.0f} days", keeping=kept_names)
            elif disk_usage(cache) > PACKAGE_CACHE_LIMIT_BYTES:
                removal.remove(cache, f"over {format_size(PACKAGE_CACHE_LIMIT_BYTES)}", keeping=kept_names)


def clean_local_ci(checkout, removal, trim):
    state = local_ci_state(checkout)
    if not state.is_dir():
        return
    held_locks = []
    for lock_name, user in (("lock", "a local CI run"), ("gate-lock", "a gate run")):
        lock_file = open(state / lock_name, "w")
        if not try_lock(lock_file):
            print(f"skipping local CI's caches: {user} is using them", flush=True)
            return
        held_locks.append(lock_file)
    if trim:
        trim_local_ci_caches(state, checkout, removal)
        return
    for cache in container_caches(state) + local_ci_worktree_caches(state):
        removal.remove(cache, "local CI's cache")


def main():
    arguments = parse_arguments()
    checkout = pathlib.Path(git("rev-parse", "--show-toplevel", cwd=pathlib.Path(__file__).resolve().parent))
    removal = Removal(arguments.dry_run)
    clean_packages(checkout, removal, arguments.trim)
    if arguments.limit is not None:
        limit_packages(checkout, removal, arguments.limit * GIB)
    if arguments.ci or arguments.trim:
        clean_local_ci(checkout, removal, arguments.trim)
    print(f"{'would free' if arguments.dry_run else 'freed'} {removal.freed_bytes} bytes", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
