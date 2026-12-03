## 16-defects:31-gate-on-windows — The gate runs on Windows

**Grounding** (at `0f14247`). `zig build gate` fails on Windows before
it checks anything: `tools/ci/gate.py:16` imports `fcntl`, which
Windows' Python does not have, to lock the gate's worktree (`:119`,
`:122`); `tools/ci/local_ci.py:21` does the same for its lock (`:553`,
`:556`). On 2026-12-01 the gate's commands were run by hand on Windows
11 instead, each passing but `test-all`'s profile tests
(`16-defects:32`).

**Plan.** Take the lock in a way both systems have, such as `msvcrt`'s
`locking` on Windows beside `fcntl.flock` elsewhere, chosen at import,
or an exclusive create of a lock file. `local_ci.py` runs Linux
containers through Docker, which Windows has, so its lock is fixed the
same way.

**Done when.**

- [x] `zig build gate` runs to its end on Windows and on Linux, and a
  second gate started while one runs waits for it on both
- [x] `zig build ci -- --list` runs on Windows

**Waits for** nothing.

**Spec.** None.

**Status.** Opened 2026-12-01, found when the orchestrated run on
Windows came to push. `tools/ci/exclusive_lock.py` now holds both
scripts' locks (`fcntl.flock` where `fcntl` exists, else
`msvcrt.locking` on one byte, retried every 0.2 s while it waits), and
neither script imports `fcntl`. On Linux, `gate.py --all --list` and
`local_ci.py --list` run, and a second holder of the lock printed its
waiting message and acquired it 4 s later, when the first exited. The
`msvcrt` branch ran on Windows 11 on 2026-12-03:
`zig build gate -- --all --list` and `zig build ci -- --list` both exit
with status 0. `zig build gate -- --base 6cc32e4~1 --head 6cc32e4`,
which reaches `profile/` and so runs in the gate's own worktree, passed
every step (`fmt-check`, `check`, `check-all` natively, for
x86_64-windows and for aarch64-macos, `test-all`) and exited 0 in 68 s.
A second gate started 11 s after the first printed "gate: waiting for
another run, which uses the same worktree", took the lock when the first
exited, ran its steps warm (0 to 1 s each) and exited 0 in 65 s, 8 s
after the first, so `msvcrt.locking` waits and releases as `fcntl.flock`
does and `exclusive_lock.py` needed no change. `zig build ci -- --list`
did fail at first: `local_ci.py` ran its `changes` step with `bash`,
which Windows resolves to WSL's in System32 before Git's, so it now
takes Git's `bash.exe` beside `git --exec-path` (`host_bash`); its
cross-check legs also named their directory with backslashes, now
`posixpath`. `local_ci.py`'s `os.getuid`, `os.killpg` and
`start_new_session` are reached only when a leg runs, not by `--list`.
On Linux on 2026-12-03,
`zig build gate -- --base 6d37d69 --head 0942b83` (the working tree was
clean at that head, so it ran in place without the lock) passed every
step in 119 s and exited 0. The lock is taken only when the gate checks
a commit other than a clean working tree, so
`--base 6d37d69 --head f46166c` ran in the gate's worktree: the first
passed every step in 112 s and exited 0, and a second started 15 s later
printed "gate: waiting for another run, which uses the same worktree",
took the lock when the first exited, ran its steps warm (0 s each) and
exited 0 in 99 s. The item is done.
