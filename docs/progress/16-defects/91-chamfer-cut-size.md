## 16-defects:91-chamfer-cut-size — A chamfered corner cuts in proportion, so small parts keep their sides

With the corner shape set to chamfer, small parts turn into diamonds: at
the default corner size, or one step under it, a control's cut corners
meet across its short side and leave no straight edge.

**Grounding** (at `418daeea`, from the owner's look at the tour on
2026-12-18).

- `zui_design.resolve` gives every shape role one radius by its corner
  size and the spacing (`cornerRadiusOf`,
  `core/zui_design/zui_design.zig:613`, set at `:301`), and the corner
  shape the user chose (`:302`), the same radius whatever the shape.
- A chamfer cuts at 45° from the points a round corner's curve would
  start at (`draw/src/reference.zig:780`), so it takes the whole radius
  along each side: a corner of radius r removes r²/2, where a round one
  removes about 0.21 r² and a continuous one less. On a part whose
  radius nears half its height, as `indicator`s, chips and small
  controls do, the cuts meet and the part is a diamond or a hexagon.
- `CornerShape.radiusClearing` (`core/src/style.zig`, which replaced
  `design.zig`'s `cornerRadiusClearing` in 16-defects:92) already gives
  the chamfer its own share of the inset it keeps clear of a child.

**Plan.**

- Resolve a chamfer's cut from the radius by a rule of its own, so a cut
  corner reads as the same size of corner as a round one of that radius
  (equal area would make the cut's leg about 0.65 r), and hold the cut
  to a share of the part's shorter side, so a straight edge always
  remains, `bubble` included. The share and the rule are judged in the
  review.
- Keep it in `zui_design`'s resolve and the corner math the renderers
  share, so every renderer, the CPU reference and the clearing of
  children agree.

**Done when.**

- [ ] a test of the resolved tokens finds every role's chamfer, at every
  corner size and spacing, leaving a straight edge on the shortest part
  of that role
- [ ] the tour, chamfered at each corner size, judged by the owner, and
  the review's permutations under `corners=chamfer` approved
- [ ] the round and continuous shapes' radii unchanged

**Waits for** nothing.

**Spec.** §18.2, §18.7.

**Status.** Retired on 2026-12-21 into `11-polish:101-corner-system`, at
the owner's choice: corners are to be one system defined in one place,
with any shape and none at all, and this item's rules were not it. What
it built stays on `main` as the interim until that item replaces it.
Before then: built; the owner's look remained. A chamfer's cut is the
round radius times `zui_design.chamfer_cut_per_radius`, √(2 − π/2) ≈
0.655, the cut that takes away the same area as a round corner, in
`zui_design.cornerRadiusIn`, which `resolve` writes to
`Tokens.corner_radii` (`bubble` stays a pill). On a part still drawn
`chamfer`, `CornerShape.radiusIn` (`core/src/style.zig`) holds each cut
to `chamfer_cut_share_of_shorter_side`, a third of the shorter side, so
a third of every side stays straight; emission fits every part's corners
by it (drawing, nesting, enclosing, rings and
`frame.drawnCornerRadius`). A third rather than a quarter keeps the
renderer conformance suite's pixel checks of a 64-unit chamfer at radius
24 true. SPEC.md §18.7 states both. Tested: every role's chamfer at
every corner size and spacing on every shorter side from 1 to 128 is
round or leaves a third straight; round and continuous radii are the
size table's and the chamfer's cut has the round corner's area; emission
holds a small chamfer and leaves round corners clamped only; 92's
concentric sweep and the enclosing tests pass; `draw`'s `test-exactness`
passes with the test card's images unchanged. Remains: the owner's look
at the tour chamfered at each corner size and the review under
`corners=chamfer`, both the share and the rule; counts and benchmarks.
`themes/src/design_checks.zig` now compares a theme's radii with
`cornerRadiusIn(language.factors.corner_shape, …)`, and the chamfered
themes' (`angular`, `nerdy`) token hashes are recorded again.

Counts against the run's start, 7155f084, with the whole run landed:
within 2% in core and draw, the largest +0.51% (`depth 64`'s declare),
the box tree's declare −0.81% and endFrame +0.46%.
