## 11-polish:79-steady-dropdown-width — A dropdown is as wide as its widest option

The closed part of a dropdown changes width with the option shown. It
should be as wide as its widest option, or that option truncated where
the room runs out, so it never moves.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4058`) sizes its field
  by the label shown; `labels` (all of them) are at hand.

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

**Status.** Not started.
