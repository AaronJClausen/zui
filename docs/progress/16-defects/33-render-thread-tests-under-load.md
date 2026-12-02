## 16-defects:33-render-thread-tests-under-load — zui_app's and zui_testing's timing tests fail on a loaded machine

**Grounding** (at `0f14247`, from `16-defects:30`'s runs). With core's
shard 2 in ReleaseFast pinned to four cores (a CI runner's size) under
eight drivers and four busy loops on Windows 11, in 800 runs: zui_app's
"a render thread that does not answer a detach or the stop is waited on
no longer than Options.render_thread_answer_ns"
(`core/zui_app/tests.zig:477`) failed 61 times, "expected .detach, found
.release", 48 of them in runs with no other failure, and 73 times in 200
unpinned runs under heavy load; "a waited-on loop waits for a frame the
render thread holds no longer than Options.render_thread_answer_ns, and
lives on" (`:721`) failed 18 times, "expected 2, found 3"; zui_testing's
"a host whose wait strands an event posted to one window between the
polls of two fails the suite"
(`core/zui_testing/host_conformance.zig:1164`) failed 10 times. Each
judges an ordering or a count that the scheduler decides under load.
Before `16-defects:30`'s fix, the second hung its runner when it failed.

**Plan.** As `16-defects:21` and `16-defects:29` did for theirs: find
what each assertion takes from the scheduler, and make the test decide
it, by events the scripted renderer and host signal, so its verdict does
not depend on when threads run. No timeout is raised and no retry added.

**Done when.**

- [x] each of the three passes 800 runs of the pinned load above, where
  it failed before

**Waits for** nothing.

**Spec.** None.

**Status.** Done. Each test waited on the render thread, or judged a
wait, for less time than a loaded scheduler can take to run a thread.
The first, with `render_thread_answer_ns` at 20 ms, waited in its second
and third turns for the render thread to release one of the second
window's frames, and reported `.release` unanswered when the thread was
not run in time, before the detach it hangs in. The second ran to close
once its held frames were let go, and a turn that found no frame
released within 20 ms was held back, so it counted three turns, not two
("expected 2, found 3"); and both stopped their session while the render
thread could still be drawing, so `stop` too could go unanswered
("expected 4, found 3" frames drawn). Each zui_app test now decides it:
`runToCloseWithAFrameOfEveryWindowFree` waits, bounded and on the
session's release event, before every turn until each open window has a
frame free, so the only wait that can pass the bound is the one the
scripted renderer hangs in, and the first test judges the time spent in
its turns and its `stop`, not its own waits;
`waitForRenderThreadToFinish` closes the queue and waits for the render
thread to end before the `stop` that must succeed. The step that the
second test judges needs no wait: its two frames are held from their
`endFrame`, the first in the renderer's submit until it is let go. The
third found an earlier check of the suite failing first: with
`prompt_ns` at 100 ms, the wait woken before it began (`WakeNotSticky`)
took longer under load. It now runs the suite's check of many windows,
`expectWindowsKeptApart`, which the other hosts of many windows reach
through `findHostViolation`, and is named for it; the stranded wait
lasts until the rescue at `lost_wake_ns`, 300 ms, whatever the load.
Neither `zui_app` nor the suite changed, and no bound was raised.
Measured here on Linux with shard 2's two binaries in ReleaseFast,
pinned to four cores, eight drivers: under four busy loops the tests
passed 800 runs in 800 before and after, so the load was raised until
they failed, to sixteen busy loops with the tests at `nice 19`. There,
before: the first failed 78 times in 800 (77 `.release`, one a turn held
back), the second 41 (31 turns held back, 10 a `stop` unanswered), the
third 9 (`WakeNotSticky`); after: 800 in 800 for each, and 800 in 800
under four busy loops. `test-unit-2` passes in Debug, 404 tests, and the
three pass under ThreadSanitizer.
