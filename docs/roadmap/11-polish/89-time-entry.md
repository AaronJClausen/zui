## 11-polish:89-time-entry — A time is entered by keys, by steps or by scrolling columns

The time picker offers more than one way in, so each user picks theirs:
typing, plus and minus buttons, or scrolling columns of hours and
minutes as a phone's.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- `timePicker` (`core/zui_widgets_data/zui_widgets_data.zig:1760`) takes
  typed digits and arrow keys in its segments, and opens a list of times
  `step_minutes` apart.

**Plan.** A `mode` on `TimePickerOptions`: `.typed` (today's), `.steps`,
a stepper on each segment, and `.columns`, an hour and a minute column
that scroll with momentum and snap, the chosen value centered, and a
12-hour column where the locale uses one. Every mode takes the keys of
every other. The columns share their sliding with
`11-polish:80-dropdown-window` where they can.

**Done when.**

- [ ] `Driver` tests set a time in each mode by pointer, wheel, drag and
  keys
- [ ] each mode has semantics and works under reduced motion

**Waits for** `11-polish:80-dropdown-window`.

**Spec.** §19.2.1.

**Status.** Not started.
