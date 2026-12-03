## 31-compute:07-threads — The threads zui runs on

The program knows which threads zui's work runs on, to keep its own off
them.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zui_app` reports, after each frame, the threads its UI task
and its render task ran on, as the OS names them; a test that runs it on
an `Io` of its own and finds no thread zui started but through it.

**Done when.**

- [x] the threads are reported, and none is started but through the
  program's `Io`

**Waits for** `31-compute:01-in-spec`, `19-present:02-the-app-loop`.

**Spec.** §15, §19.5.

**Status.** Done. `zui_app.Threads` and `Session.threads()` report the
thread the UI task last stepped on and the thread the render task last
ran on, as the OS numbers them, each kept in an atomic so a read from
any thread is race-free; `render` is null until the render task has run,
and for ever when frames are submitted on the UI thread. The test "zui
starts no thread: the UI task is the caller's and the render task runs
on one the program's Io ran it on" runs a session on the testing `Io`
wrapped to record every group task it starts and the thread it runs on,
and finds exactly one task started (the render task), the render thread
it reports the one that task ran on and not the caller, every frame
drawn on it, and the UI thread the test's own; the UI-thread submission
test finds `render` null. Measuring tasks (§15.3) are not recorded. Not
run: `-Dzui-sanitize-thread=true` (waits on Linux).
