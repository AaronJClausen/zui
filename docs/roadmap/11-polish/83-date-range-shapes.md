## 11-polish:83-date-range-shapes — A chosen range of dates is one seamless shape

The calendar's range has ends whose corners look right, but they meet
the days between them with gaps and a hard change of color. The range
should read as one shape: its ends blending into the days between in
color and outline, with no gap at any setting.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `calendar` (`core/zui_widgets_data/zui_widgets_data.zig:1519`) draws
  each day as its own square box, `calendar_day_selected` for an end and
  `calendar_day_in_range` for a day between (`calendarDay`, `:1858`),
  each `calendarDaySide()` wide
  (`core/zui_widgets/zui_widgets.zig:1726`).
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

**Status.** In progress. On 2026-12-18 the owner chose the defaults in
the review: a shorter band, a pixel or two taller than the
`range_shorter_band` preview's 0.75 of a day (about 0.8); `fade` across
rows, but a shorter fade, reaching transparent sooner; `blend_ends` off;
`bordered` off. The rings drawn on a chosen day and on today follow the
application's border width; today's ring is
`11-polish:85-today-marker`'s. From the jump row's review the same day:
hovering a day inside the range shows the same hover shape as any other
day, and dims the end of the range that a click there would move. Next:
those defaults, the shorter fade and the hover, and the owner's look at
them. Built so far: Each week's part of a range is one band
(`rangeBand`), a floating layer behind the row's days whose pieces sit
side by side in its flow, so their edges are the same numbers and snap
alike: from the start's center or the row's edge to the end's center or
the row's edge, the ends drawn over it. `CalendarOptions.range_band`, a
`RangeBand`, holds the treatments: `height` (a share of a day's, 1 by
default), `across_rows` (`fade` by default, `square`, `round`),
`blend_ends` (on by default: the end's color shades into the band's
under the end) and `bordered` (off by default). A fade or a blend is a
gradient where the context draws one, else four steps. The band's part,
`calendar_day_in_range`, now declares an `outline` outline, so a
bordered band and its ends are outlined at `state_outline_width`, the
design's border width. The review shows the calendar's previews `range`,
`range_shorter_band`, `range_square_across_rows`,
`range_round_across_rows`, `range_unblended_ends`, `range_bordered` and
`range_shorter_bordered`, each a range across three rows. Tests in
`core/zui_widgets_data/tests.zig` find no gap between the band's pieces
or between the band and its ends, and one band a row across one, two and
three rows, at every corner shape and size of the ends, border width,
density, text scale and direction (810 combinations), and every
treatment in steps and as a gradient at scales 1, 1.25 and 1.5; another
pins the borders' widths at each border width.
