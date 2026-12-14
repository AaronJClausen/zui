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

**Status.** Built, waiting on the owner's review. An element's
background, border, dividers, shadow, gradient, blur, image, custom
content and stream are snapped by `snapElement`: on an axis its sizing
declares `.fixed`, its size is rounded and it is placed by its nearer
inset in its parent's snapped box, the parent's own box found the same
way when it is fixed too; on any other axis its edges are snapped as
before, so neighbours still meet. Equal insets round alike, and a
centred element puts the odd step of an odd leftover after it, so a
20-unit thumb in a 24-unit track at 1.25× sits 2 px from the top and 3
from the bottom: no whole-pixel placement centres 25 px in 30.
`core/src/tests/snapping.zig` places a toggle and a separator (1, 1.5
and 2.25 units thick, either way) at nine offsets across a device pixel
at 1×, 1.25×, 1.5× and 2×; both tests fail at the parent commit. Counts
(Callgrind, per frame) against the parent: the box tree's endFrame
1,268,034 → 1,293,020 (+1.97%); 3000 cells +55%, 1000 cells in nested
overlays +33%, 4000 children of one parent +9.8% and the documents view
+3.0%, since every one of their cells is fixed, and each fixed element
costs about 100 instructions more to snap. Clips and text are still
snapped by their edges.
