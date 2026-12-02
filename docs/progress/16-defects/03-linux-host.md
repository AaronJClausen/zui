## 16-defects:03-linux-host — The Linux host

A window is usable on every compositor the host connects to.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-23: The Linux host.** A decoration is asked for only when the
  compositor offers xdg-decoration
  (`hosts/native/linux/wayland_host.zig:646`), so by the code a
  native-title-bar window has none on a compositor that leaves
  decorations to the client, as GNOME's does; this was not run. A cursor
  shows only with cursor-shape-v1 (`:1257`). The result of dispatching
  pending events is ignored (`:848`). Wheel deltas are not converted to
  layout units (`hosts/native/linux/inbox.zig:88`). The inbox drops as
  Windows' does.

**Plan.** Where the compositor decorates nothing, give a
native-title-bar window a title bar of the host's or the application's
drawing through the chrome regions that exist. Show a cursor without the
cursor-shape protocol. End a window on a protocol error. Convert wheel
deltas as positions are. Keep presses and releases as
`16-defects:02-windows-host` does. It takes the title bar from
`10-reach:01-linux-host`'s remainder.

**Done when.**

- [x] a `.native` window on a compositor without xdg-decoration can be
  moved, resized and closed, checked on one that behaves so
- [x] the pointer shows a cursor on a compositor without cursor-shape-v1
- [x] a protocol error closes the window and does not spin
- [x] the wheel scrolls the same distance at any zoom

**Waits for** nothing.

**Spec.** §7.1, §13.4, §16.3.

**Status.** Done. A native-title-bar window the compositor decorates
nothing of, as Weston and GNOME leave it (or one that answers
client-side), gets a title bar the host draws in a subsurface
(`hosts/native/linux/title_bar.zig`): it moves, maximizes, minimizes,
resizes from its top edge, corners and sides, and closes the window
through `xdg_toplevel`; it shows no title. Without `wp_cursor_shape_v1`
the pointer shows built-in cursor images drawn into shared memory mapped
at `init` (`cursor.zig`, `shm.zig`).
`ZUI_HOST_WAYLAND_IGNORE=xdg-decoration,cursor-shape` and
`ignored_wayland_globals` force both fallbacks, which the host's tests
do on any compositor; on Hyprland the forced bar was seen drawn, and the
tour's cycle with both forced drew 300 frames with diagnostics ok. A
protocol error, provoked in a test by binding a global that does not
exist, delivers a terminate request to every window, and no wait waits
after it. Wheel deltas convert to layout units as positions do. The
inbox, the wire host's, and the web host's merge consecutive moves of
one pointer and drop their oldest move when full, never a press or a
release; the host suite gained two generic cases, a press and release
among 4096 moves, and an event posted to one window between the polls of
two ending the next wait, which the Wayland, X11 and wire hosts pass,
raylib's harness skips (its scripted queue refuses past 16 samples), and
flawed test hosts fail.
