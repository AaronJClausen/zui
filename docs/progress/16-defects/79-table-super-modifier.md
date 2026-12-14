## 16-defects:79-table-super-modifier — A table adds to its selection by one documented key

A table adds to its selection with Ctrl or Super, but its documentation
names only Ctrl; one of them may be wrong.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- `click.modifiers.control or click.modifiers.super` adds to the
  selection (`core/zui_widgets_data/zui_widgets_data.zig:380`), and the
  same pair moves only the cursor by key (lines 248 and 502).
- The feature tour's table entry and the table's doc comment speak of
  Ctrl.

**Plan.** First confirm whether Super is meant, as Command is on macOS.
If it is, say Ctrl or Command in the doc comment and the feature tour;
if not, drop it, with a test either way.

**Done when.**

- [ ] a test pins which modifiers add to a table's selection
- [ ] the doc comment and the feature tour name the same keys

**Waits for** nothing.

**Spec.** none: widgets.

**Status.** Done: Super is meant, as Command on macOS; the `table` doc
comment and the feature tour name Ctrl or Command, and a test in
`core/zui_widgets_data/tests.zig` pins Super adding to the selection and
taking from it, and Alt alone replacing it. No behaviour changed.
