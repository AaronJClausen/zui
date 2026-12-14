## 16-defects:82-dropdown-item-corners — A dropdown's hovered item takes the corners of its open list

A hovered or selected item in an open dropdown has a corner radius that
does not match the list around it: too round, too square, or not
concentric with the list's corners.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4058`) draws its items
  as `menu_item` (`:399`, styled at `:1240`), whose radius is its own
  shape role's, not the list's radius less the list's padding.
- The core already has nested corners for a child inset in its parent
  (`11-polish`'s design system); this part does not use them.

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

**Status.** Not started.
