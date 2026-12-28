## 16-defects:119-table-columns-line-up — A table's columns line up with its header

Every cell of a column starts and ends where its header does, whatever
the cells hold and however narrow the window is.

**Grounding** (found on 2026-12-27 while building
`16-defects:100-last-frame-sizes`).

- In a window 900 wide, one column of the Manifests table is 61 units
  wide in its header and 58 and 64 in rows beneath it.
- The header and each row lay their cells out alone. A column without a
  width of its own grows from `least_width` (`columnSizing`,
  `core/zui_widgets_data/zui_widgets_data.zig`), but a cell is never
  narrower than what it holds, so one long word takes room from the
  other columns of its row and of no other.
- `zui_testing.findMisplacements` compares the parts of one row, not one
  column over several, so no sweep reports it.

**Plan.** Test first: every cell in view against its header, over the
tour's tables at the sweep's windows, text sizes and directions. Then
let a cell narrow to its column and cut its text, or share the column's
width by a track (`ui.shareWidth`), whichever keeps a table of many rows
within its `counts`.

**Done when.**

- [x] the test finds every cell's edges at its header's
- [x] `counts` within 2%

**Waits for** nothing.

**Spec.** §8.1, §19.2.1.

**Status.** Built.

- **What was built.** A table's cells and titles are `.ellipsis` texts,
  whose least width is the ellipsis's, so a long word no longer widens
  its cell. Rows take their padding and gap from the look the header
  takes them from. A number, and a numeric column's title, is aligned to
  the end of what its cut leaves. No column, resized or not, is narrower
  than an ellipsis and the sort arrow (`leastWidthShown`), worked out
  once a table, or a narrower column would still be wider in the row
  that holds them.
- **Why not a track.** `ui.shareWidth` widens only `fit` widths, and
  would let one long word widen its column in every row. With equal
  declared widths the rows agree without sharing anything, and the
  layout is unchanged.
- **What changed to the eye.** A text too long for its column was
  clipped in mid-letter, and now ends in an ellipsis; a title too long
  ran past its column, and now is cut before its arrow.
- **What the tests cover.** `apps/tour/src/table_columns_tests.zig`: the
  Manifests and Vessels tables, the tour's only ones, in windows 1440,
  1100 and 900 wide, at every spacing and text size, text scales 1, 1.5
  and 2, both directions and scales 1, 1.25, 1.5 and 2, and in a
  terminal's cells. `core/zui_widgets_data/tests.zig`: a table with an
  unbroken word of 50 letters, long titles and a column of least width
  8, at five widths, sorted by each column. All failed before the change
  but the terminal's, written after it. Both use
  `zui_testing.frame_queries.cellOffColumn`.
- **What was measured.** No scene of `core/bench/scenes.zig` declares a
  table, so `counts` is unchanged. Under Callgrind, in ReleaseFast, 100
  warm frames of a table of 100,000 rows in 600 by 400 units, none of
  its texts cut, take 9,367,029 instructions, from 9,292,329 (+0.80%).
  In a table where many cells are too long the cuts themselves are new
  work: 11,026,713, from 9,898,913 (+11.4%), for 200 rows in 700 by 400.
- **What remains.** Nothing.
