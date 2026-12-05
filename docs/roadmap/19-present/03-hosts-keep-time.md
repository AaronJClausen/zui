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

**Status.** In progress: slices 1 (Wayland), 2 (X11), 3 (the terminal)
and 4 (the web) done. The Wayland host keeps a frame clock for each
window: it binds `wp_presentation`, asks in `zuiPresenting` for the
frame callback and a feedback (up to four in flight, the rest counted)
carried by the frame's commit, reports `shown`, `refresh_ns` and
`predicted` (the first refresh after now) in `zuiFrameClock` and each
record, holds `ready` while its last frame is unanswered (past 100 ms,
as for a hidden window, ready only for input), ends
`zuiWait(.next_display_frame)` at the answer or the predicted refresh,
and appends one `.redraw` on a configure. The X11 host does the same
through the Present extension, opening `libxcb-present.so.0` at run time
(nothing more linked): each window selects `PresentCompleteNotify`,
`zuiPresenting` sends a `PresentNotifyMSC` for the blank after the last
one reported (up to four in flight, the rest counted), whose report
names the frame `shown`; the refresh is the smoothed interval between
blanks reported at most four apart and 50 ms each; it holds `ready` and
the wait as Wayland does, and appends one `.redraw` on an `Expose` or a
new size. Without the extension it reports the defaults, as before.
Xwayland completes a `NotifyMSC` one blank before its target, so the
host asks it for one more (it knows Xwayland by its `XWAYLAND`
extension), and its count moves only as the window's frames are shown
through Present, as a GPU swapchain's are; a window drawn by core
requests, as the CPU renderer's `PutImage`, gets immediate reports
there, measures no refresh and so predicts nothing. The Linux `Host`
forwards both clocks. The gated tests (`ZUI_HOST_TEST_SHOWN_WINDOW`)
pass `findPacingViolation` on Hyprland at 143.975 Hz (Wayland), and on
its Xwayland 24.1.14 (`ZUI_HOST_BACKEND=x11`), presenting pixmaps
through Present, with a refresh measured at 143.98 Hz and 240 frames
paced by `.next_display_frame` in 1.667 s, 143.98 frames a second
(another run, 137.7, a few frames taking two blanks); the X11
conformance suite gains ten tests, nine of them driving the blanks by
hand. The terminal host (`renderers/terminal/`) keeps a frame clock at a
fixed 60 Hz: ticks every sixtieth of a second from `init`, `predicted`
the next tick after the poll, `zuiWait(.next_display_frame)` ending at
it (or at input, a resize or a wake, ready always, since a write to a
slow terminal blocks the submit), `shown` the instant the frame's flush
finished (a stamping output writer, read from any thread), each frame
already inside synchronized output (`Screen.present`), and one `.redraw`
appended on a resize (SIGWINCH, the console's buffer-size record on
Windows, not compiled here beyond `zig build check`). `Terminal.attach`
and `Host.initOn` serve a host on pipes; the package's `conformance`
step passes `findPacingViolation` on one, checks every frame arrives
inside synchronized output, a resize appends one `.redraw`, and an idle
`.on_event` wait sleeps through six ticks until a wake and ends at once
for input or a wake: sixty frames paced by `.next_display_frame` took a
second, 59.97 frames a second. The web host (`hosts/web/`) keeps a frame
clock from the animation frames' timestamps (`AnimationFrameClock`,
`src/animation_frame_clock.zig`, behind a spin lock, since
`zuiPresenting` may come from the submit thread): the worker gives the
host each `requestAnimationFrame` timestamp (`zuiWebHostAnimationFrame`)
before the turn that frame takes, the refresh is the smoothed interval
between them (a whole number of refreshes averages in as one, an
interval under 2 ms or over 50 ms measures nothing, any other replaces
the estimate, as a move to another display makes), and until two frames
have been seen `refresh_ns` is 0 and `predicted` null, as on X11;
`predicted` is the first animation frame after now. `zuiPresenting`
notes the frame, and the first animation frame to begin after it was
presented shows it, so `shown.at` is that frame's timestamp, the best a
page can say, since the browser reports no presentation feedback. Until
then the clock is not `ready`, so `zui_app` neither polls nor declares a
frame, and past 100 ms unanswered it is ready for input alone; a hidden
page forgets the frame and draws nothing. The host is a pushed host, so
there is no `zuiWait(.next_display_frame)`: `.next_display_frame` and
`.immediately` were already an animation frame, and still are. A turn
that asks for no animation frame, a timer or input, asks the platform's
new `watchAnimationFrame` for one that reports its timestamp and takes
no turn, so the last frame of a burst is heard shown without waking the
page (the tour's idle turns stay at the heartbeat's 1.0 a second). One
`.redraw` is appended on a change of the canvas's size or
`devicePixelRatio`, the page shown again and a restored WebGL context.
`zui_testing.findPacingViolation` calls `zuiWait`, which a pushed host
has not, so it passes on the host in `zig build test` through a wrapper
in the host's tests that gives it the `zuiWait` the page's loop is, at
60 and 144 Hz on a scripted display, and an application's loop on it,
one frame for each animation frame at 100 Hz, presented 30 frames in 310
ms with none held back; the pushed host's suite,
`expectPushedHostConforms`, has no pacing check of its own, which a
later slice could add in `zui_testing`. In headless Chromium
(`test-host`, the tour on the web host) the clock measured 16.66 ms,
60.0 Hz, against 58.5 animation frames a second the page counted, every
frame the tour drew on Sea state 9 was a turn taken at an animation
frame, shown by the next (software WebGL draws 3 to 6 frames a second
there, the nearest 175 ms apart), and a resize, a restored context and a
page shown again each reached the tour as a `.redraw`; a headless
browser's WebGL is too slow to show a full 60 frames a second, so that
rate is measured only on the script. Remaining: Windows; acknowledging a
configure in the commit of the frame drawn at its size, with
`unacknowledged_size` (possibly with `19-present:04-loss-and-resize`);
two displays at different rates; on real Xorg, a check that a
`NotifyMSC` is not reported a blank late; and the jitter, before and
after. A hidden window beside an idle one wakes the wait at each
predicted refresh, since the loop asks `.next_display_frame` for the
hidden one; an idle application's CPU is to be measured with the other
hosts.
