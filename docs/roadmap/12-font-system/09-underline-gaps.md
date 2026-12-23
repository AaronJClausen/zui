## 12-font-system:09-underline-gaps — Underlines that break around descenders

An underline leaves a gap around each letter that crosses it, as
browsers do (CSS's `text-decoration-skip-ink: auto`), so a j, a y or a g
stays readable.

**Grounding** (at `85464de1`; the owner asked for it on 2026-12-22,
after seeing the underlines of `12-font-system:07-underline`).

- `drawDecoratedText` (`draw/src/scene_builder.zig:1621`) fills one
  rectangle, from `zui_glyphs.decorationPixels`
  (`text/glyphs/src/pixel_grid.zig:196`).
- `zui_glyphs.Fonts` has no way for a font system to say where a glyph's
  ink is.
- The glyph atlas keeps each glyph's coverage, at the size and on the
  pixels it is drawn, in memory the scene builder reads.

**Plan.** Read the ink from the atlas's coverage in the line's own rows,
for a font system that declares its coverage to be ink, and fill the
line in pieces between the gaps. A strike and the terminal's attribute
stay whole. `TextDecoration.skips_ink`, on by default, turns it off.

**Done when.**

- [x] an underline breaks where a letter's ink crosses it, and nowhere
  else, at scales of 1, 1.25, 1.5 and 2
- [x] a strike, a line below every descender and a font whose ink is
  unknown are drawn whole
- [x] a text that is not decorated costs what it did
- [ ] the owner approves the test card's `decorated` scene

**Waits for** nothing.

**Spec.** §9.1, §9.4, §13.1, §13.6.2, §19.6.

**Status.** Built, 2026-12-22; it waits for the owner's approval of
`apps/test_card/snapshots/decorated.reference.png`, a candidate written
by `zig build approve` so that the comparisons run. It differs from the
approved image in 23 pixels, all in the `text` region. The other six
scenes are unchanged.

- A column of pixels is ink where a glyph's coverage reaches a quarter
  in the line's rows. The clearance on each side is the line's
  thickness, and a piece no wider than it beside a gap is left out.
- `coverageIsInk` is optional in `zui_glyphs`' font contract; without it
  an underline is solid. `zui_truetype` and the web client's `Text`
  declare it, and the conformance suite checks it.
- No outline is read again and nothing more is cached: the coverage in
  the atlas is the cache. A frame reads only the texels of a decorated
  line's glyphs that lie in the line's rows.
- Without room for every piece beside the glyphs the text is drawn
  alone, and what the whole line needed is in `Diagnostics.needed`.
- `zui_wire` is version 7, whose decorations carry `skips_ink`. A
  `TextDecoration` is still 12 bytes, 16 with `zui.ExtendedColor`, and a
  `TextStyle` 32.
- Direct3D 12 and Vulkan on Windows, and WebGL 2 in Chrome, match the
  reference's image within its tolerances.
- `zig build bench` in `draw/` on Windows, seven runs of each: 1000 warm
  texts build in 73.2 µs at the commit before it and 73.3 µs with it,
  4096 boxes in 11.0 µs and 11.1 µs, the fastest of each, on a machine
  in use. What a decorated text costs was not measured.
- A letter set left of an earlier gap, which takes a large negative
  letter spacing, may be crossed by a piece already given.
- **Not run:** the instruction counts, and the Linux suites, as in
  `12-font-system:07-underline`.
