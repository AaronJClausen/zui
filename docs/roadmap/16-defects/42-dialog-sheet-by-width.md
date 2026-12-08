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

- [ ] at 360 units wide, a dialog opened by a mouse or a key is centred
  and fits, and one opened by touch is a sheet
- [ ] a dialog open while its window is resized across 600 units keeps
  its form

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Not started.
