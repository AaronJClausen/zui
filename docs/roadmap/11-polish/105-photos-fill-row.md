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

- [ ] over a sweep of widths, the last column ends within a pixel of the
  content's edge, no tile is under the least width, and the columns
  change only where one more fits
- [ ] arrow keys, reveal and scrolling are right after a resize
- [ ] the owner's look, resizing the window

**Waits for** `16-defects:106-photo-tile-corners`, which changes the
same tile.

**Spec.** §8.1.

**Status.** Not started.
