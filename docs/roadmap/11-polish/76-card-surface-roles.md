## 11-polish:76-card-surface-roles — The test card shows the surface kinds' roles

The test card's swatches show every color role, so a renderer that draws
one wrong is seen; the two roles the surface kinds added are left out of
them until the card's approved images are drawn again.

**Grounding** (at `2d50c76`, with `11-polish:72-surface-kinds`).

- **The swatches are a list that leaves two roles out.**
  `declareSwatches` (`apps/test_card/src/card.zig:371`) draws
  `roles_on_the_card` (`:542`): every `zui.design.ColorRole` but
  `surface_chrome` and `surface_alternate`, built at comptime by leaving
  them out, so the card draws as its snapshots and approved images were
  made.
- **Both have swatch codes,** `sfc` and `sfa` (`swatchCode`, `:552`),
  which the test of a label for every role checks
  (`apps/test_card/src/tests.zig:263`).
- **The snapshots and images** are `apps/test_card/snapshots/`, written
  by `zig build approve` in `apps/test_card/` and, the CPU reference's
  images, in `draw/`, which `draw/src/approved_images_tests.zig` checks.

**Plan.**

- **Draw every role.** `declareSwatches` draws every `ColorRole` again,
  and `roles_on_the_card` goes. With 38 roles the last row of swatches
  holds five, and the greys after it move.
- **Regenerate the snapshots and images:** `zig build approve` in
  `apps/test_card/` and in `draw/`, for every scene, each one's change
  only in the swatches' last row.
- **The owner approves the images** before the item is done.

**Done when.**

- [ ] the card shows a swatch of every `ColorRole`, `surface_chrome` and
  `surface_alternate` among them
- [ ] `apps/test_card/snapshots/` regenerated, every scene differing
  from the last approved only in its swatches' last row, and the owner
  has approved the images
- [ ] `zig build test` in `apps/test_card/` and
  `zig build test-exactness` in `draw/` pass, and every renderer's and
  host's check that compares the card passes on its images

**Waits for** `11-polish:72-surface-kinds` and
`17-draw:18-path-builder-speed`, whose work in `draw/` the regenerated
images would otherwise collide with.

**Spec.** §18.1, §20.1.

**Status.** Not started.
