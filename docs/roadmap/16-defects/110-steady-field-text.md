## 16-defects:110-steady-field-text — A field's text holds still as the caret moves

Moving the caret through a text field shifts the letters. The text is
drawn once and the caret over it.

**Where it is wrong.** At the source, `editableLine` in `zui_widgets`,
which text and search fields share.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The field lays out the text before the caret, the caret, and the text
  after it in a row (`core/zui_widgets/zui_widgets.zig:4224`). The caret
  is 2 units wide (`:1846`), so each letter it passes moves by 2. The
  gap stays in a field that has text and no focus.
- A click is measured against the text without the gap (`:4129`), so to
  the right of the caret it is 2 units off.
- Kerning has no part in it today, since the pen adds advances
  (`text/glyphs/src/layout.zig:90`), but a split text would break kerned
  pairs once `12-font-system:04-shaping` has them.

**Plan.**

- Draw the value as one text while nothing is composed, with the caret
  floating over it, keeping its id for the text-input session and its
  width reserved at the end of the line.
- Put the caret's place and the position under the pointer behind two
  functions, which `12-font-system:03-runs-and-atlas` later answers from
  the shaped run.

**Done when.**

- [x] a test moves the caret through a value at scales 1, 1.25 and 2 and
  finds every glyph in one place, focused and not
- [x] a click lands on the boundary nearest it, on both sides of the
  caret
- [x] a composed text is still drawn at the caret
- [ ] the owner types in the tour's fields

**Waits for** nothing.

**Spec.** §7.4, §19.2.

**Status.** Built; the owner's look in the tour's fields remains.

- **What a field draws.** `editableLine` puts the value in one element,
  `id.child("line")`, inside the scrolled one: one text, or one set of
  mask runs, with the caret's width kept free at its right. The caret
  keeps its id and floats over the line at `z = 0`, which stays inside
  the field's clip and sorts nothing. It is declared in focused frames
  alone; an unfocused field with text no longer declares one.
- **One place for the caret.** `caretOffset` answers where a caret
  stands and `boundaryAt` which boundary a click is nearest, each from a
  value, a mask and a style. A click is measured from the line's own
  rectangle of the last frame, so the scroll offset and the direction
  need no arithmetic. The scroll into view works in whole device steps;
  at 1.25 the caret at the end was otherwise cut by up to a pixel.
- **While a text is composed** the caret takes its place in the row, as
  before.
- **Right to left** the line lies at the right edge and scrolls from it,
  as before, but the caret is now placed from the line's left, because
  the pen lays glyphs from left to right in either direction. Mirrored,
  as the row had it, it would stand between other letters than those it
  edits. Text shaped right to left is answered by the run
  (`12-font-system:03-runs-and-atlas`).
- **In a terminal** a caret of 2 units rounds to no cell at the
  terminal's own scale, so none is drawn there, before this item or
  after it: only the hidden cursor is placed. From a zoom of 2 it fills
  a cell, and is then drawn beneath the letter, which it would blank.
- **Tests,** at scales 1, 1.25, 1.5 and 2 and in both directions, with
  larger text where widths matter: every glyph in one place before,
  during and after focus, masked and not; clicks on both sides of the
  caret; a composed text at the caret; a long value scrolled to its
  caret at both ends; masks in several runs; and the caret among cells.
- **Measured:** nothing; no speedup is claimed.
