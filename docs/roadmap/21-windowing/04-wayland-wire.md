## 21-windowing:04-wayland-wire — Wayland on zui's own wire

The Wayland host speaks the protocol itself and presents its own
buffers.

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
- **F-09: `Surface` is a union of native handles.** `zui.Surface` is a
  closed union in the core: `win32`, `cocoa`, `wayland` (libwayland's
  display and surface), `x11` (an Xlib display), `web`, `offscreen`,
  `terminal`, `wire`, and `library` for a window raylib or sokol_app
  owns (`core/src/surface.zig:45`). The renderer is given no pixel size,
  which it derives as `round(viewport × scale × zoom)`
  (`renderers/sokol/src/renderer.zig:669`), and no window id, so it
  matches windows by raw handle.
- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:24` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:117`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

**Plan.** A wire client as the D-Bus one is: the socket, descriptors
passed with messages, objects by id, and marshalling made at comptime
from the signature tables that are already written. Presentation is the
host's: shared memory for the CPU renderer first, which proves the
client with no GPU, then buffers the GPU backend allocates and shares
with the compositor. The host then owns commit, scale and the frame
callback in one place.

**Done when.**

- [ ] the host passes its conformance suite with no libwayland-client
  and no wayland-egl in the build
- [ ] the tour runs on the CPU renderer through shared memory, and on
  the GPU through shared buffers
- [ ] nothing is allocated for a frame, inside or outside Zig
- [ ] pacing still passes `19-present:03-hosts-keep-time`'s checks

**To settle.** How the GPU's buffers are allocated and shared; default:
by the Vulkan backend, with OpenGL presenting through shared memory
until its own path is written.

**Waits for** `17-draw:03-cpu-reference`,
`19-present:03-hosts-keep-time`, `18-gpu:06-vulkan`.

**Spec.** §16.3, §16.4.

**Status.** Not started.
