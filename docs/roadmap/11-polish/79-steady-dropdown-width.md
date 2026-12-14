## 11-polish:79-steady-dropdown-width — A dropdown is as wide as its widest option

The closed part of a dropdown changes width with the option shown. It
should be as wide as its widest option, or that option truncated where
the room runs out, so it never moves.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4076`) already gave a
  `.fit` field a minimum of the widest label, but counted one
  `child_gap` where the field has two (label, spacer, chevron), so the
  widest option's field came out one gap wider than the others; a `.fit`
  field's `max` lost to that minimum, and no label was ever cut.

**Plan.** Measure every label with the field's text style (the
measurement cache makes this cheap after the first frame) and fit the
field to the widest plus its padding and chevron, capped by
`options.width` and the room given, truncating with an ellipsis past it.
`dropdownEnum` and `zui_appearance`'s dropdowns follow.

**Done when.**

- [ ] a test finds a dropdown's field the same width for each option
  chosen, and truncated, not wider, in a narrow column
- [ ] `counts` within 2% for the scenarios without dropdowns

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Built, waiting on the owner's review of the tour. The
field's minimum now counts both gaps, so the width is the same for every
option (the test fails by 8 units with one gap); a `.fit` width is held
to its `max`; and a label wider than a `.fixed` width, or than that
`max`, is cut at a character boundary with an ellipsis (a binary search
over the measurement cache, in a 256-byte stack buffer; the semantics
value keeps the whole label). `dropdownEnum` passes `width` through and
`zui_appearance` needed no change: its compact dropdowns are `.grow` and
wrap their label. `counts` for core are identical before and after (206
lines, no dropdown among them).

Limit: a default `.fit` field in a column narrower than its widest label
still overflows, and a `.grow` one overflows unless it wraps, because a
layout minimum cannot be lower than the label's own width; the cut
applies where the width is known, `.fixed` or `.fitBetween(0, max)`.
Shrinking a `.fit` field with the room needs the core's text to have a
mode whose minimum width is not its full width.
