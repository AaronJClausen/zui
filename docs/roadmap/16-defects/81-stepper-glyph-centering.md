## 16-defects:81-stepper-glyph-centering — A number stepper's − and + sit in the middle of their buttons

The − and + of the number stepper are drawn well right of their button's
center, and a little low.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `stepperButton` (`core/zui_widgets/zui_widgets.zig:5207`) centers a
  single line of `look.glyph` in a square button with
  `.child_alignment = .center`, so the offset comes from the glyph's
  line box, not its ink: its advance, side bearings and the line's
  ascent and descent, or the text style's padding.

**Plan.** Find which measure puts the glyph off center: the line box of
the face's text, the glyph's advance against its ink, or padding the
part's style carries. Center a lone symbol by its ink, or draw the two
signs as icons from `zui_icons`, whichever every other single-symbol
button (close, chevrons, the calendar's arrows) also needs; check those
while here.

**Done when.**

- [ ] a test of the commands finds each sign's ink centered in its
  button within half a device pixel, at every text size and spacing, in
  both directions
- [ ] the other single-symbol buttons of `zui_widgets` and
  `zui_widgets_data` are checked the same way, and fixed or listed in
  `11-polish:77-alignment-pass`

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Done in code, waiting on the owner's review. The signs were
the ASCII `-` and `+` as text, centered by the line box the text system
reports (an advance and a line height; the text contract has no ink or
baseline), so no widget or core test can place them by ink.
`zui.design.Icon` gained `plus` and `minus`, `zui_icons.tabler` maps
them to its `plus` and `minus`, and `stepperButton` draws its sign
through `Widgets.icon`, as the close and chevron buttons do; a skin
without an icon font still draws the text glyph. The test "a number
stepper's signs are icons centered in their buttons at every spacing,
text scale and direction" (`core/zui_widgets/control_heights_tests.zig`)
checks the icon commands' centers against their buttons within half a
unit at five spacings, four text scales and both directions, on the fake
text's metrics. Ink-level centering on the real face is checked by eye
in the review, not by core tests. The other single-symbol buttons of
`zui_widgets` (search clear, chip, dialog and banner close, disclosure,
dropdown and tree chevrons, menu check) already draw through
`Widgets.icon`. The calendar's previous and next buttons in
`zui_widgets_data` still draw the text glyphs `<` and `>`; they are
listed in `11-polish:77-alignment-pass`. SPEC.md's `Icon` list (§19.2)
needs `plus` and `minus`.
