## 16-defects:10-tall-scroll-content — A scrolling element's content height is not its preferred height

A table of a million rows lays out inside a page as one of a hundred
does.

**Grounding** (at `56ece10`). A scrolling element passes the whole
height of its content up as its preferred size. With a virtual table of
about 800,000 rows or more, the page's f32 sums come out 2 px wrong, and
the sweep at `core/src/sweeps.zig:150` reports
`overflow_while_shrinkable`. Manifests caps its table at
`table_most_height` (`apps/tour/src/screens/manifests.zig:38`, `:826`);
a banner 4 px taller tripped the same check on the old Manifest page at
1440×900 (`11-polish:55-schedule-and-harbour`).

**Plan.** A scrolling axis prefers no more than its parent can give, its
content's extent kept for scrolling only; or sizes are summed in a way
that does not lose whole pixels at this magnitude. Find which first,
with a core test of a scrolling column of 10⁶ rows of 20 units in a
grow-sized page.

**Done when.**

- [x] that test sweeps clean in pixels and cells
- [x] Manifests' `table_most_height` can be removed with the tour's
  tests and cycles passing

**Waits for** nothing.

**Spec.** §9, §17.2.

**Status.** Done. The sizes were summed too coarsely, not preferred
wrongly: a `fit` scroll container prefers its content, as §8.1 says, and
the fix keeps that. A flow that overflows past 2¹⁶ units first holds
each shrinkable child larger than its content box to that box, or to its
minimum, as shrinking would bring it anyway, and sums the flow again
(`holdToContentBox` in `core/src/layout.zig`), so a child as tall as a
million rows leaves none of its rounding in the overflow that shrinking
takes back. `core/src/tests/scrolling.zig` declares a page of a title, a
table of 10⁶ rows of 20 units behind a scrolling body and a footer, at
1440×900 at a scale of 2 and at 640×384 (80×24 cells), scrolled to the
top, the middle and the end; before the fix it broke
`overflow_while_shrinkable`, and now the page, the table and its body
fill the viewport to the unit. With `table_most_height` removed, the
tour's tests (which broke the same invariant at frame 162 without the
fix) and the raylib cycle pass. Counts against `934cba1`: the largest
growth is the depth-64 tree's `endFrame`, +0.65%, the box tree's +0.59%;
every declaration is unchanged. Holding every oversized child in the
distribution loop instead cost the box tree's `endFrame` 3.0%, and
holding on every overflow 3.4%.
