## 11-polish:111-field-selection — Selecting and editing in a text field

Text in a field can be selected with the pointer and the keyboard, and
edited with the shortcuts people already know. It is the part of
`11-polish:06-text-editing` that waits for nothing, taken ahead of it at
the owner's request.

**Where it is wrong.** At the source, `editableLine` in `zui_widgets`,
so text and search fields gain it together.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- A field knows one position (`core/zui_widgets/zui_widgets.zig:4037`)
  and no selection. It reads arrows, Home, End, Backspace, Delete and
  Enter, and never a modifier (`:4143`), so Ctrl+Left moves by one
  character and Ctrl+A does nothing.
- A drag already moves the caret (`:4128`); it needs a start to select
  from.
- The text-input session carries a selection (`core/src/input.zig:681`),
  and the field always reports an empty one (`zui_widgets.zig:4264`) and
  drops the one a host sends (`zui_widgets.zig:4288`).
- `write_clipboard` can be called from a widget
  (`core/src/services.zig:189`) if the context allows service calls,
  which is off by default (`core/src/context.zig:142`). An answer to a
  paste goes to a source the application names at compile time
  (`:1672`), which a widget cannot. On the web a paste already arrives
  as text (`hosts/web/web/page_text_field.mjs:7`), so a field that also
  read the clipboard would paste twice.
- Keys are applied before the frame's typed text
  (`zui_widgets.zig:4137`), so typing and then Ctrl+A within one record
  would run in the wrong order.
- There is no run-time sign of the platform's shortcuts. A browser on a
  Mac runs the same module, so it cannot be known at compile time.
- The pen adds advances with no kerning, so a prefix's width is exactly
  where its caret goes, until `12-font-system:03-runs-and-atlas` answers
  it from a run.
- D-16 under *Made* held all of text editing for the text and input
  contracts. Only this part is taken out of it.

**Plan,** a commit for each slice:

1. **Selection.** An anchor and an active end. Shift with any movement
   extends it; a drag, a double click by words, a triple click and
   Ctrl+A all select, and Shift+click extends. Typing and deleting
   replace it. It is drawn in `selection` with `on_selection` text,
   scrolls while dragged past an edge, dims without focus, and is
   reported to the host both ways.
2. **Commands.** Keys become editing commands: move, extend or delete by
   character, word or to the end; select all; copy; cut. The table from
   chord to command is chosen by a convention the host reports: Ctrl
   elsewhere, Option and Command on a Mac. The table is data an
   application may replace, which is where `37-key-bindings` joins and
   where a Vim-like table can later be given.
3. **Paste,** with the answer's route designed and written in SPEC.md
   first, one path on every host.
4. **A password** never gives its text to copy or cut, and moves as one
   word.

**To settle.** Vim motions: planned, none built in, the table and
commands enough for a module to add them; a modal field needs a mode
shown, and Escape, which closes popups. Undo and redo were not asked
for, but are expected beside these: planned, in
`11-polish:06-text-editing`.

**Done when.**

- [ ] a test covers every command by both conventions, with and without
  a selection, in left-to-right text of one and of several bytes a
  character
- [ ] a test drags from one letter to another, types, and finds the
  range replaced and the session's selection right
- [ ] a pasted text arrives once on every host
- [ ] nothing of a password reaches the clipboard
- [ ] the owner edits in the tour's fields, natively and on the web

**Waits for** `16-defects:110-steady-field-text`.

**Spec.** §7.2, §7.4, §19.2.

**Status.** Not started.
