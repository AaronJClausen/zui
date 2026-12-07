## 16-defects:39-web-host-leftovers — The web host's memory, zoom, refresh and limits

What the comment audit suspected of the web host is reproduced and
fixed, or shown to be right.

**Grounding** (at `697249cd`, from the comment audit of `hosts/`: read
in the code, not reproduced).

- **A lost context leaks.** `restartBackend`
  (`renderers/gpu/src/renderer.zig:298`) is thought to reserve the WebGL
  backend's tables again, and the application's allocator never frees
  (`src/shared_memory.zig:77-81`). A test in
  `renderers/webgl/src/renderer.zig:171` says the backend starts again
  in the memory `init` reserved, so measure first.
- **Zoom.** `TourSession.pollInto` (`src/tour_session.zig:143`) divides
  the viewport by zoom, but not pointer positions or wheel deltas, which
  `HostOn` divides.
- **A slower display.** After a move from 120 to 60 Hz, `measureRefresh`
  (`src/animation_frame_clock.zig:96`) reads each interval as two
  refreshes and stays at 120 Hz.
- **Two limits for one frame.** The tour's frame may be 4 MiB, while the
  client holds 1 MiB (`src/frame_stream.zig:28`), so it can refuse a
  frame the tour wrote.
- **A change of scale.** `scaleChanged` (`web/host_page.mjs:55`) reads
  `devicePixelRatio` at once, though the comment above says it is not
  updated yet, so the next change may be missed.
- **A timer replaced.** `needTurn` (`src/host.zig:388`) replaces a timer
  with an animation frame even when the timer is due sooner.
- **Words.** `build.zig.zon:17` leaves `tests` out of `.paths`;
  `-Dbrowser`'s help (`build.zig:60`) names only `test-draw`; and
  `README.md` says 312 frames (`:87`, `:157`) for what may be 14 screens
  of 24, and that the tour does not show `navigator.language` (`:320`).

**Plan.** Write a failing test for each first: the clock and `needTurn`
on the scripted platform, the zoom through `TourSession`, the memory by
counting pages over ten lost contexts, the scale in headless Chromium.
Fix the ones that fail, and correct the words from what the code does.

**Done when.**

- [ ] each finding has a test that failed before its fix, or a line in
  the Status saying why it is no bug
- [ ] ten contexts lost and restored leave the memory's size as the
  first left it
- [ ] the README and the help say what the build does

**Waits for** nothing.

**Spec.** §16.3, §19.4.

**Status.** Not started. Opened 2026-12-07.
