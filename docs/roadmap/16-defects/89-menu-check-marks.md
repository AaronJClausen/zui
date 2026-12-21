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

**Status.** Built. A checked item's mark (the design's `check` icon, or
the `•` glyph when the design has no icon font) is drawn at the item's
text size, and the leading column is at least that wide, so the mark is
never smaller than the label's text at any text scale; an unchecked item
keeps the empty slot, so labels stay aligned. Pinned by the test "a
checked menu item draws its check at least as tall as its text's
x-height at every text scale" in `core/zui_widgets/overlays_tests.zig`
(text scales 0.75 to 2), which passes, with `zig build check` in
`core/`. The checkbox's own mark is a filled rounded square, not a check
glyph, so it was not reused. The fallback is still a dot, only as large
as the text. Remains: the owner's look at `Menu`'s `checkable`
permutations; counts and benchmarks are the orchestrator's.

Counts against the run's start, 7155f084, with the whole run landed:
within 2% in core and draw, the largest +0.51% (`depth 64`'s declare),
the box tree's declare −0.81% and endFrame +0.46%.

The owner's look waits on `11-polish:96-icon-font-everywhere`
(2026-12-21): no app loads the icon font yet, so only the `•` fallback
can be seen.
