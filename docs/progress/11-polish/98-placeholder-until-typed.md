## 11-polish:98-placeholder-until-typed — A placeholder stays until something is typed

A focused, empty text field hides its placeholder. Browsers, Windows,
macOS and GNOME keep it until the first character, and the caret already
says the field has focus.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`), whose reference
images of a page show the placeholder in the focused field).

- `textField` draws the placeholder only when
  `text.len == 0 and !focused`
  (`core/zui_widgets/zui_widgets.zig:4131`).

**Plan.** Drop `!focused`: the placeholder shows while the field and any
composition are empty, the caret drawn at its start, in the direction of
the field. The review's text-field permutations are judged again.

**Done when.**

- [x] a focused, empty field draws its placeholder and its caret, and
  one character removes the placeholder, in a test
- [x] a composition in progress hides it
- [x] the owner's look at the text field's focused permutations

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Done: a focused, empty text field keeps its placeholder
where it was, the caret floating over its start (the right edge in right
to left) and taking no width, and a composition in progress or one typed
character hides it; the placeholder's rect is the same unfocused and
focused, in both directions; the search field's shortcut hint still
shows only while empty and unfocused, as SPEC §19.2 says. Pinned by "a
focused empty text field keeps its placeholder beside its caret until a
character is typed" and "a composition in progress hides a text field's
placeholder" in `core/zui_widgets/inputs_tests.zig`. The owner accepted
the text field's focused permutations in the review, right to left among
them, on 2026-12-21.
