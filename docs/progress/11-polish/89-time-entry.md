## 11-polish:89-time-entry — A time is entered by keys, by steps or by scrolling columns

The time picker offers more than one way in, so each user picks theirs:
typing, plus and minus buttons, or scrolling columns of hours and
minutes as a phone's.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `timePicker` (`core/zui_widgets_data/zui_widgets_data.zig:2218`) takes
  typed digits and arrow keys in its segments, and opens a list of times
  `step_minutes` apart.

**Plan.** A `mode` on `TimePickerOptions`: `.typed` (today's), `.steps`,
a stepper on each segment, and `.columns`, an hour and a minute column
that scroll with momentum and snap, the chosen value centered, and a
12-hour column where the locale uses one. Every mode takes the keys of
every other. The columns share their sliding with
`11-polish:80-dropdown-window` where they can.

**Done when.**

- [x] `Driver` tests set a time in each mode by pointer, wheel, drag and
  keys
- [x] each mode has semantics and works under reduced motion

**Waits for** `11-polish:80-dropdown-window`.

**Spec.** §19.2.1.

**Status.** Done; the owner accepted every mode in the review on
2026-12-18. `TimePickerOptions.mode` (`TimeEntry`): `.typed` (the
default, unchanged), `.steps` (a button either side of each segment, out
of the tab order) and `.columns` (a drum `slidingColumn` for the hours
and the minutes `step_minutes` apart, and with `hour_cycle = .h12` hours
12, 1 to 11 and a column of `day_periods`). Every mode takes typed
digits and Left and Right; in a context with gestures the wheel and a
vertical drag step a segment as they move a column, a later time upward.
`.typed` and `.steps` keep a 24-hour clock; an application reads whether
its locale uses 12 hours from its catalog's `data.time_patterns`, as
`zui_locale` has no query for it yet. Five `Driver` tests set a time in
each mode by pointer, wheel, drag and keys, read each mode's semantics
and set one under reduced motion. To review: the review app's
*TimePicker* previews `steps`, `columns` and `columns_12_hour`; in the
tour, Settings › Notifications' quiet hours (`.steps`) and the captain
portal's delay report's new ETA (`.columns`).
`plugins/zui/guides/widgets.md` names the modes.
