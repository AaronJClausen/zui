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

- [x] a double-click interval set in the host suite changes what the
  core counts as a double tap
- [x] each host's conformance reports each setting its platform gives,
  and its `README.md` lists the rest
- [x] `zig build counts` is unchanged for frames that use none of them

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.2, §11.4, as `20-input:01-contract` writes them.

**Status.** Done, but for the Windows host's tests, which have only been
compiled, for CI to run. Each host reports each setting its platform
gives and sends none it does not: Windows all but the long press; Linux
GNOME's through the settings portal, key repeat from
`wl_keyboard.repeat_info` or XKB's controls, and `LC_TIME`'s first
weekday through glibc; the web host the hour cycle and the first
weekday; the terminal none. Every conversion on the native hosts is a
pure function in `hosts/native/shared/`, tested on every OS. The host
suite sets the double click's interval through a host's harness and the
core counts the same two clicks as a double click or as two. A focused
field's caret blinks by the setting, asking for a frame only at each
flip and never while steady; a held stepper button repeats by the key
repeat, an interval of 0 meaning keys do not repeat; a scrollbar stays
shown where the user keeps scroll bars shown. `scroll_bars` now defaults
to `overlay`, which is what the widgets did before a host reported it
(the owner's choice, 2026-12-08), so nothing looks different until a
system says `always`. The UI font is reported and no skin follows it
before `12-font-system:06-system-font-fallback`. None of these is a need
of the design, so `zui_design.settings` describes none.
`zig build counts` is identical in instructions in every scenario.
