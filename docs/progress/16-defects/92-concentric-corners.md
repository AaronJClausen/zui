## 16-defects:92-concentric-corners — Nested corners are concentric, the corner size a target

A part inside a rounded part keeps the same gap to it all the way round
the corner, whatever the corner's size and shape. The corner size is a
target the framework meets for each part from how the parts nest, not a
radius each role takes regardless of what lies inside it, and any
element may still name its own.

**Grounding** (at `d2fb168d`, from the owner's review of the tour's
corners on 2026-12-18; references checked again at `7155f084`).

- A role's radius is a token, the same for every part of the role
  (`Tokens.corner_radii`, read in `Tokens.lookIn`,
  `core/src/design.zig:1197`), so a part knows nothing of the part it
  sits in.
- Three patches each mend one place: a list's items take the list's
  radius less its padding (`16-defects:82-dropdown-item-corners`, the
  skin's `listItem`); containers and popups cap their radius by their
  padding (`16-defects:83-soft-corners-overflow`, `Tokens.look` in
  `core/src/design.zig`); and a focus ring near its container's corner
  was to follow it (`16-defects:90-concentric-focus-rings`). The owner
  found the first wrong at every shape: a pixel close at 45° where a
  floor rounds the item past concentric, a list too square for its items
  at `soft` and `bubble`, and a chamfer's items too close or too far,
  since a chamfer inset by p moves its cut by (2 − √2) p.
- `cornerRadiusClearing` (`core/src/design.zig:81`) already knows how
  far each shape's corner reaches in for a given inset.
- An opt-in inward nesting already exists: `features.nested_corners`,
  `Decoration.nested_corners` (`core/src/style.zig:291`), resolved in
  emission by `keepDrawnCorners` (`core/src/emission.zig:1060`); its
  `continuous` lost one unit of radius per unit of inset.

**Plan.**

- **The corner size is a target.** The innermost parts that take one,
  list items, controls and focus rings, take the target radius, held to
  what their own size allows.
- **Containers enclose.** A rounded part around a rounded child near its
  corner takes the child's radius plus the gap between them, by each
  shape's own rule: the gap itself for `round`, its own factor for
  `continuous`, and for `chamfer` the cut moved by (2 − √2) times the
  gap. Inward, a part whose parent leads takes the parent's radius less
  the gap by the same rule, down to 0 and with no floor. Where a
  container has several children, the one nearest each corner decides
  it; children away from the corner do not.
- **Worked out where the boxes are known,** in layout or emission, for
  elements that ask, such as `corner_radius = .nested`; the stock
  widgets ask, and an element that does not pays nothing.
- **An element may override it:** a radius in units, or a corner size of
  its own, and the framework keeps it and nests around it.
- **What it replaces:** `16-defects:83-soft-corners-overflow`'s cap,
  which this item removes, keeping its sweep as a check; the item rule
  of `16-defects:82-dropdown-item-corners`; and
  `16-defects:90-concentric-focus-rings`, which becomes a case of it.
  `16-defects:91-chamfer-cut-size` stays its own, since it is how deep a
  chamfer cuts, not how parts nest; whichever lands second checks the
  other.
- **SPEC.md §18.7** says the rule, the target and the override, written
  first.

**Done when.**

- [ ] a test finds, for every corner shape and size, spacing and text
  size, each nested pair's gap the same at the corner's 45° point as
  along its sides, within half a pixel, for a list and its items, a
  container and its children, and a focus ring and its container
- [ ] an element's own radius or corner size is kept, and its parent
  nests around it
- [ ] `apps/tour/src/corners_tests.zig`'s sweep finds no child across
  its container's outline, with no cap
- [ ] `counts` within 2% of the parent commit, and `bench-compare` in
  benchmarking mode calls no slowdown for the box tree and warm text; an
  element that does not ask costs nothing
- [ ] the tour's menus, dropdowns, command palette and containers at
  every shape and size, judged by the owner

**Waits for** nothing.

**Spec.** §18.2, §18.5, §18.7.

**Status.** Retired on 2026-12-21 into `11-polish:101-corner-system`, at
the owner's choice: corners are to be one system defined in one place,
with any shape and none at all, and this item's rules were not it. What
it built stays on `main` as the interim until that item replaces it.
`bench-compare` in benchmarking mode against `7155f084` called no
change; the box tree and warm text within 0.3%. Before then: built,
waiting on the counts, the benchmarks and the owner's look. SPEC.md
§18.7 states the rule, the target and the override.
`CornerShape.radiusPerGap` (1, 1 + 2^−¼ and 2 − √2) and
`CornerShape.radiusClearing` are the shared corner maths, in place of
`cornerRadiusClearing`; inward nesting, offset rings and the groove's
thumb use the factor, so `continuous` now loses 1.84 units of radius per
unit of gap, not 1. `NestedCorners.lead = .children` makes a part
enclose: emission (`enclosingCornerRadius`, `leadAt`) gives each corner
the drawn radius of the decorated child laid against the padding there,
looking through undecorated rows, plus the gap, and the part's
`corner_radius` where none leads, held clear of every child; a square
target or child leads nothing. It reads children's radii ahead of
drawing them, so only an element that asks pays, and only in a context
with `features.nested_corners`. `Tokens.look` asks it of every padded
`container` and `popup` in such a context, replacing
`16-defects:83-soft-corners-overflow`'s cap, which is gone; the skin's
list items take their own `control` radius (the item rule of
`16-defects:82-dropdown-item-corners` is gone), and the command
palette's panel asks too. The drawn radii moved into the frame,
`frame.drawnCornerRadius(index)`, which `childAcrossCorner` now reads
instead of passing nested parts over. The tour, the review and the
template turn the feature on. Tested: `core/src/tests/corners.zig` (the
45° gap for each factor, the clearing radius on each curve, enclosing at
each shape, an override kept and nested around, a follower as its
minimum, a held corner and a square one, enclosing through a row and
around an encloser), `core/zui_widgets/overlays_tests.zig` (a menu and
its first item, its focus ring and the menu, and a card and its first
button, the gap at the 45° point within half a unit of the side gap at
every corner size and shape, spacing and text size), and the tour's
corner sweep, with no cap. Left out of the sweep: a square inner corner,
which leads nothing, and a pill's focus ring in `continuous`, which
grows past half its side and is clamped, the full-radius case of
`16-defects:95-full-radius-circles`. Remaining: `counts` and
`bench-compare`, and the owner's look at the tour's menus, dropdowns,
command palette and containers.

Counts against the run's start, 7155f084, with the whole run landed:
within 2% in core and draw, the largest +0.51% (`depth 64`'s declare),
the box tree's declare −0.81% and endFrame +0.46%.
