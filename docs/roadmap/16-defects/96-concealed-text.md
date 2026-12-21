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

- [x] a password field drawn after typing "hunter2" contains no glyph of
  that text in its commands, and seven mask glyphs, in a test
- [x] the caret after a click between the third and fourth mask is at
  byte 3, and Backspace removes the third character
- [x] copy is refused and the semantics carry no value

**Waits for** nothing.

**Spec.** §16.2, §19.2.

**Status.** Done. A `password` or `pin` `textField` draws one mask for
each character of its text and of a composition, in runs of up to 96
bytes laid side by side, so no buffer limits the length; the caret, the
scroll and a click measure the masked run while editing works on the
real text. The mask is the field's option `mask`, `•` by default: the
design has no glyph tokens, so it is not the design's. Characters are
code points, as the field's editing is; core has no grapheme
segmentation. The third box's "no value" is read as §13.5 has it: the
semantic value is the masked run, as many masks as characters and no
byte of the text. It is built in a 1024-byte buffer, whole masks only,
so a text of more than 341 characters reports that many masks; nothing
in `Diagnostics` counts the cut, since a widget has no way to report
one. `state.concealed` is not reported: core's `SemanticState` has no
such field, a difference ARCHITECTURE.md §7 records under 20-input. The
field has no copy or cut of its own, so Ctrl+C and Ctrl+X do nothing,
and the input method gets no surrounding text. No reveal option: the
design offers no reveal button. Pinned in
`core/zui_widgets/inputs_tests.zig` by "a password field draws one mask
for each character typed and none of the text", "a click between masks
puts a password field's caret at that character, and Backspace removes
the one before it" and "a password field refuses copy, gives the input
method none of its text, and reports its value as masks".
