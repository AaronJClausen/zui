## 16-defects:42-dialog-sheet-by-width — A narrow desktop window turns dialogs into sheets

A dialog opened with a mouse or the keyboard stays a dialog, however
narrow its window.

**Grounding** (at `cd746798`).

- `dialog` is a sheet along the bottom in any window narrower than 600
  units (`bottom_sheet_below_width`,
  `core/zui_widgets/zui_widgets.zig:1903`, used at `:6084`), whatever
  the user points with. SPEC.md §19.2 says the same, and "a dialog in a
  narrow window is a sheet along its bottom"
  (`core/zui_widgets/overlays_tests.zig:794`) pins it.
- Narrowing a window does not turn a mouse into a finger
  (`33-adaptive`'s first rule).

**Plan.** A dialog is a sheet only where the window is narrow and the
last press before it opened was a touch. It is decided as the dialog
opens, and held until it closes, so that a resize does not change its
form. Otherwise it is centred, no wider than the window less its
margins. `33-adaptive:08-adaptive-components` later takes the idiom in
place of the last press. SPEC.md §19.2 and the doc comment change with
it.

**Done when.**

- [x] at 360 units wide, a dialog opened by a mouse or a key is centred
  and fits, and one opened by touch is a sheet
- [x] a dialog open while its window is resized across 600 units keeps
  its form

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Done. A dialog is a sheet only when its window is narrower
than 600 units as it opens and a touch made the last press before; a
mouse or pen press, a key or no press gives the centred dialog, no wider
than the window less its margins. `DialogState` keeps the form from
opening until it closes, its closing frame included. No public query
told what a press was, so the context gained `ui.lastPressDevice()`, a
`?zui.PressDevice` (`keyboard`, `mouse`, `touch`, `pen`, `eraser`) set
at every pointer button's press and every key down and kept across
frames: SPEC.md §11.1, `core/src/tests/interaction.zig` and
`core/tests/instantiate.zig`. Tests in
`core/zui_widgets/overlays_tests.zig` replace the old sheet test: 360
units wide opened by nothing, a mouse, a key and a touch; a touch in a
wide window; a dialog open across a resize over and under 600 in both
forms; and a dismissed sheet fading out as a sheet after the window
grew. SPEC.md §19.2 and `dialog`'s doc comment are in the present tense,
and `docs/feature-tour.md` and `.html` say so beside the clicks' entry.
`33-adaptive:08-adaptive-components` replaces the last press with the
idiom, and ARCHITECTURE.md §7's row for this difference, which still
says a dialog is a sheet whatever opened it and that no query exists, is
the orchestrator's to close.
