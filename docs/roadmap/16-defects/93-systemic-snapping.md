## 16-defects:93-systemic-snapping — One snapping rule, so designed alignment survives to the pixel

Across the tour and the review, parts that are designed centered, equal
or aligned land a device pixel off: a label a pixel to one side, an
inset a pixel larger on one side than the other, a rounding in the wrong
place. Fixed one place at a time, it would take thousands of fixes; the
cause is how and where the frame is rounded, and it is fixed there,
once, for every part.

**Grounding** (at `cbe05168`, from the owner's review on 2026-12-18).

- Layout places every box in fractional units; emission rounds each
  element's rectangle to device pixels afterwards, element by element
  (`snap`, `snapElement` and `snapInFixedParent`,
  `core/src/emission.zig:429`, `:445`, `:466`), so a child is rounded
  without regard to where its parent landed, and two edges designed
  equal round apart.
- `16-defects:85-steady-snapping` mended the fixed axes and a floating
  child in a fixed parent; its **Changes** record what it left: a
  non-floating fixed child is not placed by its parent's snapped box,
  since doing so in emission cost the cell scenarios 55%, and keeping
  each element's snapped box in layout's position pass cost the box tree
  9.2%.
- Text is placed by `zui_glyphs`' layout of runs and the renderer's
  declared `glyph_placement`, apart from the boxes it sits in, and a
  label is centered by its line box, not its ink
  (`11-polish:77-alignment-pass`).

**Plan.**

- **Find where it goes wrong, systemically.** A `zui_testing` sweep over
  the tour's screens and every component's `glance` permutations, at
  scales 1, 1.25, 1.5 and 2: each pair of insets, gaps and centerings
  the styles make equal, compared in device pixels after snapping, and
  each text's ink against the box it is centered in. Its count of
  differences is this item's measure, and its list, by cause, goes in
  this file before anything is changed.
- **One rule, in one place.** Positions are worked out in device pixels
  where the layout places children, from the parent's snapped box: an
  origin rounded once, sizes rounded, and what is left over given to one
  side by one rule, so equal insets round alike; emission then draws
  what layout placed, with no rounding of its own. Text's baseline and
  its centering follow the same rule.
- **Paid for in the layout's pass, not again in emission,** and measured
  against both of `16-defects:85-steady-snapping`'s failed attempts.
- Every renderer and the CPU reference draw the placed boxes unchanged;
  their conformance and the test card's approved images say so.

**Done when.**

- [ ] the sweep finds no difference of a device pixel or more between
  parts designed equal, at every scale listed, over the tour and every
  component's `glance` permutations
- [ ] a part's insets, gaps and centering need no snapping of their own
  in any widget
- [ ] `counts` within 2% of the parent commit, and `bench-compare` in
  benchmarking mode calls no slowdown for the box tree and the cells
- [ ] the test card's scenes are their approved images, or the owner
  approves the new ones
- [ ] the owner's look at the tour finds none left

**Waits for** nothing.

**Spec.** §8, §13.

**Status.** Not started.
