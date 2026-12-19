## 16-defects:92-concentric-corners — Nested corners are concentric, the corner size a target

A part inside a rounded part keeps the same gap to it all the way round
the corner, whatever the corner's size and shape. The corner size is a
target the framework meets for each part from how the parts nest, not a
radius each role takes regardless of what lies inside it, and any
element may still name its own.

**Grounding** (at `d2fb168d`, from the owner's review of the tour's
corners on 2026-12-18).

- A role's radius is a token, the same for every part of the role
  (`cornerRadiusOf`, `core/zui_design/zui_design.zig:613`, set at
  `:301`), so a part knows nothing of the part it sits in.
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

**Status.** Not started.
