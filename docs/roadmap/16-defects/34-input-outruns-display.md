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
  (`core/zui_app/zui_app.zig:913`), and `isDue` is true for any record
  with events in it (`:1027`).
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
  (`core/zui_app/zui_app.zig:906`), and a wait that input ends at once
  would then spin until the clock is ready.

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

- [ ] a conformance case sends many pointer moves within one refresh of
  a Wayland window and sees at most one frame for each frame callback,
  the last move's position in it
- [ ] a press and release within one refresh still make a click
- [ ] the tour with its inspector open and the mouse moving draws no
  more frames a second than the display's rate on Wayland, measured with
  `zui-profile` before and after
- [ ] the X11 and Windows hosts are measured the same way, and fixed or
  shown to be bounded
- [ ] an idle tour still uses no CPU
- [ ] SPEC.md §6.6 and §16.3 say what input does while a surface cannot
  take a frame

**Waits for** nothing.

**Spec.** §6.6, §16.3, §7.1's coalescing of moves.

**Status.** Opened 2026-12-02 from the owner's profiled run of the tour.
Not started.
