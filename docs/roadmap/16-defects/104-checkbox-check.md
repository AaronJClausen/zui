## 16-defects:104-checkbox-check — A checked box shows a check

A checked checkbox holds a small filled shape, which reads as a radio
button. It holds a check; a filled dot is a radio button's alone.

**Where it is wrong.** At the source, `zui_widgets`.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The mark is a filled square of 0.45 of the box with corners of 2
  (`core/zui_widgets/zui_widgets.zig:1111`, `:1841`), so small that it
  looks like a dot.
- The filter chip draws the design's `check` icon (`:6096`), and a radio
  is a widened ring that leaves a dot, which is right (`:1215`).
- `16-defects:89-menu-check-marks` gave menu items the `check` icon and
  recorded that the checkbox has none. No decision chose the square.

**Plan.**

- Draw the `check` icon through `Widgets.icon`, centered by its ink, in
  `on_accent`, sized to the box and growing by
  `16-defects:103-uncheck-transition`'s value.
- An indeterminate box, if one is added, takes a dash and not a dot.
- The approved images and the tests that read the square's side change.

**To settle.** What an application without the icon font draws: planned,
a check as a short path where the renderer draws paths and "✓"
elsewhere, as the widgets keep text fallbacks by the owner's choice of
2026-12-21. Keeping the square there costs nothing, and still looks like
a radio.

**Done when.**

- [ ] a test finds a checked box drawing the check, and no filled shape
  in it, with the icon font and without
- [ ] the mark stays inside the box and centered within half a pixel at
  every density and text scale
- [ ] the owner's look in the review

**Waits for** `16-defects:103-uncheck-transition`.

**Spec.** §18.2, §19.2.

**Status.** Not started.
