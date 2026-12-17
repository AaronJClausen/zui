## 11-polish:85-today-marker — Today is marked so it reads as today

The calendar's mark for today looks like a focus ring, and does not say
what it means. Try several marks and choose one.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- Today was the part `calendar_today`, chosen in `calendarDay`
  (`core/zui_widgets_data/zui_widgets_data.zig:1949`) after a selected
  or in-range day, so today inside a range was not marked at all. Its
  mark is now `calendarTodayMark` (`:1992`), on the day's own part.

**Plan.** Draw today's mark on top of the day, inset by the border width
and a gap, so it shows over a selection or a range, and try in the
review:

- a border alone, inset, on top;
- a fill of another color with no border, its text's color chosen for
  contrast against it;
- a fill and a border, the text likewise;
- any of these with a tooltip, "Today", on hover;

and let the owner choose. The tooltip's word is the application's to
replace.

**Done when.**

- [x] today is marked over a selected day and inside a range, in a test
  of the commands
- [x] its text meets contrast in every scheme and color adjustment
- [ ] the owner has chosen the mark

**Waits for** `11-polish:83-date-range-shapes`.

**Spec.** §19.2.1.

**Status.** Built, waiting on the owner's choice of mark in the review.
`CalendarOptions.today_mark` (and `DatePickerOptions.today_mark`), a
`TodayMark`, sets how today's day is marked: `look` is `ring` (the
default), `fill` or `fill_and_ring`, and `tooltip` (off by default)
names the day on hover with `DateNames.today`, "Today" in English. The
mark is a box inset from the day by the border width and a `hair` gap,
drawn inside the day's own part, so it shows over a chosen day and a
range's band; its ring takes the day's text color over those, and the
accent elsewhere. The fill is the new part `calendar_today_filled` (the
secondary container, its text `on_secondary_container`), so its text
contrast is the design's pairing. Tests
(`core/zui_widgets_data/tests.zig`): the commands of a ring over a
chosen day, inside a range and alone, of a fill with and without a ring,
and of the tooltip with a replaced word; nine new `Calendar` previews
(`today_fill`, `today_fill_and_ring`, and
`today_{ring,fill,fill_and_ring}_over_chosen_day` and `_over_range`, and
`today_ring_over_range_end`) put every treatment through the glance
audit in every scheme, density and color adjustment, which passes. The
month and year pickers still ring the current month and year with
`calendar_today`. To look at: the review's `Calendar` previews named
`today_*`; the owner chooses the default `look` and whether the tooltip
is on. The tooltip is not in the previews, since it shows on hover.
