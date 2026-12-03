## 12-font-system:01-contract — The text contract

SPEC.md §9 lets text be shaped once and drawn from the result.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-11: A text command carries bytes, so every line is laid out again
  each frame.** The `text` payload is the line's UTF-8, its style and a
  line index (`core/src/commands.zig:107`). Each renderer walks every
  text command's codepoints to fill the atlas
  (`text/glyphs/src/atlas.zig:156`) and again to place quads
  (`text/glyphs/src/pixel_grid.zig:94`), with two atlas probes and two
  indirect calls for each glyph. The core's caches spare measuring, but
  only the atlas survives a frame in a renderer. The caches are keyed by
  size × zoom, so an animated size misses everything
  (`core/src/text.zig:370`), and the widgets find a caret by measuring
  every prefix (`core/zui_widgets/zui_widgets.zig:3820`).
- **F-12: The text rules forbid shaping.** `zui_glyphs.layOut` is a pen
  that adds one advance per codepoint in one font
  (`text/glyphs/src/layout.zig:53`). A renderer reaches fonts through
  `Fonts.advance(font, codepoint)` (`text/glyphs/src/fonts.zig:59`), and
  the font systems' conformance suite fails a glyph whose advance
  depends on its neighbours (`text/glyphs/src/conformance.zig:50`).
  `docs/roadmap/12-font-system/README.md` records "commands carry the
  text and its style, not glyphs". `zui_truetype` declares no
  `zuiSegment`.

It carries D-02 (*Text that is shaped*), under *Made* in
`docs/roadmap/decisions.md`.

**Plan.** The contract measures as now and also shapes: a run of glyphs
with their faces, positions and the bytes each came from. The core
caches the run beside the string it already caches, and the command
carries it with its bytes, which cells, semantics and the wire still
read. Measurement stays additive between break opportunities and nowhere
else. Carets and hit tests are questions asked of a run. The suite's
rules that forbid shaping are replaced by ones that hold measuring and
drawing to the same run.

**Done when.**

- [x] SPEC.md §9.4 and §13.1 state the contract, the run and what the
  command carries
- [x] `docs/roadmap/12-font-system/README.md`'s rules are rewritten to
  match
- [x] the font systems' conformance suite is rewritten on the new rules,
  to fail on today's pen

**To settle.** Whether the wire sends runs or bytes; default: bytes,
shaped again where they are drawn, guarded by the fingerprint as now.

**Waits for** `17-draw:02-scene-builder`, `20-input:01-contract`.

**Spec.** §9.4, §13.1, which this item rewrites.

**Status.** Done. SPEC.md §9.4 states the contract: `zuiMeasure` and a
required `zuiShape`, which writes a run of `ShapedGlyph`s (glyph, face,
cluster, position) into the slice it is given and returns its size,
exactly `zuiMeasure`'s, and its full glyph count; measurement additive
at break opportunities and nowhere else, a run split there being its
parts' runs end to end; the run cache beside the strings, with three
limits, `max_glyphs`, `run_cache_entries` and `run_cache_glyphs`, and
how each fails; each frame owning a copy of its runs, so a render thread
reads them while the next frame shapes; `TextRun` with `caretX` and
`offsetAt`, `ui.textRun`, `Frame.glyphs()` and `Frame.run()`; and the
compile errors, quoted only. §13.1 gives `RenderCommand.Text` its run,
`first_glyph` and `glyph_count` into `Frame.glyphs()`, beside its bytes.
The *To settle* is taken on its default: the wire sends bytes, shaped
again where they are drawn, the fingerprint covering whatever changes a
run (`docs/roadmap/decisions.md`). The conformance suite
(`text/glyphs/src/conformance.zig`) holds measuring and drawing to one
run: `zuiShape`'s, or `layOut`'s for a font system that declares none,
whose size must be `zuiMeasure`'s bit for bit, whose glyphs stand inside
it and name characters as clusters, which split at its breaks is its
parts' runs end to end, and which, shaped into too little room, writes
only what fits and counts the rest. The rule that a glyph's advance is
its codepoint's alone is gone: box fonts that kern within a word pass,
and fonts that measure kerned and draw with the pen, that kern or
substitute across a break, or that count only what fit each fail with
their own error. `zui_truetype` still conforms, on the pixel grid and in
cells, drawn by the pen. The code of the contract, its limits and its
compile-error cases come with `12-font-system:03-runs-and-atlas`, as
ARCHITECTURE.md §7 says.
