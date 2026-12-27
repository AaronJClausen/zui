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

- [x] a test finds no gap between a range's band and its ends, or
  between the band's pieces in a row, at every corner shape and size,
  border width, spacing, text size and direction
- [x] a range across two and three rows draws one band a row
- [x] the owner has chosen the band's height, its fade and its borders

**Waits for** `16-defects:85-steady-snapping`.

**Spec.** §19.2.1.

**Status.** Done: built, and the defaults, the shorter fade and the
hover accepted by the owner in the review on 2026-12-27. On 2026-12-18
the owner chose the defaults in the review, and from the jump row's
review the same day asked that a day hovered inside the range show any
day's hover and dim the end a click there would move; on 2026-12-21 the
owner settled that a click between a range's ends moves the nearer end,
the end when both are as near, and a click elsewhere starts a new range
as before. Built: `RangeBand`'s defaults are the owner's, `height` 0.8,
`across_rows` `short_fade`, `blend_ends` off and `bordered` off.
`short_fade`, a new treatment beside `fade`, `square` and `round`, goes
clear over the inner half of the edge day's outer half and leaves its
outer quarter empty. A day hovered or pressed inside the range takes
`calendar_day`'s hover, its fill, corners and corner shape, over the
band, keeping the range's text color; while one is hovered, the end a
click would move is drawn half way from its fill to the band's. Each
week's part of a range is one band (`rangeBand`), a floating layer
behind the row's days whose pieces sit side by side in its flow, so
their edges are the same numbers and snap alike, the ends drawn over it.
A fade or a blend is a gradient where the context draws one, else four
steps. The band's part, `calendar_day_in_range`, declares an `outline`
outline, so a bordered band and its ends are outlined at
`state_outline_width`, the design's border width, as today's ring over a
chosen day is. The review shows the calendar's previews `range` (the
defaults), `range_full_height_band`, `range_long_fade_across_rows`,
`range_square_across_rows`, `range_round_across_rows`,
`range_blended_ends`, `range_bordered` and `range_full_height_bordered`,
each a range across three rows; no preview shows the hover, since a
preview cannot pin a pointer. Tests in `core/zui_widgets_data/tests.zig`
find no gap between the band's pieces or between the band and its ends,
and one band a row across one, two and three rows, at every corner shape
and size of the ends, border width, density, text scale and direction
(810 combinations), and every treatment in steps and as a gradient at
scales 1, 1.25 and 1.5; others pin the defaults, the short fade's stops
and where it stops in both directions, the borders' widths and today's
ring's at each border width, the hover's shape against a plain day's,
the end it dims and the end a click moves, near the start, near the end
and halfway, in both directions.
