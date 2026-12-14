## 16-defects:81-stepper-glyph-centering — A number stepper's − and + sit in the middle of their buttons

The − and + of the number stepper are drawn well right of their button's
center, and a little low.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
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

**Status.** Not started.
