"""Where a checkout of zui keeps Zig caches, and the limits that keep them small.

Zig never deletes from a cache, and with only some of its entries gone it can
take a manifest for a hit whose output is missing, so a cache is only ever
deleted whole.
"""

import os
import pathlib
import re
import shutil
import subprocess
import time

GIB = 1024**3
LOCAL_CI_CACHES_LIMIT_BYTES = 20 * GIB
PACKAGE_CACHE_LIMIT_BYTES = 20 * GIB
PACKAGE_CACHE_IDLE_DAYS = 14
NOISE_BANDS_IN_ROOT_CACHE = "bench-compare"


def git(*arguments, cwd):
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True, cwd=cwd).stdout.strip()


def disk_usage(directory):
    total = 0
    try:
        entries = os.scandir(directory)
    except PermissionError:
        return 0
    with entries:
        for entry in entries:
            total += entry.stat(follow_symlinks=False).st_blocks * 512
            if entry.is_dir(follow_symlinks=False):
                total += disk_usage(entry.path)
    return total


def format_size(byte_count):
    return f"{byte_count / GIB:.1f} GiB" if byte_count >= GIB / 10 else f"{byte_count / 1024**2:.0f} MiB"


def last_build_time(cache, ignored_names=()):
    """A build that writes anything new adds an entry to one of the cache's top-level directories."""
    times = [cache.stat().st_mtime]
    for child in cache.iterdir():
        if child.name not in ignored_names and child.is_dir() and not child.is_symlink():
            times.append(child.stat().st_mtime)
    return max(times)


def container_cache_name(working_directory):
    return re.sub(r"[^A-Za-z0-9]+", "-", os.path.normpath(working_directory)).strip("-") or "root"


def package_directories(checkout):
    build_files = git("ls-files", ":(glob)**/build.zig", cwd=checkout).splitlines()
    return [checkout / pathlib.Path(build_file).parent for build_file in build_files]


def local_ci_state(checkout):
    return pathlib.Path(git("rev-parse", "--path-format=absolute", "--git-common-dir", cwd=checkout)) / "local-ci"


def local_ci_worktree_caches(state):
    """The package caches of the worktrees local CI and the gate keep, where they build."""
    caches = []
    for worktree in (state / "worktree", state / "gate-worktree"):
        if (worktree / ".git").exists():
            caches += [package / ".zig-cache" for package in package_directories(worktree)]
    return [cache for cache in caches if cache.is_dir()]


def container_caches(state):
    """The containers' global cache, and their local cache of each directory a step runs in."""
    container_cache = state / "container-cache"
    local_caches = container_cache / "zig-local"
    caches = [container_cache / "zig", *(sorted(local_caches.iterdir()) if local_caches.is_dir() else [])]
    return [cache for cache in caches if cache.is_dir()]


def container_caches_of_no_package(state, checkout):
    names_in_use = {container_cache_name(os.path.relpath(package, checkout)) for package in package_directories(checkout)}
    local_caches = state / "container-cache" / "zig-local"
    return [cache for cache in sorted(local_caches.iterdir()) if cache.name not in names_in_use] if local_caches.is_dir() else []


def oldest_until_within(caches, limit_bytes):
    """The least recently built caches whose deletion brings the rest within `limit_bytes`."""
    sized = sorted(((last_build_time(cache), disk_usage(cache), cache) for cache in caches), key=lambda entry: entry[0])
    total = sum(size for _, size, _ in sized)
    deleted = []
    for _, size, cache in sized:
        if total <= limit_bytes:
            break
        deleted.append(cache)
        total -= size
    return deleted


def days_since(timestamp):
    return (time.time() - timestamp) / 86400


def make_owner_writable(path):
    """Tests that strip a directory's permissions to check unreadable paths can leave it behind, and rmtree cannot enter it."""
    for directory, subdirectories, _ in os.walk(path):
        for name in subdirectories:
            subdirectory = os.path.join(directory, name)
            if not os.path.islink(subdirectory):
                os.chmod(subdirectory, os.stat(subdirectory).st_mode | 0o700)


class Removal:
    """Deletes directories, or with `dry_run` names them, and counts what they held."""

    def __init__(self, dry_run, prefix=""):
        self.dry_run = dry_run
        self.prefix = prefix
        self.freed_bytes = 0

    def remove(self, directory, reason, keeping=()):
        if not directory.is_dir():
            return
        if not self.dry_run:
            make_owner_writable(directory)
        removed = [child for child in directory.iterdir() if child.name not in keeping] if keeping else [directory]
        if not removed:
            return
        size = sum(disk_usage(path) if path.is_dir() and not path.is_symlink() else path.lstat().st_blocks * 512 for path in removed)
        kept = f", keeping {', '.join(keeping)}" if keeping and len(removed) < len(list(directory.iterdir())) else ""
        print(f"{self.prefix}{'would remove' if self.dry_run else 'removed'} {directory} ({format_size(size)}): {reason}{kept}", flush=True)
        self.freed_bytes += size
        if self.dry_run:
            return
        for path in removed:
            if path.is_dir() and not path.is_symlink():
                shutil.rmtree(path)
            else:
                path.unlink()


def trim_local_ci_caches(state, checkout, removal):
    """Deletes the caches of directories that are no longer packages, then the least recently
    built until all of local CI's caches together are within their limit."""
    for cache in container_caches_of_no_package(state, checkout):
        removal.remove(cache, "no package builds in its directory any more")
    caches = container_caches(state) + local_ci_worktree_caches(state)
    for cache in oldest_until_within(caches, LOCAL_CI_CACHES_LIMIT_BYTES):
        removal.remove(cache, f"the least recently built while local CI's caches are over {format_size(LOCAL_CI_CACHES_LIMIT_BYTES)}")
