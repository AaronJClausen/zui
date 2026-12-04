## 20-input:05-system-settings — The interaction settings the system gives

The core and the widgets follow the user's settings for timing and
distance, where the OS has them, in place of constants of zui's own.

**Grounding** (at `9647de6`). Gestures use constants: a touch slop of 8
units, a long press of 0.5 s and a double tap within 0.3 s
(`core/src/interaction.zig:88` to `:91`), whatever the user set. The
environment (SPEC.md §7.2) has no double-click interval, drag distance,
caret blink rate, wheel scroll amount, key repeat, scroll bar
preference, UI font, clock or first day of the week. Adding a field
changes the record, which happens once, in `20-input:01-contract`.

**Plan.** The environment gains, in `20-input:01-contract`: the
double-click interval and distance, the drag threshold, the long-press
time, the caret's blink rate (or none), the lines or pages a wheel step
scrolls, key repeat's delay and rate, whether scroll bars overlay or
stay, the system's UI font and size, a 12- or 24-hour clock, and the
first day of the week. Each host reports what its platform gives
(`GetDoubleClickTime`, `SPI_GETWHEELSCROLLLINES` and their kin on
Windows; the settings portal and `org.gnome.desktop.peripherals` on
Linux; what a browser exposes), and the defaults are today's constants.
The core's gestures and the widgets read them, and
`11-polish:51-follow-the-system` lets the user fix any of them. A need
the design follows that the environment gains, such as `pointing`, which
the pointer need follows, is described once, in `zui_design.settings`
with what it follows (SPEC.md §7.2, §18.3, §18.10), so
`Preferences.from` and `zui_appearance` take it with no other code.

**Done when.**

- [ ] a double-click interval set in the host suite changes what the
  core counts as a double tap
- [ ] each host's conformance reports each setting its platform gives,
  and its `README.md` lists the rest
- [ ] `zig build counts` is unchanged for frames that use none of them

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.2, §11.4, as `20-input:01-contract` writes them.

**Status.** Not started.
