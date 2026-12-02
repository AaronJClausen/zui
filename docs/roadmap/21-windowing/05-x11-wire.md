## 21-windowing:05-x11-wire — X11 on zui's own wire

The X11 host speaks the protocol itself.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:24` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:117`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

It carries D-18 (*X11*), under *Made* in `docs/roadmap/decisions.md`.

**Plan.** The same shape as `21-windowing:04-wayland-wire`: connection
and authorization, requests and replies without a blocking round trip on
the UI thread, and presentation through the shared-memory and Present
extensions.

**Done when.**

- [ ] the host passes its conformance suite with no xcb and no Xlib in
  the build
- [ ] no request blocks the UI thread waiting for its reply
- [ ] the duplicated window bookkeeping of the two Linux hosts is one

**Waits for** `21-windowing:04-wayland-wire`.

**Spec.** §16.3, §16.4.

**Status.** Not started.
