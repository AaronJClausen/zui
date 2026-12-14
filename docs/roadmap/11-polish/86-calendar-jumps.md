## 11-polish:86-calendar-jumps — A calendar jumps to today, the selection and a range's ends

Buttons that move the calendar to today, to the selected day, and to the
start or end of the range, each shown only when its target exists and is
not already in view.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `CalendarOptions` has `today`
  (`core/zui_widgets_data/zui_widgets_data.zig:1482`) and a `range`; the
  calendar shows one month.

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

**Status.** Not started.
