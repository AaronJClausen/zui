# 21-windowing: Windowing

Stage 21 of SPEC.md §21, in waves 4 and 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.9): window operations, popup
surfaces, touch and pen on native hosts, input for games; Wayland and
X11 on zui's own wire, presenting their own buffers; nothing linked but
libc on Linux; the terminal's cells: grapheme clusters, widths,
attributes and color depths; data in and out beyond text. What a window
system offers that zui does not yet use, and then the wire itself.

**Done when:** a menu at a window's edge extends past it; a pan, a pinch
and a long press work on a touch screen on Windows and Wayland; the
Linux host passes its suite with no libwayland-client, xcb or Xlib in
the build, and cross-compiles with no sysroot.

**Status.** Not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `21-windowing:01-window-operations` Window operations | not started |
| `21-windowing:02-popup-surfaces` Popup surfaces | not started |
| `21-windowing:03-native-touch-and-pen` Touch and pen on native hosts | not started |
| `21-windowing:04-wayland-on-its-own-wire` Wayland on zui's own wire | not started |
| `21-windowing:05-x11-on-its-own-wire` X11 on zui's own wire | not started |
| `21-windowing:06-link-nothing` Nothing linked but the system's loader | not started |
| `21-windowing:07-terminal-cells` The terminal's cells | not started |
| `21-windowing:08-data-transfer` Data in and out | not started |
| `21-windowing:09-games-input` Input for games | not started |

---

## 21-windowing:01-window-operations — Window operations

An application changes its windows after they open, and a host holds as
many as were declared.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-18: A frame can ask the host for a cursor and a caret, and nothing
  else.** `HostRequests` is `cursor` and `text_input.caret`
  (`core/src/record.zig:250`). A window's title, size and state are
  fixed when it opens (`core/src/host.zig:35`). No host makes a popup:
  every window is top-level, at most four of them
  (`hosts/native/windows/host.zig:53`,
  `hosts/native/linux/x11_host.zig:99`), and the Wayland host binds no
  popup: the positioner request sits in its tables, untyped and unused
  (`hosts/native/linux/wayland.zig:150`).
- **F-28: `zui_app` fixes the renderer in ways a choice at run time
  cannot use.** `contextConfig` copies one renderer type's declarations
  into the context (`core/zui_app/zui_app.zig:32`). A renderer's `init`
  takes a surface and optionally the text, with no allocator, `Io` or
  preference (`:647`, `:1231`). `zui_render_thread` is a comptime
  constant (`:750`). Lowering is decided at comptime alone (SPEC.md
  §13.3). A host holds four windows in fixed slots, the owner's choice
  over a comptime parameter (`roadmap/decisions.md`).

It carries D-07 (*How many windows a host holds*), under *Made* in
`roadmap/decisions.md`.

**Plan.** Title, size and its limits, fullscreen, minimize, maximize,
the icon and the application's id, as requests. A host's window count is
a comptime parameter.

**Done when.**

- [ ] each operation works on Windows, Wayland and X11, and answers
  "unavailable" where a platform has none
- [ ] a host built for one window holds no storage for more

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.3, §16.3.

**Status.** Not started.

## 21-windowing:02-popup-surfaces — Popup surfaces

A menu, a tooltip or a dropdown can leave its window.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-18: A frame can ask the host for a cursor and a caret, and nothing
  else.** `HostRequests` is `cursor` and `text_input.caret`
  (`core/src/record.zig:250`). A window's title, size and state are
  fixed when it opens (`core/src/host.zig:35`). No host makes a popup:
  every window is top-level, at most four of them
  (`hosts/native/windows/host.zig:53`,
  `hosts/native/linux/x11_host.zig:99`), and the Wayland host binds no
  popup: the positioner request sits in its tables, untyped and unused
  (`hosts/native/linux/wayland.zig:150`).

**Plan.** A floating element anchored to another already describes a
popup. Where the host can, it becomes a surface of its own, anchored by
the same rules the window system uses; where it cannot, as in a browser
or a terminal, it stays a layer in the window. The application's code is
the same either way.

**Done when.**

- [ ] a menu at a window's edge extends past it on Windows, Wayland and
  X11
- [ ] the same menu is drawn inside the surface on the web and the
  terminal
- [ ] focus, dismissal and semantics behave the same in both

**Waits for** `21-windowing:01-window-operations`,
`19-present:03-hosts-keep-time`.

**Spec.** §7.3, §8.4, §16.3.

**Status.** Not started.

## 21-windowing:03-native-touch-and-pen — Touch and pen on native hosts

The gestures built in stage 7 can be reached on Windows and Linux.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-17: Touch and pen reach zui only in the browser.** The Windows
  host reads legacy mouse messages and reports every pointer as a mouse
  (`hosts/native/windows/host.zig:475`, `:1291`); nothing handles
  `WM_POINTER`. The Wayland host takes a seat's pointer and keyboard
  only (`hosts/native/linux/wayland_host.zig:1304`). The X11 host uses
  the core protocol and XKB. Only the web host, through Pointer Events,
  sends touch and pen (`hosts/web/web/input_recorder.mjs:123`).

**Plan.** Pointer messages on Windows; the seat's touch and the tablet
protocol on Wayland; the input extension on X11. Each reports contacts
as the web host already does.

**Done when.**

- [ ] a pan, a pinch and a long press work on a touch screen on Windows
  and on Wayland
- [ ] a pen reports pressure and tilt
- [ ] the host suite injects contacts on each

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.1, §11.4.

**Status.** Not started.

## 21-windowing:04-wayland-on-its-own-wire — Wayland on zui's own wire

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

## 21-windowing:05-x11-on-its-own-wire — X11 on zui's own wire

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

It carries D-18 (*X11*), under *Made* in `roadmap/decisions.md`.

**Plan.** The same shape as `21-windowing:04-wayland-on-its-own-wire`:
connection and authorization, requests and replies without a blocking
round trip on the UI thread, and presentation through the shared-memory
and Present extensions.

**Done when.**

- [ ] the host passes its conformance suite with no xcb and no Xlib in
  the build
- [ ] no request blocks the UI thread waiting for its reply
- [ ] the duplicated window bookkeeping of the two Linux hosts is one

**Waits for** `21-windowing:04-wayland-on-its-own-wire`.

**Spec.** §16.3, §16.4.

**Status.** Not started.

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

**Waits for** `21-windowing:05-x11-on-its-own-wire`, `18-gpu:04-opengl`,
`18-gpu:06-vulkan`.

**Spec.** §3.5, §16.3.

**Status.** Not started.

## 21-windowing:07-terminal-cells — The terminal's cells

A terminal draws text of any script in the right columns, with the
attributes and colors it has.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-21: Cells are not a unit the core knows.** The terminal maps 8 ×
  16 layout units to a cell inside its own package
  (`renderers/terminal/src/root.zig:27`), and paints a cell when its
  center lies in a command's bounds
  (`renderers/terminal/src/cells.zig:27`). The core snaps to pixels only
  (`core/src/emission.zig:287`). The cell size has three sources. Every
  codepoint takes one cell (`text/glyphs/src/layout.zig:90`), and the
  screen assumes the cursor moved one column
  (`renderers/terminal/src/screen.zig:52`). A cell is a codepoint and
  two colors (`renderers/terminal/src/cells.zig:5`).

**Plan.** A cell holds a grapheme cluster, its width, its attributes and
a link. The host learns what the terminal can do by asking it, and
colors are lowered to what it has. Partial blocks draw what is thinner
than a cell. The decoder reads the fuller keyboard and mouse protocols
where they are offered.

**Done when.**

- [ ] a row with wide characters, emoji and combining marks stays
  aligned, in the snapshots
- [ ] the tour is legible in 16 colors, in 256 and in true color
- [ ] bold, italic, underline and a link are drawn where a style asks
- [ ] a key's release and its full modifiers arrive on a terminal that
  reports them

**Waits for** `19-present:06-units-for-cells`,
`12-font-system:04-shaping`, `16-defects:04-terminal-host`.

**Spec.** §9.4, §16.4.

**Status.** Not started.

## 21-windowing:08-data-transfer — Data in and out

The clipboard and drags carry more than text, in both directions, and
files arrive as what the platform grants.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-19: Lifecycle and environment stop short of mobile.** Dialogs,
  drops and file watching speak paths, not grants
  (`core/src/services.zig:57`).

**Plan.** Formats beyond text on the clipboard; a drag that leaves the
window; a file as a grant the host gives, which is a path on a desktop
and a handle in a sandbox.

**Done when.**

- [ ] an image is copied and pasted between a zui application and
  another, on Windows, Wayland and X11
- [ ] a drag begun in a zui window drops into another application
- [ ] the same code opens a chosen file on a desktop and in a browser

**Waits for** `20-input:03-requests-in-the-frame`.

**Spec.** §7.1, §7.3, §14.

**Status.** Not started.

## 21-windowing:09-games-input — Input for games

A game reads devices as devices.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-16: Pointer, wheel and key events carry too little.** A pointer
  event has no modifiers and three buttons (`core/src/input.zig:14`,
  `:27`), so a table cannot add to a selection with a click
  (ARCHITECTURE.md §7). `Wheel` is a position and a delta: no unit, no
  phase, no modifiers (`:94`), though SPEC.md §7.1 says "precise or in
  lines". A key is a logical key and an opaque scancode (`:203`), with
  no keypad, media or keys past F12; physical keys are open question 1
  (SPEC.md §22). There are no gamepad events, no relative pointer motion
  and no pointer lock.

**Plan.** Gamepads as events, with rumble as a request; pointer lock,
relative motion and a hidden cursor; keys by physical position.

**Done when.**

- [ ] a gamepad's sticks, triggers and buttons arrive on Windows, Linux
  and the web, and still navigate the widgets
- [ ] a locked pointer reports motion without limit and is released on
  Escape or loss of focus
- [ ] a binding by physical key holds across keyboard layouts

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.1, §7.3.

**Status.** Not started.
