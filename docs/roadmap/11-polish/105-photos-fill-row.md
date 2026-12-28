## 11-polish:105-photos-fill-row — Photos grow to fill their row

The Inspections photos keep one size and leave an empty strip beside
them. They grow to share the row's whole width until there is room for
one more column, and shrink back when there is.

**Where it is wrong.** At the call site; zui has no grid of tiles to put
it in.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- A tile is 128 by 96 (`apps/tour/src/screens/inspections.zig:611`). The
  columns are as many as fit (`:536`), and what is left over is unused.
- The height of a row is the constant `tile_pitch`, on which the grid's
  scrolling, its reveal and its range of visible rows are worked out
  (`:539`).

**Plan.**

- The least width gives the number of columns; the width of a tile is
  then its share of the row, and its height keeps 4:3. The pitch follows
  from it, everywhere it is used.
- Widths are snapped so the columns stay even and the last ends at the
  edge.
- When the number of columns changes, the first photo in view stays in
  view.
- Written as a function of plain numbers apart from the screen, so that
  a grid in `zui_widgets_views` can take it when a second screen or
  sample wants one.

**Done when.**

- [x] over a sweep of widths, the last column ends within a pixel of the
  content's edge, no tile is under the least width, and the columns
  change only where one more fits
- [x] arrow keys, reveal and scrolling are right after a resize
- [ ] the owner's look, resizing the window

**Waits for** `16-defects:106-photo-tile-corners`, which changes the
same tile.

**Spec.** §8.1.

**Status.** Built; the owner's look is left.
`apps/tour/src/tile_grid.zig` (imports only `std`) gives
`columnsOf(room, least_width, gap, scale)`, whose columns are whole
device pixels (start, width, gap and the narrowest and mean width: each
column's share is rounded as a Bresenham step, so widths differ by at
most a pixel and the last ends at the room's edge), and
`gridOf(columns, spec)`, the 4:3 picture on the mean width, the pitch,
the rows, and the first photo a scroll offset shows (`leadAt`) and the
offset that shows it first again (`offsetKeeping`). One column in a room
under the least width is as wide as the room.

`inspections.zig` uses it for the content height, the reveal, the range
of rows and the spacers, and each tile takes its column's width. The
caption is sized (`captionSizeOf`) for the narrowest column's width,
never the other way, so the caption cannot change the columns: it sets
the pitch only. The page keeps the grid it last declared (`shown_grid`);
when the columns or the pitch differ in a frame, it sets the scroll
offset from the photo that led the view, in that same frame, before the
rows are declared, so nothing is corrected late. The arrow keys use the
declared grid's columns.

*Choices.* Only columns are snapped to pixels. Heights and the pitch are
exact: a pitch snapped to whole pixels drifts from the unrounded layout
by up to a pixel a row, which `misplacement_tests` rejected at scales
1.5 and 2, and the layout already rounds each edge. The room is the
pane's width less the gap on both sides and the scroll strip, as before.
The plain-number tests live in `inspections_tests.zig`, through
`parts.tile_grid`: `tests.zig` cannot import `tile_grid.zig` itself,
since a file belongs to one module and `zui_tour` already has it.

*Tested* (`inspections_tests.zig`). Over rooms from 0 to 3000 in quarter
units at scales 1, 1.25, 1.5 and 2: the last column ends at the edge to
a pixel, every start and width is a whole pixel, widths differ by at
most a pixel, none is under the least width where one fits, and the
count rises by one only where one more fits; a narrow room gives one
column no wider than the room; the pitch adds up; and the leading photo
is in view after any change of columns or pitch. On the screen, over ten
window widths, four scales and both directions: the first row's tiles
have the columns' widths, the pitch holds, and the distance from the
last column to the pane's edge is the same to a pixel at every width.
Resizing from 1440 to 1900, 1100, 1700, 900 and 1440 again, at every
scale: in every frame of the resize the photo that led the previous
frame is in view, and Down and Up move by the new columns with the
selected photo inside the pane. Taking out the anchoring fails that
test. The existing Inspections, late-move, misplacement and corner tests
pass.

Remaining: the owner's look, resizing the window.
