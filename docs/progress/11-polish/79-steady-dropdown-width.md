## 11-polish:79-steady-dropdown-width — A dropdown is as wide as its widest option

The closed part of a dropdown changes width with the option shown. It
should be as wide as its widest option, or that option truncated where
the room runs out, so it never moves.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4076`, now `:4081`)
  already gave a `.fit` field a minimum of the widest label, but counted
  one `child_gap` where the field has two (label, spacer, chevron), so
  the widest option's field came out one gap wider than the others; a
  `.fit` field's `max` lost to that minimum, and no label was ever cut.

**Plan.** Measure every label with the field's text style (the
measurement cache makes this cheap after the first frame) and fit the
field to the widest plus its padding and chevron, capped by
`options.width` and the room given, truncating with an ellipsis past it.
`dropdownEnum` and `zui_appearance`'s dropdowns follow.

**Done when.**

- [x] a test finds a dropdown's field the same width for each option
  chosen, and truncated, not wider, in a narrow column
- [x] `counts` within 2% for the scenarios without dropdowns

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Done; the owner accepted the tour's Settings dropdowns on
2026-12-18, steady as their value changes and cut with an ellipsis in a
narrow window. `counts` against `22d54667`: every scenario within 2%,
the most `depth 64, endFrame` at +1.59% and
`4096 boxes, depth 8, endFrame` at +1.52%, after the preferred size was
kept to widths, where the height pass pays nothing for it.

- First slice: the field's minimum counted both gaps, so its width is
  the same for every option (the test fails by 8 units with one gap); a
  `.fit` width was held to its `max`, and a label wider than a `.fixed`
  width or that `max` was cut in the widget. `dropdownEnum` passes
  `width` through; `zui_appearance`'s compact dropdowns are `.grow` and
  wrap their label, so they needed no change. `counts` for core were
  identical (206 lines, no dropdown among them).
- Last slice: the core has a text mode, `TextWrap.ellipsis`, one line as
  wide as its text whose minimum is the ellipsis's; the layout cuts it
  at a character boundary where the room is less, with "…", writing the
  cut after the frame's text (`text.cutWithEllipsis`, a binary search
  over the measurement cache; `appendCutLine` in `layout.zig`, reached
  only by an `.ellipsis` text that does not fit). And `.fit` takes a
  preferred size, `Sizing.fitPreferring(w)` (`amount`, 0 for none), the
  larger of it and the content, which shrinks toward the content's
  minimum when the room runs out, as CSS `flex-basis`. The dropdown's
  `.fit` field prefers its widest label with its padding and chevron,
  its label an `.ellipsis` text unless it wraps, so a `.fit` or `.grow`
  field narrower than its widest label shrinks with the room and cuts
  its label; `labelWithin` is gone. Tests: three for the text mode and
  three for the preferred size in `core/src/tests/golden.zig`, and a
  `.fit` and a `.grow` dropdown in a 150-unit column in
  `core/zui_widgets/inputs_tests.zig`, 150 wide for every option, the
  long label cut.
