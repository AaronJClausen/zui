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
- `cornerRadiusClearing` (`core/src/design.zig:81`) already gives the
  chamfer its own share of the inset it keeps clear of a child.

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

**Status.** Not started.
