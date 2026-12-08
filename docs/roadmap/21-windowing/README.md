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
| `21-windowing:03-touch-and-pen` Touch and pen on native hosts | not started |
| `21-windowing:04-wayland-wire` Wayland on zui's own wire | not started |
| `21-windowing:05-x11-wire` X11 on zui's own wire | not started |
| `21-windowing:06-link-nothing` Nothing linked but the system's loader | not started |
| `21-windowing:07-terminal-cells` The terminal's cells | not started |
| `21-windowing:08-data-transfer` Data in and out | not started |
| `21-windowing:09-games-input` Input for games | not started |
| `21-windowing:10-fullscreen` Fullscreen | not started |
