## 16-defects:35-host-settings-unset — Every native example and test sets the host settings `init` reads

No host starts from a setting nobody wrote.

**Grounding** (at `697249cd`, from the comment audit of `hosts/`: read
in the code, not reproduced). On Linux, `examples/material.zig` and
`examples/theme.zig` make the host with `gpa.create` and never set
`ignored_wayland_globals`, which `init` copies (`linux/host.zig:122`),
so it is read undefined; the Linux `Host` has no `setFieldsToDefaults`,
as Windows' has. The tests behind `ZUI_HOST_TEST_SHOWN_WINDOW` leave
fields unset too: `linux/conformance.zig:1281` and `:1338`
`service_fake`, `system_material_unavailable`, `forced_blur_offers` and
`ignored_globals`, and `linux/x11_conformance.zig:2016` the middle two.
On Windows, `windows/conformance.zig:32-47` (`openWith`, `start`) leaves
`forced_display_color`, `system_material_unavailable` and
`forced_window_shows_frames` unset unless a test sets them, and the
tests that call `start` themselves may skip `forced_accent` and
`service_fake`. `503856c5` fixed the same mistake in
`examples/remote.zig`. Beside them, the `tour` step's help
(`build.zig:59`) says `--frames 300 --cycle 30` visits every screen; it
visits 10 of 14.

**Plan.** Give the Linux `Host`, `WaylandHost` and `X11Host` a
`setFieldsToDefaults`, and call it, on both systems, wherever a host is
made from undefined memory. Then set only what a test or an example
changes. The help names `--visit-every-screen 30`.

**Done when.**

- [x] no example or test in `hosts/native/` starts a host from a field
  it did not set
- [x] `material -- --check` and `theme -- --check` pass on Linux, and
  the Windows suite on Windows
- [x] the `tour` step's help names a command that visits every screen

**Waits for** nothing; its Windows half runs on Windows.

**Spec.** §16.3.

**Status.** Done: on 2026-12-22, on Windows 11, `zig build test` in
`hosts/native/` passes in Debug and ReleaseSafe, 187 of 188 tests; the
one skipped is the shown-window pacing check, which passes with
`ZUI_HOST_TEST_SHOWN_WINDOW=1`. `shared/field_defaults.zig` holds the
one `setToDefaults`, which Windows' `Host`, and the Linux `Host`,
`WaylandHost` and `X11Host` call from their `setFieldsToDefaults`. The
Linux `Host` starts its backend from defaults, so `initWayland` and
`initX11` no longer write defaults by hand. Every place a host is made
from undefined memory now calls it: `examples/material.zig` and
`examples/theme.zig` (one call, the `switch` gone), the Wayland harness
(`openReading` and the two shown-window tests), the X11 harness (`open`
and the two shown-window tests) and the Windows harness (`start`).
Windows' tests that set `forced_display_color`,
`system_material_unavailable`, `forced_window_shows_frames` or
`forced_scale` before `start` now set them on `HiddenWindow`, which
`start` copies after the defaults. The `tour` step's help names
`-- --visit-every-screen 30`. Checked on Linux: `check`,
`check -Dtarget=x86_64-windows`, `material -- --check`,
`theme -- --check`, `test`, `conformance` on Wayland and with
`ZUI_HOST_BACKEND=x11`, and the shown-window tests on both.
