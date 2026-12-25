## 19-present:04-loss-and-resize — Loss and resize

A lost device, a lost surface and a resize are ordinary events.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-04: Overflow and failure in the renderer are silent.** sokol_gl is
  set up for 524,288 vertices and 16,384 commands
  (`renderers/sokol/src/renderer.zig:136`) and nothing reads its error,
  so the rest of a frame past either is not drawn. The glyph atlas is
  `create(...) catch null` (`:139`), so text disappears if it fails.
  Present and resize results are discarded
  (`renderers/sokol/src/composition.zig:75`, `:105`). There is no path
  for a lost device.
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

**Plan.** A lost device takes the path a suspended surface already has,
on every host and not only a pushed one. A resize shows no frame of the
wrong size: the host and the swapchain agree on the size a frame was
drawn for. A lost device loses every content stream's ring: the renderer
ends each by the rule of `28-embed:07-cpu-producers`, a slot still lent
keeping its memory, and makes it again under its id once the device is
back, its producer's `acquire` returning null meanwhile, and a producer
in another process is sent its stream's handles again; a child surface
the host loses leaves its stream on its textures until the host places
one again (SPEC.md §16.9). A lost device the program made is never made
again by zui: `zui_app` stops the backend and asks the program for
another through `zuiDevice` (SPEC.md §16.10.9), so the path that
restores zui's own device restores from a device it is handed as well;
that path is built here, and the adopted case is
`31-compute:08-adopted-loss`'s.

**Done when.**

- [ ] a device removed under a running application is recovered with its
  state intact, on each backend that can simulate it
- [ ] a window dragged by its edge shows no stretched or cut frame, on
  each host
- [ ] the conformance suites cover both

**Waits for** `19-present:03-hosts-keep-time`.

**Spec.** §16.3, §16.4, §17.2.

**Status.** Not started.
