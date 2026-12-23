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

- [ ] a test moves the caret through a value at scales 1, 1.25 and 2 and
  finds every glyph in one place, focused and not
- [ ] a click lands on the boundary nearest it, on both sides of the
  caret
- [ ] a composed text is still drawn at the caret
- [ ] the owner types in the tour's fields

**Waits for** nothing.

**Spec.** §7.4, §19.2.

**Status.** Not started.
