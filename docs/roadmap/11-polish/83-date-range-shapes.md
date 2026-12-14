## 11-polish:83-date-range-shapes — A chosen range of dates is one seamless shape

The calendar's range has ends whose corners look right, but they meet
the days between them with gaps and a hard change of color. The range
should read as one shape: its ends blending into the days between in
color and outline, with no gap at any setting.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `calendar` (`core/zui_widgets_data/zui_widgets_data.zig:1508`) draws
  each day as its own square box, `calendar_day_selected` for an end and
  `calendar_day_in_range` for a day between (`:1651`), each
  `calendarDaySide()` wide (`core/zui_widgets/zui_widgets.zig:1442`).
- Neither part's border follows the app's border width.

**Plan.**

- **One band a row.** The days between are drawn as one band behind each
  row's days, not a box a day, from the start's center to the end's or
  the row's edge.
- **Ends that join.** Each end's shape joins the band seamlessly, by
  shape and by a blend of its color into the band's, at every corner
  shape and size.
- **Across rows,** the band fades out at the row's edge and in at the
  next row's start, so the two read as one range without a hard stop;
  try opacity, shape and border treatments in the review.
- **Try a shorter band,** less tall than a day is wide, and a few
  borders, in the review; the owner chooses.
- **Borders** of the ends and the band take the app's border width.

**Done when.**

- [ ] a test finds no gap between a range's band and its ends, or
  between the band's pieces in a row, at every corner shape and size,
  border width, spacing, text size and direction
- [ ] a range across two and three rows draws one band a row
- [ ] the owner has chosen the band's height, its fade and its borders

**Waits for** `16-defects:85-steady-snapping`.

**Spec.** §19.2.1.

**Status.** Not started.
