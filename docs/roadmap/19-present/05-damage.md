## 19-present:05-damage — Damage

A frame that changes little draws and presents little.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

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

**Plan.** The drawing stage compares a frame's layers with the last
one's and gives the region that changed; a backend redraws and presents
that region where its swapchain allows. A content stream whose newest
finished frame changed damages its element's clip, and one that is a
layer damages nothing of zui's, so a minimap over an idle UI redraws
only its element (SPEC.md §16.9). A `.cpu` producer names the regions of
its picture it changed in `write`'s `changed`
(`28-embed:07-cpu-producers`), so only those are redrawn: the capability
test of 2026-12-16 (`zui-effect-capability-test`,
`notes/zui-friction.md`) repainted a whole window each frame where only
a band moved.

**Done when.**

- [ ] a blinking caret redraws its own rectangle, shown by a count of
  pixels drawn
- [ ] an unchanged frame is not presented again
- [ ] a `.cpu` stream that reports a changed region copies only that
  region's bytes, shown by `bytes_uploaded`
- [ ] the cost of finding the damage is within a budget set here

**Waits for** `19-present:03-hosts-keep-time`, and for a stream's
regions `28-embed:07-cpu-producers`.

**Spec.** §13.2; damage is to be written by this item.

**Status.** Not started.
