## 16-defects:85-steady-snapping — Snapping keeps a part's gaps and line widths the same wherever it lands

Snapped to whole device pixels, a part's gaps and thicknesses change
with where it falls on the page: a toggle's thumb sits closer to one
side of its track than the other, and a separator drawn with a border
width above one pixel is thicker in one place than another.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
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

**Status.** Not started.
