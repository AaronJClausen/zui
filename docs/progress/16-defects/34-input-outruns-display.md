## 16-defects:34-input-outruns-display — Input draws frames faster than the display shows them

**Grounding** (at `ee7380d`). With the tour's inspector open and the
mouse moving, the Wayland host draws some 900 frames a second on a 144
Hz display; live mode alone holds at 144. A profiled run of the tour
drew 78,747 frames in 269.7 s, about 290 a second, its waits for events
ending after a median of 0.756 ms. The inspector only shows the rate:
any pointer move draws a frame.

- `zuiWait` holds a frame until the compositor answers the last one's
  callback only for `.immediately` and `.next_display_frame`
  (`hosts/native/linux/wayland_host.zig:973`), and even then input in
  any window ends the wait at once (`:980`, `:983`). For `.on_event`,
  the hold (`frameHold`, `:951`) is never asked.
- `Session.step` draws whenever the host waited
  (`core/zui_app/zui_app.zig:957` at `6d37d69`), and `isDue` is true for
  any record with events in it (`:1072`).
- The inbox merges a move into the move before it only between polls
  (`hosts/native/linux/inbox.zig:25`), so a mouse reporting at 1,000 Hz
  wakes the loop, and draws a frame, for each report.
- The X11 host's `zuiWait` (`hosts/native/linux/x11_host.zig:752`) and
  the Windows host's (`hosts/native/windows/host.zig:1060`) also end on
  input at once; there only a swap that waits for the display could
  bound the rate, which is not measured.
- SPEC.md §6.6 says an animation draws one frame for each display
  refresh and no more, and §16.3 that `zuiWait` returns on input for
  `.on_event`; neither says what input does while a surface cannot take
  a frame. When hosts keep a frame clock
  (`19-present:03-hosts-keep-time`), `step` returns
  `.next_display_frame` without polling while the clock is not ready
  (`core/zui_app/zui_app.zig:950` at `6d37d69`), and a wait that input
  ends at once would then spin until the clock is ready.

**Plan.** Input that arrives while a surface's last frame is not yet
answered stays in its inbox, merged as it already is, and the wait ends
when the surface can take a frame, or when the hold of
`answer_expected_within_ns` runs out, whatever `NextFrame` it was given.
A press, a release, a key or text still ends an idle wait at once when
no frame is in flight, so latency is never worse than one refresh. Say
so in SPEC.md §6.6 and §16.3: input ends a wait only when the surface
can take a frame. Do the same on X11 and Windows by whatever each has
today, or measure that their swap already bounds them, and leave the
rest to `19-present:03-hosts-keep-time`'s frame clocks.

**Done when.**

- [x] a conformance case sends many pointer moves within one refresh of
  a Wayland window and sees at most one frame for each frame callback,
  the last move's position in it
- [x] a press and release within one refresh still make a click
- [x] the tour with its inspector open and the mouse moving draws no
  more frames a second than the display's rate on Wayland, measured with
  `zui-profile` before and after
- [x] the X11 and Windows hosts are measured the same way, and fixed or
  shown to be bounded
- [x] an idle tour still uses no CPU
- [x] SPEC.md §6.6 and §16.3 say what input does while a surface cannot
  take a frame

**Waits for** nothing.

**Spec.** §6.6, §16.3, §7.1's coalescing of moves.

**Status.** Done (2026-12-03). Opened 2026-12-02 from the owner's
profiled run of the tour; the Windows half and the spec were done on
2026-12-02, and the Linux half on 2026-12-03.

- **Windows is bounded by its present, unchanged.** Both the tour and
  `many-windows` submit on the UI thread there (the sokol renderer
  declares no `zui_render_thread`), and the composition swapchain's
  present with a sync interval of one blocks that thread until the
  display takes the frame, so a turn cannot draw faster than the display
  however soon input ends the wait. On a 143 Hz display (an RTX 2060
  SUPER): `zig build many-windows -- --measure-pointer`, new for this
  item, measured an animating window at 144.0 frames a second and the
  same window under 636 posted moves a second, asking for no frame, at
  144.0. The tour, driven by a script posting 1,000 `WM_MOUSEMOVE` a
  second to its window for 5 s after 3 s idle, drew 724 frames (2 in 3 s
  with no input, so about 144 a second while moving); with `--zui-debug`
  724, with `--watch` 750. No host or core code changed.
- **A click within one refresh** still counts on Windows:
  `many-windows -- --check` (and the host suite's many-windows steps)
  send a move, a press and a release in a row and expect one click.
- **Idle:** `zig build tour -- --measure-idle` used 31.3 ms of CPU over
  10 s (0.31% of one core), 6 frames and 5 wakes, before, and 0.0 ms, 6
  frames and 5 wakes after, with no code of the tour's path changed
  between.
- **The spec:** §6.6 *Input waits for the surface* and §16.3's `zuiWait`
  say that input ends a wait only when the surface can take a frame,
  merged meanwhile, ends an idle wait at once with no frame in flight,
  and that a present that waits for the display, as Windows', keeps the
  rule. ARCHITECTURE.md §7 keeps the difference for
  `hosts/native/linux/`.
- **The Wayland host holds input for the compositor.** Input that
  arrives while a window's last frame is unanswered, within
  `answer_expected_within_ns` (100 ms) of its drawing, no longer ends
  `zuiWait`, whatever `NextFrame` it was given: it stays in the inbox,
  moves merged, and the wait ends once the compositor answers (the frame
  callback's `done`) or the hold runs out (`pollWantedAt` in
  `hosts/native/linux/wayland_host.zig`). A close, a terminate request,
  a signal and a wake still end it at once, and with no frame awaiting
  an answer any input does. No core code changed, and ARCHITECTURE.md
  §7's row for `hosts/native/linux/` is closed.
- **Measured** on this machine (i9-10900K, RTX 2060 SUPER, Hyprland on a
  143.98 Hz display, sokol renderer), the tour built with
  `-Dzui-profile=true -Doptimize=ReleaseSafe` and `--zui-debug`, a
  script moving the real pointer across the window through Hyprland's
  `zwlr_virtual_pointer_v1` 1,000 times a second for 5 s after 3 s idle,
  counted by `zui-profile report` (3 s idle alone draws 7 to 8 frames).
  Wayland before: 4,909 and 4,913 frames, about 980 a second; after: 730
  and 730, 144 a second. Without the inspector, before: 5,012.
- **X11 is bounded by its present, unchanged.** The same tour under
  Xwayland with `ZUI_HOST_BACKEND=x11`: 731 frames before and 730 after,
  144 a second (one earlier run before drew 536).
  `zig build many-windows -- --measure-pointer`, which now runs on X11,
  sending `MotionNotify` 948 times a second from a connection of its
  own: animating at 144.0 frames a second, and 144.0 under the moves. On
  Wayland it exits with an error, since a client cannot send itself
  input; the host suite's cases stand for it there.
- **The cases:** the host suite (`hosts/native/linux/conformance.zig`)
  sends 50 moves within one refresh of a window whose last frame is
  unanswered and sees the wait held 90 to 500 ms for `.on_event`,
  `.next_display_frame` and a far `.at`, then one move, the last; over
  20 answered refreshes, one wait and one move, the last, for each; a
  press and release with the moves, answered, arrive as one move, one
  press and one release at the last position; and a press with no frame
  awaiting an answer ends an idle wait at once.
  `many-windows -- --check` still clicks on Wayland and X11.
- **Idle:** `zig build tour -- --measure-idle` after: Wayland 13.6 and
  32.0 ms of CPU over 10 s (0.14 to 0.32% of one core), 6 and 12 frames,
  5 wakes, with the pointer off the window (52 frames with it resting on
  the window); X11 14.4 ms, 6 frames, 5 wakes.
- **Also fixed:** `many-windows` no longer compiled on Linux, its
  Windows-only mover reaching `windowById(...).hwnd` there.
