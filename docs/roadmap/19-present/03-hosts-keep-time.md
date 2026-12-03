## 19-present:03-hosts-keep-time — Every host keeps time

Each host implements the frame clock with the best its platform has, and
owns its commit.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5; its lines confirmed at
`6c8fd8e`).

- **F-07: The contract has no display timing.** `NextFrame` is
  `immediately`, `at` or `on_event`, and `FrameParams` is `now`,
  viewport, scale and zoom (`core/src/record.zig:40`, `:276`; the
  contract's `FrameClock` is now `:304`). `now` is read when the host is
  polled. Each host then improvises: Windows and X11 return at once from
  `.immediately` (`hosts/native/windows/host.zig:1060`, `:1064`,
  `hosts/native/linux/x11_host.zig:752`, `:755`), so the rate is however
  long the swap blocks; Wayland holds for its frame callback inside
  `zuiWait`, for all windows together
  (`hosts/native/linux/wayland_host.zig:988`, its hold `:963`); the
  terminal does not pace at all
  (`renderers/terminal/src/terminal.zig:85`, `Terminal.wait` at `:83`).
- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:1102`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:1169`, `:1173`), though `zui_app` now calls
  `zuiPresenting` in `submit` (`:1428`). Nothing synchronizes a resize
  with the frame drawn for it on any host. No host appends the `.redraw`
  event; a single pulled window redeclares after every wait to make up
  for it (`host_waited`, `core/zui_app/zui_app.zig:952`, `:1015`).

**Plan.** Windows from the compositor's own clock or a waitable
swapchain; Wayland from frame callbacks and presentation feedback, for
each surface; X11 from the Present extension; the web from the animation
frame's timestamp; the terminal at a fixed rate inside synchronized
output. Each host appends `.redraw` to the record when its platform asks
for a redraw (moved from `19-present:02-the-app-loop`).

**Done when.**

- [ ] every host passes the pacing checks of `19-present:01-contract`
- [ ] an animation draws one frame for each display refresh and no more,
  on each host
- [ ] two windows on displays of different rates each run at their own
- [ ] a hidden or covered window draws nothing, and an idle application
  still uses no CPU
- [ ] the jitter of an animation's frames is measured on each host,
  before and after
- [ ] each host appends `.redraw` when its platform asks for a redraw

**Waits for** `19-present:02-the-app-loop`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`. `18-gpu:03-direct3d` waits only on CI, which matters
only for the Windows slice.

**Spec.** §6.6, §16.3; the frame clock as `19-present:01-contract`
writes it.

**Status.** In progress: slice 1 (Wayland) done. The Wayland host keeps
a frame clock for each window: it binds `wp_presentation`, asks in
`zuiPresenting` for the frame callback and a feedback (up to four in
flight, the rest counted) carried by the frame's commit, reports
`shown`, `refresh_ns` and `predicted` (the first refresh after now) in
`zuiFrameClock` and each record, holds `ready` while its last frame is
unanswered (past 100 ms, as for a hidden window, ready only for input),
ends `zuiWait(.next_display_frame)` at the answer or the predicted
refresh, and appends one `.redraw` on a configure; the Linux `Host`
forwards both calls, X11 reporting the defaults. The gated test
(`ZUI_HOST_TEST_SHOWN_WINDOW`) passes `findPacingViolation` on Hyprland
at 143.975 Hz. Remaining: slice 2, X11 through the Present extension;
then the terminal, the web and Windows; acknowledging a configure in the
commit of the frame drawn at its size, with `unacknowledged_size`
(possibly with `19-present:04-loss-and-resize`); two displays at
different rates; and the jitter, before and after. A hidden window
beside an idle one wakes the wait at each predicted refresh, since the
loop asks `.next_display_frame` for the hidden one; an idle
application's CPU is to be measured with the other hosts.
