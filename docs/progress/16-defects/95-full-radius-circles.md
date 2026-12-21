## 16-defects:95-full-radius-circles — A fully round part is a circle in every corner shape

In a design whose corners are `continuous`, as the default's are, a part
whose radius reaches half its shorter side is a squircle: the slider's
and scrollbar's thumbs, round icon buttons, avatars, swatches, a
slider's ticks and the other `indicator` parts. People expect a circle,
or a capsule, there; a continuous corner smooths a corner, and a part
round all the way has none left to smooth.

**Grounding** (at `2479b43d`, open decision 4, made by the owner on
2026-12-18).

- `zui_design.resolve` gives each shape role the factor's corner shape
  (`core/zui_design/zui_design.zig:302`), and `bubble` the radius
  `bubble_radius` (`:556`), clamped by the shape to half the shorter
  side, which a `continuous` corner draws as a squircle.
- `16-defects:44-square-radio-buttons` made the radio's ring and dot
  circles alone (`docs/progress/16-defects/44-square-radio-buttons.md`).

**Plan.**

- One rule where the corner is drawn: a corner whose radius, clamped, is
  half the part's shorter side is drawn `round` whatever the shape
  asked, so a square part is a circle and a long one a capsule; the
  radio's own exception goes.
- In the core's emission and the corner mathematics the renderers and
  the CPU reference share, so every renderer agrees, and
  `16-defects:92-concentric-corners` nests around it.
- SPEC.md §18.7 says it.
- The review's permutations of every part it changes are judged again.

**Done when.**

- [ ] a test finds every `indicator` part and every `bubble` part drawn
  `round` in a `continuous` and a `chamfer` design, and a part short of
  half its side keeps its shape
- [ ] the test card's scenes are their approved images, or the owner
  approves the new ones
- [ ] `counts` within 2% of the parent commit
- [ ] the owner's look at the changed permutations

**Waits for** nothing.

**Spec.** §18.2, §18.7.

**Status.** Retired on 2026-12-21 into `11-polish:101-corner-system`, at
the owner's choice: corners are to be one system defined in one place,
with any shape and none at all, and this item's rules were not it. What
it built stays on `main` as the interim until that item replaces it. The
owner approved the test card's six images on 2026-12-19, which stay its
reference. Before then: built; the owner's look and `counts` remained.
One rule, `CornerShape.drawnAt(radius, bounds)` in `core/src/style.zig`:
a part whose every corner that is not square reaches half its shorter
side is drawn `round`, otherwise its own shape. Emission applies it in
`cornersIn`, and the scene builder in `draw/` in `cornerShape`, so every
renderer agrees; a circle in a shape the renderer lacks is no longer
reported lowered. `radioCircle`'s own exception is gone. It decides
before nesting: a ring follows the shape its element is drawn in, so a
pill's focus ring is round and grows by 1 per unit, not 1.84, and is no
longer clamped; a ring around a part that is not full keeps its shape
even where it is clamped, which drawing it round would bring onto the
part at 45°. A part enclosing a round child, or nested in a round
parent, takes the radius that keeps the gap at 45° across the two
shapes, `CornerShape.radiusAround` and `radiusWithin` (the same as
`radiusPerGap` when the shapes agree); SPEC.md §18.7 says both. The
concentric sweep in `core/zui_widgets/overlays_tests.zig` now checks the
ring at every corner size, against the shapes each part is drawn in,
with no skip. Tested by "every indicator and bubble part is drawn round
…" (`core/zui_widgets/tests.zig`: 10 or more full parts in a
`continuous` and a `chamfer` design, fill and ring, and a button keeping
its shape) and three tests in `core/src/tests/corners.zig`; the
slider-tick and radio tests now expect the design's shape in the style
and `round` in the commands. The test card's scrollbar thumb, slider
track and thumb are now round: its reference images and text snapshots
of all six scenes are approved again, in a commit of their own, for the
owner to approve. A `continuous` border's inner edge, which `draw/`
still shrinks by one unit per unit of width, does not reach full-radius
parts, which are drawn `round` now. The review's permutations of the
indicator and bubble parts are the owner's to judge.

Counts against the run's start, 7155f084, with the whole run landed:
within 2% in core and draw, the largest +0.51% (`depth 64`'s declare),
the box tree's declare −0.81% and endFrame +0.46%.
