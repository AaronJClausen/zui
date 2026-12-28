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

- [ ] the test finds every cell's edges at its header's
- [ ] `counts` within 2%

**Waits for** nothing.

**Spec.** §8.1, §19.2.1.

**Status.** Not started.
