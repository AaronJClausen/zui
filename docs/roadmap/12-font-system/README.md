# 12-font-system: The font system

A contract with default implementations, through which an application
brings any typeface and any compatible font library, and zui makes it
work on every renderer. The packages already have room for it: what font
systems and renderers share is `zui_glyphs` (`text/glyphs/`), the
default font system is `zui_truetype` (`text/truetype/`), and the
bundled typefaces are `zui_fonts` (`text/fonts/`), so the font system
moves nothing. Measuring and drawing already take their glyphs from one
layout, so it inherits no two loops that must agree. It is stage 12 of
SPEC.md §21, zui's own face in wave 1 of the platform plan and the rest
in wave 5 (`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.10): zui's own
face, parsing and rasterizing in Zig; the text contract shaping once,
its run carried by the command beside its bytes; an atlas with eviction
and subpixel positions; shaping; bidirectional and complex scripts;
fallback and the system's fonts.

**What the platform plan changes.** D-02 (*Text that is shaped*, under
*Made* in `docs/roadmap/decisions.md`) replaced the rule that commands
carry the text and its style, not glyphs: a command carries its shaped
run beside its bytes, which cells, semantics and the wire still read,
and measurement is additive at break opportunities only, no longer glyph
by glyph. `12-font-system:01-contract` wrote it into SPEC.md §9.4 and
§13.1 and the rules below. D-01 (*The scope*) makes the face, the shaper
and the rasterizer zui's own, so the "later" implementations the layers'
table once named (FreeType, HarfBuzz, the platforms' faces) are no
longer the plan: zui's own face (`12-font-system:02-own-face`) has
replaced stb_truetype, and its runs, atlas and shaper
(`12-font-system:03-runs-and-atlas`, `12-font-system:04-shaping`)
replace `zui_glyphs`' pen.

**The layers.** Every mature text stack splits text into the same parts:
Skia (typeface, font, shaper, text blob), cosmic-text (fontdb for
discovery, rustybuzz for shaping, swash for rasterization, its own
layout and glyph cache), egui (fonts laid out into a galley of
positioned glyphs, rasterized on demand into one atlas, drawn as
textured triangles), and Dear ImGui 1.92 (a font loader interface with
stb_truetype and FreeType behind it, glyphs loaded on demand into an
atlas that grows, which the renderer backend uploads):

| Layer | Turns | into | Implementations, now or later |
|---|---|---|---|
| source | a name, a file, embedded bytes, a system font | font bytes | `zui_fonts`; a host's system fonts (DirectWrite, fontconfig, CoreText), as a host service |
| face | font bytes | metrics, glyph ids, outlines or bitmaps | `zui_truetype`, zui's own; FreeType; DirectWrite and CoreText faces; bitmap faces |
| shaping | a line and a `MeasureKey` | a run: glyphs with their faces, positions and clusters, and its size | today one per-glyph pen in `zui_glyphs`; the contract's `zuiShape`, kept by the core and carried by the command (`12-font-system:03-runs-and-atlas`), zui's own shaper (`12-font-system:04-shaping`) and fallback (`12-font-system:06-system-font-fallback`) |
| raster | a glyph at a size | coverage, SDF, color, or nothing | `zui_truetype`'s, FreeType, platform rasterizers; nothing for a renderer that draws cells or outlines |
| atlas | rasters | texels in a cache with dirty rectangles | `zui_glyphs`, in the texel layout each renderer asks for |
| draw | a command's run and an atlas, or its bytes for cells | pixels or cells | each renderer, laying nothing out |

**The rules it keeps:**

- **One run, measured and drawn.** The text contract measures a line
  (`zuiMeasure`) and shapes it (`zuiShape`) into one run: glyphs with
  their faces, positions and the bytes each came from, whose size is
  exactly what it measures. The core shapes each line once, keeps the
  run in its run cache beside the strings, and copies it into the frame,
  where the `text` command carries it beside its bytes. A renderer
  places the run's glyphs and lays nothing out; cells, the semantics and
  the wire read the bytes. Carets, selections and hit tests are
  questions asked of a run (`TextRun.caretX`, `offsetAt`), never
  prefixes measured. (SPEC.md §9.4, §13.1.)
- **Additive at break opportunities, and nowhere else.** Split where a
  line may break, a run measures as its parts do and is their runs end
  to end, so the core caches segments and wraps by adding. Within a
  segment a glyph's advance may depend on its neighbours: kerning,
  ligatures, marks and fallback are the shaper's.
- **The wire sends bytes.** `zui_wire` carries a text command's bytes,
  not its run; the side that draws shapes them again with its own fonts,
  which the stream's `zuiFingerprint` has checked are the application's,
  so the run is the one that was measured.
- **The renderer declares what it draws, the font system provides it.**
  As a renderer declares `zui_commands` and `zui_output_formats`, it
  declares the glyph placement it can draw (`glyph_placement`): on a
  pixel grid, or one glyph per cell, as the terminal does. The font
  system lays text out for it, so a typeface brought by the application
  works on the terminal, with every glyph one cell wide and measured as
  such, and on a GPU, with its own advances. This is how the terminal
  runs the tour.
- **Core stays out of fonts.** The text contract in `zui_core` (SPEC.md
  §9.4: `zuiMeasure`, `zuiShape`, `zuiSegment`, `zuiFingerprint`,
  `FontId`, `MeasureKey`, `ShapedGlyph`, `TextRun`) does not import
  `zui_glyphs`. What font systems and renderers agree on lives in
  `zui_glyphs`, as does its conformance suite, since `zui_testing` is
  part of core.
- **Text looks its best with no setup.** Out of the box, text is drawn
  in `zui_fonts`' typefaces through `zui_truetype`: an application that
  names no fonts gets Atkinson Hyperlegible as font 0. A renderer's or
  library's built-in fonts (sokol's 8×8 bitmap fonts, raylib's default
  font) are never a default and are not part of zui.
- **`text/` is a family,** as `renderers/` and `hosts/` are. A new face,
  shaper or rasterizer is a new package beside `truetype/` (`freetype/`,
  `harfbuzz/`), and a platform's system fonts are its host's. None is
  created ahead of the font system's own items.

**What `zui_glyphs` holds today** is what today's renderers need, and
the font system's items design the contract properly and may change all
of it:

- `Codepoints`, a run's codepoints;
- `Fonts`, the type-erased fonts a renderer draws through, with
  `FontMetrics` and `GlyphBox`, made from any text contract that
  provides `fontMetrics`, `advance`, `glyphIndex`, `glyphBox` and
  `rasterize`;
- `Placement` and `placementOf(Renderer)`, the pixel grid or cells;
- `layOut` and `measure`: the pen that lays a run out from each glyph's
  advance and the letter spacing, without kerning, so measurement stays
  additive, into `PositionedGlyph`s (font, glyph id, position), every
  glyph one cell in cell placement;
- `glyphQuads`, the pixel grid's quads, each half a texel wider than its
  glyph's coverage;
- `Atlas`, which takes coverage from any face on first use into memory
  reserved at `init`, packs it in rows, and lays it out in the
  `TexelLayout` the renderer asks for (sokol's and raylib's RGBA, the
  browser's RG8);
- `decorationPixels` and `underlinePieces`, where a decorated line lies
  and where an underline breaks around the letters that cross it;
- `expectFontsConform`, the font systems' conformance suite, which holds
  a font system's measuring and drawing to one run: `zuiShape`'s, or the
  pen's for a font system that declares none, the size of which is what
  `zuiMeasure` gives, additive and drawn end to end at break
  opportunities and free to shape between them.

**Done when:** stb_truetype is gone; no renderer walks codepoints;
kerned pairs and ligatures draw; Unicode's segmentation, line-breaking
and bidirectional conformance files pass; a character an installed font
has is never a missing-glyph box.

**Status.** Not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `12-font-system:03-runs-and-atlas` Runs in the command, and a new atlas | not started |
| `12-font-system:04-shaping` Shaping | not started |
| `12-font-system:05-bidirectional-and-complex` Bidirectional and complex scripts | not started |
| `12-font-system:06-system-font-fallback` Fallback and the system's fonts | not started |
| `12-font-system:08-sizes-and-families` A text size is the em | not started: decision 9 made on 2026-12-26 |
| `12-font-system:10-font-families` Families, checked by the compiler | not started; waits on `12-font-system:08-sizes-and-families` |
| `12-font-system:11-fonts-by-purpose` Fonts named by what they are for | not started; waits on `12-font-system:10-font-families` |
| `12-font-system:12-missing-glyph-check` Characters no font has, found by the compiler | not started: a question, its cost to be measured; waits on `12-font-system:10-font-families` |
