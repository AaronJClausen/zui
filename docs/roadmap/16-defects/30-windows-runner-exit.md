## 16-defects:30-windows-runner-exit — core's test runner exits on Windows in ReleaseFast

The full matrix fails only when a test does.

**Grounding** (at `3683e2b`, from the full matrix's run 46469780373 on
`7841839`). In the job "core: unit tests ReleaseFast, shard 2 of 2
(windows-latest)", `zig build test-unit-2 -Doptimize=ReleaseFast`
started at 17:08:16, and at 17:10:39 one of the shard's eight test
binaries (`core/build.zig:329-344`) failed with "test runner failed to
respond for 1m820.2us", printing no stderr. The summary's "331/331 tests
passed" counts the seven others: a runner that stops responding has its
results dropped (Zig 0.16's `std/Build/Step/Run.zig:1786-1791`), and the
log does not say which binary it was, since every run step is named "run
test". No unit-test timeout is set, so the 60 s limit
(`Run.zig:1844-1847`) applies only while no test runs: before the
runner's first message, between a test's request and its start, or after
the build runner sends `exit`. A hang inside a test would have run to
the job's 10 minutes instead. On `exit` the runner calls
`std.process.exit(0)` (`compiler/test_runner.zig:90-91`), on Windows
`RtlExitUserProcess` (`std/process.zig:858`), which ends the process's
other threads and then runs the loader's shutdown. `Io.Threaded`'s
workers are detached threads (`std/Io/Threaded.zig:2110-2120`), and its
`deinit`, which the runner calls after every test, waits for each to
leave `worker` (`:1725-1733`, `:1787`), not for its thread to end, so
threads can still be exiting when the process does. The shard passed in
ReleaseFast on Windows in the two other full runs of 2026-11-30, and in
ReleaseSafe in all three. No code in shard 2 calls Windows itself.

**Plan.** First name each run step after the module it tests, so a
failure's log says which binary it was. Then, on Windows, run that
binary's ReleaseFast build in a loop with every core busy until it
hangs, and take every thread's stack from the hung process
(`procdump -ma`, or WinDbg's `~*k`), to find whether it hangs starting
or exiting, and on what. Fix the cause where it lies: in zui's tests if
a test leaves a thread behind or holds a lock at its end, or upstream in
Zig, with a reduced case, if the runner's exit races its own pool, in
which case CI keeps the check and the item records the upstream issue.
No timeout is raised and no retry is added.

**Done when.**

- [x] a failing run step names the module it tests
- [x] the hang reproduced on Windows, or 200 runs of every shard-2
  binary in ReleaseFast under load pass without it
- [x] its cause found from the hung process's stacks and fixed, or
  reported to Zig with a reduced case
- [ ] three full-matrix runs pass core's Windows shards

**Waits for** nothing; its runs need Windows.

**Spec.** None.

**Status.** Opened 2026-11-30 from the failure above. The first slice is
done: each of core's unit-test run steps is named after the module it
tests, such as `run test zui_wire`, and the summary lines read
`+- run test zui_widgets 1 pass (1 total)`.

The second slice ran on Windows 11, 20 logical cores, with Zig 0.16.0,
shard 2's eight binaries built in ReleaseFast and copied out of the
cache. A Python driver spoke the build runner's protocol to each
(`--listen=-`: the metadata, every test by index, then `exit`), allowed
60 s for every answer outside a test and 120 s inside one, and took
every thread's stack with `cdb` from a process that passed either.
Without a pinned affinity, 16 drivers beside 20 busy loops ran each
binary 200 times in 157 s, and 381 runs of
`zig build test-unit-2 -Doptimize=ReleaseFast`, six at a time beside 16
busy loops, ran 3,048 binaries in 360 s, a watcher taking the stacks of
any test binary alive 20 s: neither met a timeout or a binary that
outlived its runner. Pinned to four cores, as CI's runner has, with
eight drivers and four busy loops, `zui_app` hung 6 times in about 650
runs, always in "a waited-on loop waits for a frame the render thread
holds no longer than Options.render_thread_answer_ns, and lives on". All
four captures read alike: the main thread was in the test runner's
`mainServer` → `Io.Threaded.deinit` → `join`, waiting for its pool, and
the one worker was `zui_app`'s `submitPending` →
`Queue.getOneUncancelable`, waiting for a frame or the queue's close.
The test had failed under load before its `session.stop()`, the only
call that closes that queue, and returned with its render thread still
running on the session in its dead stack frame. In Debug, a failure
injected at the same place made that thread panic on the overwritten
`frames_let_go` event ("reached unreachable", `std/Io.zig:1842`); in
ReleaseFast the same use after return is undefined, and here ended as
the wait above.

The fix is in `zui_app`'s tests: eleven tests that run a render thread
and stop their session only after their expectations now
`errdefer stopRenderThreadAfterFailure(&session)`, which, while the
render thread runs, lets go of what the scripted renderer holds and
stops the session. With the same failure injected the binary reports the
failure and exits; the pinned run that hung 4 times before ran its 800
runs with no hang, the test's 18 failures under load each reported as
one. `test-unit-2` passes in Debug and in ReleaseFast.

The hang reproduced here was inside a test, where the build runner has
no limit, and CI's failure was the 60 s limit outside one, so this does
not show what CI met: a render thread left on a dead frame can write
into the runner's own state, but no run here showed that. Two tests fail
under the pinned load and pass otherwise: in 800 pinned runs, "a render
thread that does not answer a detach or the stop is waited on no longer
than Options.render_thread_answer_ns" failed 61 times ("expected
.detach, found .release"), "a waited-on loop …" 18 times ("expected 2,
found 3"), and `zui_testing`'s "a host whose wait strands an event
posted to one window between the polls of two fails the suite" 10 times;
each wants its own item. What remains is three full-matrix runs that
pass core's Windows shards.

CI met it twice more, each "test runner failed to respond" after a
minute: on 2026-12-05 in `zui_motion`, shard 1 in ReleaseSafe (run
47530953947), and on 2026-12-08 in `zui_async`, in Debug, in a push's
`core: tests (windows-latest)` (run 47958531169). So it is neither
ReleaseFast's nor shard 2's alone, and `zui_app`'s fix did not end it.
