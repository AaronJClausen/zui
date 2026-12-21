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

**Status.** Retired on 2026-12-19 into
`16-defects:92-concentric-corners`, at the owner's choice: a list's
items take their own `control` radius and the list encloses them, so
this item's rule is gone, and the owner's look at the open dropdown and
a menu at every corner size is 92's. Before then: the skin's `listItem`
gave the items of a menu, a dropdown and the command palette the radius
of their list less its padding, held at no less than the design's
smallest corner radius, and the list's corner shape.
`a list's highlighted items take the list's corners less its padding at every corner size and shape`
(`core/zui_widgets/overlays_tests.zig`) pins it for every corner size
and shape, in every state. `zig build check` in `core/` passes.

Flagged by the owner on 2026-12-18, in the tour's account menu and
Settings' dropdowns at every corner shape and size:

- **Round,** `square`, `sharp` and `smooth`: the item's corner comes
  within about a pixel of the list's at the 45° point. Likely the floor
  at the design's smallest radius, which makes the item rounder than the
  list's radius less its padding; concentric round corners keep the
  padding all the way round only at exactly that radius, down to 0.
- **Round,** `soft` and `bubble`: the items' corners look wrong against
  the list's. Here the item's radius should lead: the list grows
  rounder, to the item's radius plus its padding, rather than the item
  shrinking to the list's less it.
- **Continuous,** `soft` and `bubble`: the same pixel-close corner as
  round's small sizes; a continuous curve inset by the padding is not
  the same curve at the radius less the padding, so it needs its own
  rule, as `cornerRadiusClearing` has one for each shape.
- **Chamfer,** every size: small items run too close to the list's edge
  without a cut of their own, large ones too far from it. A chamfer's
  cut inset by p moves its leg by (2 − √2) p, not p, which is the same
  fault seen plainly, along with the floor at small sizes.

The owner chose on 2026-12-18 to mend this by one rule for every nested
corner, `16-defects:92-concentric-corners`, which this item now waits
on; when it lands, the owner's look at the open dropdown and a menu at
every corner size again closes this item.
`16-defects:91-chamfer-cut-size` changes the chamfer's cut, and
whichever lands second checks the other.

On 2026-12-21 `16-defects:92-concentric-corners` was itself retired into
`11-polish:101-corner-system`.
