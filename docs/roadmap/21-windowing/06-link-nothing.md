## 21-windowing:06-link-nothing — Nothing linked but the system's loader

A Linux build of zui links libc and nothing else, and finds the rest
when it runs.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:24` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:117`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

**Plan.** xkbcommon, EGL and Vulkan are loaded at run time, each with
what happens when it is absent: a built-in keymap, the next backend, the
CPU renderer.

**Done when.**

- [ ] `hosts/native/build.zig` names no system library but libc on Linux
- [ ] the Linux host and its targets cross-compile from Windows with no
  sysroot
- [ ] on a machine with none of the three libraries, a window opens and
  types
- [ ] the Linux link workaround is removed, or its remaining cause
  recorded

**To settle.** Writing zui's own keymap compiler; default: not yet,
since xkbcommon is the system's as a driver is.

**Waits for** `21-windowing:05-x11-wire`, `18-gpu:04-opengl`,
`18-gpu:06-vulkan`.

**Spec.** §3.5, §16.3.

**Status.** Not started.
