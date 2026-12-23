## 16-defects:112-color-picker-clipping — The color picker stays inside itself

Parts of the color picker are cut short or drawn past its edges. Each
part is whole and inside its box, at every size.

**Where it is wrong.** At the source, `colorPicker` in
`zui_widgets_data`.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23; read in the code, and which of them the owner saw is settled
by images in the first slice).

- The plane has round corners and does not clip its cells
  (`core/zui_widgets_data/zui_widgets_data.zig:1289`), so square cells
  can cover them. The strips clip (`:1376`).
- The handles and the gamut's line float with no clip (`:1335`,
  `:1348`), so in a scrolled pane, as in the captain's portal, they are
  drawn past its edge.
- A handle of 18 units is centered on its value, so it hangs 9 past the
  end of the plane or strip (`:1319`, `:1406`).
- The hex and OKLCH fields share 240 units whatever the text scale
  (`:1455`), so values are cut.
- The row of swatches does not wrap (`:1427`), and the popover does not
  scroll in a short window.

**Plan.**

- Images first: the picker in the appearance popover and the portal, at
  text scales 1 and 2, both directions and a short window, with every
  clipped or escaping part listed here.
- Clip floating parts to their target, inset the handles' travel by
  their radius, round the plane's cells at its corners, wrap the
  swatches, and size the fields by their text.

**Done when.**

- [ ] a test finds nothing of the picker drawn outside it, or outside a
  pane that scrolls it, with each value at each end
- [ ] each field shows its longest value whole at text scales 1 and 2
- [ ] the owner's look

**Waits for** nothing. `11-polish:109-color-spaces` rebuilds the fields
on it.

**Spec.** §8.3, §19.2.

**Status.** Not started.
