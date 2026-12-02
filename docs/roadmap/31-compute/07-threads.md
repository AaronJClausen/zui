## 31-compute:07-threads — The threads zui runs on

The program knows which threads zui's work runs on, to keep its own off
them.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zui_app` reports, after each frame, the threads its UI task
and its render task ran on, as the OS names them; a test that runs it on
an `Io` of its own and finds no thread zui started but through it.

**Done when.**

- [ ] the threads are reported, and none is started but through the
  program's `Io`

**Waits for** `31-compute:01-in-spec`, `19-present:02-the-app-loop`.

**Spec.** §15, §19.5.

**Status.** Not started.
