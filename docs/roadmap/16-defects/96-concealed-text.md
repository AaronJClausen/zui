## 16-defects:96-concealed-text — A concealed field does not show what is typed

A password or a pin field draws the characters typed into it in clear.
The spec says a concealed field's text is not shown; only the input
method is told.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`)).

- `TextHints.concealed` is "what is typed is not shown, learned or
  offered back: implied by password and pin" (SPEC.md:1359), and a
  semantic `concealed` is "a text field whose text is not shown, as a
  password's" (SPEC.md:3049).
- `textField` passes `purpose` to the input session
  (`core/zui_widgets/zui_widgets.zig:3984`, `:4174`) and draws `before`,
  the composition and the rest in `text_style` (`:4134`); nothing in
  `zui_widgets` reads `concealed`.

**Plan.**

- A concealed field draws one mask glyph for each grapheme of its text
  and of a composition, so the caret, the selection and a hit move by
  the masked run while editing works on the real text; the glyph is the
  design's (`•` by default) and an option of the field.
- Copying out of a concealed field is refused, and its semantics report
  it concealed and give no value.
- An option shows the text while held, as a field's reveal button does,
  if the design offers one; otherwise none.

**Done when.**

- [ ] a password field drawn after typing "hunter2" contains no glyph of
  that text in its commands, and seven mask glyphs, in a test
- [ ] the caret after a click between the third and fourth mask is at
  byte 3, and Backspace removes the third character
- [ ] copy is refused and the semantics carry no value

**Waits for** nothing.

**Spec.** §16.2, §19.2.

**Status.** Not started.
