## 16-defects:85-steady-snapping — Snapping keeps a part's gaps and line widths the same wherever it lands

Snapped to whole device pixels, a part's gaps and thicknesses change
with where it falls on the page: a toggle's thumb sits closer to one
side of its track than the other, and a separator drawn with a border
width above one pixel is thicker in one place than another.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `snap` (`core/src/emission.zig:424`) rounds each edge of a rectangle
  on its own, so a width is `round(x + w) - round(x)` and changes by a
  step with `x`; a child snapped the same way inside it loses or gains a
  step on one side.
- `lineWidthInWholeSteps` (`:442`) rounds a line's width, but the
  rectangle the line is drawn in is snapped by its edges.

**Plan.**

- Snap a box's origin and round its size, rather than both edges, where
  a size is what the eye compares: lines, borders, a thumb, a toggle's
  knob, an icon.
- Snap a child relative to its snapped parent, so the insets on opposite
  sides round alike.
- Measure that the box tree's emission stays within its budget.

**Done when.**

- [ ] a test places a toggle and a separator at fractional offsets
  across a whole step, at 1×, 1.25×, 1.5× and 2×, and finds the thumb's
  gaps equal on both sides and the separator's width the same at each
- [ ] `counts` of the box tree within 2% of the parent commit

**Waits for** nothing.

**Spec.** §13.

**Status.** Done, its cells scenarios over 2%, accepted by the owner on
2026-12-14. An element's background, border, dividers, shadow, gradient,
blur, image, custom content and stream are snapped by `snapElement`: on
an axis its sizing declares `.fixed`, its origin is snapped and its size
rounded, so a line, a thumb or an icon is as wide wherever it lands; a
floating element in a parent fixed on the same axis (a thumb on its
track) sits by its nearer inset in the parent's snapped box, so equal
insets round alike; any other axis keeps its snapped edges.
`core/src/tests/snapping.zig` places a toggle and a separator at nine
offsets across a device pixel at 1×, 1.25×, 1.5× and 2×; both tests fail
at a6db9f25. Counts against a6db9f25: box tree +0.83%, 4000 children
+1.54%, documents view −0.19%, but 3000 cells +6.27% and +6.43%, 1000
cells in nested overlays +2.97%: reading a cell's sizing to tell fixed
from not costs about 17 instructions a cell over a snap of 15 to 20. Two
cheaper ways were measured and dropped: a flag set in layout's `fit`
pass (cells +13.6%), and each element's snapped box kept in layout's
position pass (box tree +9.2%, cells +15%).

**Changes.** A non-floating fixed child of a fixed parent, such as a
checkbox's mark, snaps its origin and keeps its size but is not placed
by its parent's snapped box, so its opposite gaps can still differ by a
step; placing every fixed child so cost the cells scenarios 55%. The
`counts` criterion is met for the box tree, not for the 3000- and
1000-cell scenarios, whose growth the owner accepted.
