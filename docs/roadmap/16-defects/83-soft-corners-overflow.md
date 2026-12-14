## 16-defects:83-soft-corners-overflow — Large corners leave a container's children inside it

With the corner size `soft`, some containers get a radius so large that
their children are drawn across the rounded edge, outside the border.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- `cornerRadiusOf` (`core/zui_design/zui_design.zig:554`) gives `soft`
  16 units at every spacing, whatever the size of the part or its
  padding; `bubble` is `bubble_radius` (`:497`), clamped by the shape.
- A container's padding is the spacing's, so at `compact` a 16-unit
  corner is wider than the inset that keeps a child clear of it.

**Plan.**

- **Cap the radius** a container takes by what its padding and size can
  hold, so no corner reaches into the content box: a rule in
  `zui_design.resolve` for the shape roles of containers, or in emission
  where the box's size is known.
- **Pad where the corner needs it.** Where a design keeps a large
  radius, the container's padding grows by what the corner's curve takes
  at its inset, on the sides with corners, so the children sit at the
  same visual distance from the edge.
- Decide which of the two each shape role takes, and say it in SPEC.md
  §18.7.

**Done when.**

- [ ] no child's rectangle crosses its container's rounded outline at
  any corner size, corner shape, spacing and text size, checked over the
  tour's screens by a `zui_testing` sweep
- [ ] the review shows `soft` and `bubble` containers the owner accepts

**Waits for** nothing.

**Spec.** §18.5, §18.7.

**Status.** Not started.
