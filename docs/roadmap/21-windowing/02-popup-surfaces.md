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

**Beside it.** `16-defects:99-first-frame-placement` builds the part of
`adjust` that needs no window system, choosing a side and sliding inside
the viewport in the layout; this item's popups fall back to it.

**Waits for** `21-windowing:01-window-operations`,
`19-present:03-hosts-keep-time`.

**Spec.** §7.3, §8.4, §16.3.

**Status.** Not started.
