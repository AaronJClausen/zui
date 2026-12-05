## 32-stats:07-launch-key — The key that opens the viewer

In a build with statistics, a key combination opens the viewer on the
running application, on every target, with no code in the application
and nothing drawn in it.

**Grounding** (at `7c29140`).

- `zui_app` sees each record before the application, in each window's
  turn (`stepEveryWindow`, `core/zui_app/zui_app.zig:1044`), and hands
  it to `zuiRecord`.
- `zui_profile` starts its viewer through the `Io` when it is on the
  `PATH`, and prints the command when it is not
  (`core/zui_profile/collector.zig:483`).
- A browser opens a window only in the handler of a person's gesture; a
  key press is one, and the page's own handler of the key runs before
  the record reaches the application's worker.
- `20-input:02-core-modules-adopt` changes the key events the record
  carries.

**Plan.**

- `zui_app.Options` names the combination, only in builds with
  statistics; `zui_app` takes it out of the record before the
  application sees it.
- Native: `zui_app` starts `zui-stats --attach <pid>` through the `Io`,
  or prints the command when it is not on the `PATH`.
- The web: the page's handler of the key opens `stats.html` with
  `noopener` while handling it, and the record's copy of the key is
  dropped as natively.
- The terminal: as native, the viewer a window of its own where there is
  a display, the command printed where there is not.

**Done when.**

- [ ] the combination opens the viewer attached to the tour on Wayland,
  X11, Windows and the web, and the tour never sees the key
- [ ] a build without statistics passes the key to the application, and
  naming a combination in it is a compile error

**Waits for** `32-stats:06-viewer`, `20-input:02-core-modules-adopt`.

**Spec.** The section on `zui_stats`; §19.5.

**Status.** Not started.
