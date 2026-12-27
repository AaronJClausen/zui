## 11-polish:85-today-marker — Today is marked so it reads as today

The calendar's mark for today looks like a focus ring, and does not say
what it means. Try several marks and choose one.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- Today was the part `calendar_today`, chosen in `calendarDay`
  (`core/zui_widgets_data/zui_widgets_data.zig:1982`) after a selected
  or in-range day, so today inside a range was not marked at all. Its
  mark is now `calendarTodayMark` (`:2029`), on the day's own part.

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
- [x] the owner has chosen the mark

**Waits for** `11-polish:83-date-range-shapes`.

**Spec.** §19.2.1.

**Status.** Done: built, and the mark accepted by the owner in the
review on 2026-12-27, but for its number, which is not always in the
middle down, most of all at larger text:
`16-defects:115-today-number-centering`. On 2026-12-18 the owner chose
`fill_and_ring` as the default look, and the tooltip on by default, as
the most accessible and discoverable. Built:
`CalendarOptions.today_mark` (and `DatePickerOptions.today_mark`), a
`TodayMark`, sets how today's day is marked: `look` is `fill_and_ring`
(the default), `ring` or `fill`, and `tooltip` (on by default) names the
day on hover with `DateNames.today`, "Today" in English. The mark is a
box inset from the day by the border width and a `hair` gap, drawn
inside the day's own part, so it shows over a chosen day and a range's
band. It is one ring: its inset, width and corners come from
`calendar_today` alone, whichever look draws it and wherever it lies, so
it has the same rectangle and the design's `state_outline_width`, as the
rings on chosen days (`11-polish:83-date-range-shapes`), alone, over a
chosen day, inside a range's band and on a range's end. Its color is the
one thing that follows the day: the accent alone, and the day's text
color over a chosen day or a range, where an accent ring would vanish.
The fill is the part `calendar_today_filled` (the secondary container,
its text `on_secondary_container`), so its text contrast is the design's
pairing. Tests (`core/zui_widgets_data/tests.zig`): the defaults, the
tooltip shown by default in the application's word and not once turned
off, the commands of a ring over a chosen day, inside a range and alone,
of a fill with and without a ring, and the ring's rectangle, width and
corners identical in five situations at the thin and thick border widths
and at scales 1 and 1.5. The previews are
`today_{ring,fill,fill_and_ring}` alone, and each over a chosen day,
over a range's band and on a range's end; every one passes the glance
audit in every scheme, density and color adjustment. The month and year
pickers still ring the current month and year with `calendar_today`. The
tooltip is not in the previews, since it shows on hover. SPEC.md's text
on `today_mark` names the defaults. The review's approved snapshots of
`Calendar` change: its default previews now draw today filled and
ringed, and the new previews are added.
