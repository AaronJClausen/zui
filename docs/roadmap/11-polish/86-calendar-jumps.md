## 11-polish:86-calendar-jumps — A calendar jumps to today, the selection and a range's ends

Buttons that move the calendar to today, to the selected day, and to the
start or end of the range, each shown only when its target exists and is
not already in view.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `CalendarOptions` has `today`
  (`core/zui_widgets_data/zui_widgets_data.zig:1479`,
  `pub const CalendarOptions`) and a `range`; the calendar shows one
  month.

**Plan.** A row of small buttons under the heading, each a target: today
when `today` is given and not shown; the selected day when there is one
and it is not shown; the range's start and end likewise. Their words are
the application's to replace, and they have semantics and keys.

**Done when.**

- [ ] a test shows each button only when its target exists and is out of
  view, and each moves the view there
- [ ] the review shows the row at every spacing and text size

**Waits for** `11-polish:84-month-and-year`.

**Spec.** §19.2.1.

**Status.** Built, waiting on the owner's review of the row of jump
buttons in the review's `Calendar` previews,
`range_and_today_in_other_months` (today, the range's start and its end,
out of view) and, at every spacing and text size, in every other
`Calendar` and `DatePicker` preview, where the row now sits under the
heading. Done: `CalendarOptions.jump_buttons` (on by default),
`DateNames.show_today`, `show_chosen_day`, `show_range_start` and
`show_range_end`, SPEC.md §19.2.1, and tests in
`core/zui_widgets_data/tests.zig`: each button shown only when its
target exists, is out of view and can be chosen; each moves the view
there, closes an open picker and focuses the grid; the calendar keeps
its size whichever show. Choices: the row's height is always reserved
when `jump_buttons` is on, because the chosen day is always a target;
the chosen day's button shows only without a `range`, since the range's
ends are the selection then; the end's button shows only when its month
differs from the start's; the buttons read as `calendar_previous` with
their word, so no new `Part`; the row is clipped at the calendar's
width, with at most three buttons (today, start, end) that fit it at the
sizes tried in the tests only, not yet at the review's largest text.
Remains: the owner's review.
