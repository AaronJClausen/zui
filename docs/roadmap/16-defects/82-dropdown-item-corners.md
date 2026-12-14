## 16-defects:82-dropdown-item-corners — A dropdown's hovered item takes the corners of its open list

A hovered or selected item in an open dropdown has a corner radius that
does not match the list around it: too round, too square, or not
concentric with the list's corners.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig`, `declarePopup`) draws
  its items with the `dropdown_option` parts, styled in `zuiStyle`,
  whose radius was its own shape role's (`control`), not the list's
  radius less the list's padding. A menu's items (`menuItem`) already
  took the popup radius less `xs`, with no floor.
- The core has nested corners for a child inset in its parent
  (`Decoration.nested_corners`), but the widgets' contexts do not enable
  the feature, so the skin computes the radius.

**Plan.** Give a list's items the nested radius of the list they are in,
the outer radius less the inset, held at no less than the design's
smallest, so the first and last item fit its corners and every item
matches; the same for menus, which share the part.

**Done when.**

- [ ] a test finds each highlighted item's radius equal to the open
  list's less its padding, for every corner size and corner shape
- [ ] the review shows the open dropdown and a menu at every corner size
  with no mismatch the owner points out

**Waits for** nothing.

**Spec.** §18.7, §19.2.

**Status.** The skin's `listItem` gives the items of a menu, a dropdown
and the command palette the radius of their list less its padding, held
at no less than the design's smallest corner radius, and the list's
corner shape.
`a list's highlighted items take the list's corners less its padding at every corner size and shape`
(`core/zui_widgets/overlays_tests.zig`) pins it for every corner size
and shape, in every state. `zig build check` in `core/` passes. The
review of the open dropdown and a menu at every corner size by the owner
remains.
