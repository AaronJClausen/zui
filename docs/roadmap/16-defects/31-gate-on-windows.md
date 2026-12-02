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

- [ ] `zig build gate` runs to its end on Windows and on Linux, and a
  second gate started while one runs waits for it on both
- [ ] `zig build ci -- --list` runs on Windows

**Waits for** nothing.

**Spec.** None.

**Status.** Opened 2026-12-01, found when the orchestrated run on
Windows came to push. `tools/ci/exclusive_lock.py` now holds both
scripts' locks (`fcntl.flock` where `fcntl` exists, else
`msvcrt.locking` on one byte, retried every 0.2 s while it waits), and
neither script imports `fcntl`. On Linux, `gate.py --all --list` and
`local_ci.py --list` run, and a second holder of the lock printed its
waiting message and acquired it 4 s later, when the first exited. The
`msvcrt` branch is unrun, and the two Done-when boxes wait on the owner
running them on Windows. `local_ci.py`'s `os.getuid`, `os.killpg` and
`start_new_session` are reached only when a leg runs, not by `--list`.
