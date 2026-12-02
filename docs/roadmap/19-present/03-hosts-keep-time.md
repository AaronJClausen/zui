## 19-present:03-hosts-keep-time — Every host keeps time

Each host implements the frame clock with the best its platform has, and
owns its commit.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-07: The contract has no display timing.** `NextFrame` is
  `immediately`, `at` or `on_event`, and `FrameParams` is `now`,
  viewport, scale and zoom (`core/src/record.zig:40`, `:257`). `now` is
  read when the host is polled. Each host then improvises: Windows and
  X11 return at once from `.immediately`
  (`hosts/native/windows/host.zig:1005`,
  `hosts/native/linux/x11_host.zig:754`), so the rate is however long
  the swap blocks; Wayland holds for its frame callback inside
  `zuiWait`, for all windows together
  (`hosts/native/linux/wayland_host.zig:787`); the terminal does not
  pace at all (`renderers/terminal/src/terminal.zig:87`).
- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).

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
`18-gpu:04-opengl`.

**Spec.** §6.6, §16.3; the frame clock as `19-present:01-contract`
writes it.

**Status.** Not started.
