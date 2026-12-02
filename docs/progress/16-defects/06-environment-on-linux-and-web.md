## 16-defects:06-environment-on-linux-and-web — The environment the Linux and web hosts leave out

The Linux and web hosts report every setting of the environment their
platform gives them, as the Windows host does.

**Grounding** (at `9647de6`). The Linux host reports the theme,
contrast, reduced motion, reduced transparency, the accent and power
from the desktop's settings portal, UPower and power-profiles-daemon
(`hosts/native/linux/desktop_bus.zig:305` to `:348`), but never
`text_scale`, `locale` or `direction`: the locale is read only for its
compose table (`hosts/native/linux/keyboard.zig:128`). The web host
reports the theme, contrast, reduced motion and transparency, the
locale, the direction, focus and the accent
(`hosts/web/src/host.zig:1160` to `:1167`), but not `text_scale` or
`power`. The Windows host reports all three
(`16-defects:02-windows-host`).

**Plan.** On Linux, `text_scale` from the settings portal's
`org.gnome.desktop.interface` `text-scaling-factor` where the desktop
has it, and `locale` from `LC_ALL`, `LC_MESSAGES` or `LANG` turned into
a BCP 47 tag, with `direction` from the language; the text scale
followed as the portal signals it, and the locale read once at the start
(the owner's decision of 2026-11-28). On the web, `text_scale` from the
page's root font size against the browser's default, and `power` from
the battery where the browser gives it. A setting a platform does not
give stays at its default, and the host's `README.md` lists which.

**Done when.**

- [x] the Linux host's tests report a text scale set on a test session
  bus and follow its change, and report the locale and direction its
  environment variables name
- [x] the web host's tests report the page's text scale and follow its
  change

**Waits for** nothing.

**Spec.** §7.2, §16.3.

**Status.** Done. The Linux host asks the portal's `ReadAll` for
`org.gnome.desktop.interface` beside `org.freedesktop.appearance`,
matches `SettingChanged` for both, and reports `text-scaling-factor` as
`text_scale`, passing over a value not finite and above 0 or not a
double; `hosts/native/linux/locale.zig` turns the first non-empty of
`LC_ALL`, `LC_MESSAGES` and `LANG`, read once when the session opens,
into the locale and its direction (`sr_RS@latin` is `sr-Latn-RS`). The
web host's `PageEnvironment` gains `text_scale`, the root's font size
over the browser's default, followed through two hidden probes'
`ResizeObserver`, and `power`, from `navigator.getBattery()`. Checked:
`hosts/native`'s tests with a test bus, 189 of 193 passing in Debug and
ReleaseSafe (182 of 186 before; the 4 skipped are skipped before too),
the bus daemon's test hearing a text scale in `ReadAll` and its change
signalled; `check` natively and for x86_64-windows and aarch64-windows;
`services -- --check`, `theme -- --check` and the tour's cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
`hosts/web`'s tests in all three modes, `check`, `test-host`, which sets
the page's root font size to 20 px and hears `text_scale` 1.25, then 1
again, `test-demo` in Debug and ReleaseSafe, and `test-site` in Debug
and ReleaseSmall.
