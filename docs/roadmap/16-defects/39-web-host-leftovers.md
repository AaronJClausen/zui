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

- [x] each finding has a test that failed before its fix, or a line in
  the Status saying why it is no bug
- [x] ten contexts lost and restored leave the memory's size as the
  first left it
- [x] the README and the help say what the build does

**Waits for** nothing.

**Spec.** §16.3, §19.4.

**Status.** Done 2026-12-07. Opened 2026-12-07.

- **A lost context** leaked 793 KB: ten grew the tour's memory by
  7,929,856 bytes, the GPU and its backend reserving their tables again,
  10 allocations a restart on the recording backend. The GPU renderer
  now keeps what a stopping backend frees (`BackendMemory`) and starts
  it again there. Ten restarts allocate nothing, and `test-host` loses
  ten contexts and finds the memory as large as before the first.
- **Zoom.** `TourSession` now divides pointers and wheels as `HostOn`
  does, by one function, `browser_input.inLayoutUnits`. Its test runs in
  `zig build test`.
- **A slower display.** 120 to 60 Hz stayed at 120. Thirty animation
  frames in a row, each asked for in the first half of a refresh and
  each the same two or more refreshes late, now replace the estimate:
  half a second at 60 Hz. A page that misses frames now and then, or
  whose turns outlast a refresh, keeps it, so a page whose every turn
  outlasts half the old refresh also keeps it after such a move. 144 to
  60 Hz was right already.
- **Two limits for one frame.** Both are `largest_frame_bytes`, 4 MiB,
  so the client reserves 3 MiB more.
- **A change of scale** is no bug: in Chromium 158, moved between real
  headless screens of 1, 1.5 and 2, `devicePixelRatio` is already the
  new one when the media query's change is heard. The comment that said
  otherwise is gone, and `test-host` moves the window between the
  screens with the canvas at one CSS size.
- **A timer replaced.** Input now keeps a timer due by the next
  animation frame, whose turn takes the input too.
- **Words.** `test-demo` decodes 336 frames, 14 screens of 24, and
  compares 312 from the worker, which walks 13. The tour follows
  `navigator.language`, but has messages in English alone. `.paths`,
  `-Dbrowser`'s help and the README say what the build does.
