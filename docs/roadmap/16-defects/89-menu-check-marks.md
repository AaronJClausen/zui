## 16-defects:89-menu-check-marks — A checkable menu item shows a check the size of its text

A checkable menu item shows only a small dot when it is checked, and
nothing when it is not: no checkbox, no radio and no check, and the dot
is small beside the item's text.

**Grounding** (at `bab7cc9b`, from the owner's review of
`zui_widgets.previews.Menu`'s `checkable` permutations on 2026-12-18).

- `MenuItemOptions.checked` (`core/zui_widgets/zui_widgets.zig:6113`) is
  a `?bool`; the item draws its leading mark at `:6367`, a dot when it
  is `true` and an empty slot when it is `false`.
- The preview is `Menu`'s `checkable` content (`:8016`, `:8020`).
- A checkbox's own mark is sized from `skin.checkboxSide()` and
  `check_mark_share` (`:1084`, `:1814`).

**Plan.**

- Draw a checked item's mark as a check, sized with the item's text as a
  checkbox's is, in the item's text color; a radio-like dot only where
  the items choose one of many, if the API says so.
- Keep the unchecked slot empty, so the labels stay aligned.

**Done when.**

- [ ] a checked item's mark is a check at least as tall as the text's
  x-height, at every text scale, pinned by a test in
  `core/zui_widgets/overlays_tests.zig`
- [ ] `Menu`'s `checkable` permutations approved by the owner in the
  review

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Not started.
