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
*Made* in `roadmap/decisions.md`) replaces the first rule below, that
commands carry the text and its style, not glyphs: a command carries its
shaped run beside its bytes, which cells, semantics and the wire still
read, and measurement is additive at break opportunities only, no longer
glyph by glyph. D-01 (*The scope*) makes the face, the shaper and the
rasterizer zui's own, so the "later" implementations the layers' table
names (FreeType, HarfBuzz, the platforms' faces) are no longer the plan:
zui's own face (`12-font-system:02-own-face`) has replaced stb_truetype,
and its runs, atlas and shaper (`12-font-system:03-runs-and-atlas`,
`12-font-system:04-shaping`) replace `zui_glyphs`' pen. The layers and
rules below are as they stood before the plan;
`12-font-system:01-contract` rewrites them.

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
| layout | a run and a `MeasureKey` | positioned glyphs and their extent | one per-glyph pen in `zui_glyphs`, additive as SPEC.md §9.4 requires; a shaper (HarfBuzz) and font fallback later |
| raster | a glyph at a size | coverage, SDF, color, or nothing | `zui_truetype`'s, FreeType, platform rasterizers; nothing for a renderer that draws cells or outlines |
| atlas | rasters | texels in a cache with dirty rectangles | `zui_glyphs`, in the texel layout each renderer asks for |
| draw | positioned glyphs and an atlas | pixels or cells | each renderer |

**The rules it keeps:**

- **One layout, two readers** *(replaced by D-02)*. A text's
  `zuiMeasure` and its drawing take their glyph positions from the same
  function, in `zui_glyphs`. A renderer places what the layout gives it
  and advances no pen of its own. Commands carry the text and its style,
  not glyphs, so frames and the wire stay as they are; a remote renderer
  runs the same layout, which the text contract's `zuiFingerprint`
  guards.
- **The renderer declares what it draws, the font system provides it.**
  As a renderer declares `zui_commands` and `zui_output_formats`, it
  declares the glyph placement it can draw (`glyph_placement`): on a
  pixel grid, or one glyph per cell, as the terminal does. The font
  system lays text out for it, so a typeface brought by the application
  works on the terminal, with every glyph one cell wide and measured as
  such, and on a GPU, with its own advances. This is how the terminal
  runs the tour.
- **Core stays out of fonts.** The text contract in `zui_core` (SPEC.md
  §9.4: `zuiMeasure`, `zuiSegment`, `zuiFingerprint`, `FontId`,
  `MeasureKey`) does not import `zui_glyphs`. What font systems and
  renderers agree on lives in `zui_glyphs`, as does its conformance
  suite, since `zui_testing` is part of core.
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
- `expectFontsConform`, the font systems' conformance suite.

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
| `12-font-system:01-contract` The text contract | not started |
| `12-font-system:02-own-face` zui's own face | done |
| `12-font-system:03-runs-and-atlas` Runs in the command, and a new atlas | not started |
| `12-font-system:04-shaping` Shaping | not started |
| `12-font-system:05-bidirectional-and-complex` Bidirectional and complex scripts | not started |
| `12-font-system:06-fallback-and-system-fonts` Fallback and the system's fonts | not started |

---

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
  every prefix (`core/zui_widgets/zui_widgets.zig:3257`).
- **F-12: The text rules forbid shaping.** `zui_glyphs.layOut` is a pen
  that adds one advance per codepoint in one font
  (`text/glyphs/src/layout.zig:53`). A renderer reaches fonts through
  `Fonts.advance(font, codepoint)` (`text/glyphs/src/fonts.zig:59`), and
  the font systems' conformance suite fails a glyph whose advance
  depends on its neighbours (`text/glyphs/src/conformance.zig:50`).
  `roadmap/12-font-system.md` records "commands carry the text and its
  style, not glyphs". `zui_truetype` declares no `zuiSegment`.

It carries D-02 (*Text that is shaped*), under *Made* in
`roadmap/decisions.md`.

**Plan.** The contract measures as now and also shapes: a run of glyphs
with their faces, positions and the bytes each came from. The core
caches the run beside the string it already caches, and the command
carries it with its bytes, which cells, semantics and the wire still
read. Measurement stays additive between break opportunities and nowhere
else. Carets and hit tests are questions asked of a run. The suite's
rules that forbid shaping are replaced by ones that hold measuring and
drawing to the same run.

**Done when.**

- [ ] SPEC.md §9.4 and §13.1 state the contract, the run and what the
  command carries
- [ ] `roadmap/12-font-system.md`'s rules are rewritten to match
- [ ] the font systems' conformance suite is rewritten on the new rules,
  to fail on today's pen

**To settle.** Whether the wire sends runs or bytes; default: bytes,
shaped again where they are drawn, guarded by the fingerprint as now.

**Waits for** `17-draw:02-scene-builder`, `20-input:01-contract`.

**Spec.** §9.4, §13.1, which this item rewrites.

**Status.** Not started.

## 12-font-system:02-own-face — zui's own face

Font files are parsed and rasterized in Zig, and no input can read out
of bounds.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-14: The font parser is C that trusts its input.**
  `text/truetype/src/face.zig` binds stb_truetype, which checks no
  bounds; the web host loads fonts that arrive at run time and says so
  (`hosts/web/src/text.zig:31`). A collection's tables are read at
  offsets relative to the wrong start (`text/truetype/src/face.zig:81`,
  `:179`), and only its first face loads. A `Text` holds eight fonts
  (`text/truetype/src/root.zig:33`). Rasterizing is unhinted coverage
  with no subpixel offset (`text/truetype/src/face.zig:130`).

**Plan.** A parser for the tables in use and a rasterizer that fills
outlines by exact coverage, behind the five methods
`text/truetype/src/face.zig` already gives. It depends on nothing else
here, so it can start at once.

**Done when.**

- [x] the bundled faces measure and rasterize as before, within a stated
  tolerance
- [x] a corpus of malformed fonts is refused without a fault, under a
  fuzzer in CI
- [x] every face of a collection loads
- [x] stb_truetype and text's last C file are gone

**Waits for** nothing.

**Spec.** §9.4.

**Status.** Done. `text/truetype/src/` reads fonts with `sfnt.zig` (the
table directory and collections, `head`, `hhea`, `hmtx`, `maxp`, `cmap`
formats 0, 4, 6, 12 and 13, `loca`, `glyf`, `OS/2`), decodes outlines
with `outline.zig` (simple and composite glyphs, nested at most 8 deep,
of at most 1,024 components and 65,536 points) and fills them by exact
signed-area accumulation in `raster.zig`, flattening curves to 0.35 px
as stb_truetype did, in bands of rows when a box needs more than the
scratch holds. Every read is checked against the font's bytes; what can
be checked once is checked at `init`. `Face.initInCollection`,
`Face.countIn` and `Text.addFontInCollection` load any face of a
collection, whose table offsets count from the start of the file.
Against stb_truetype, over every bundled font, metrics, glyph indices
for every codepoint to U+10FFFF, advances and boxes at 8, 11, 13, 16,
24, 48 and 160 px were identical; of 27.2 million pixels in 27,433
rasters, 96.3 to 98.8% per font were identical and 98.3 to 99.5% within
2 levels of 255, with a worst pixel 94 levels apart, a worst glyph mean
of 3.24 levels and a worst glyph total 3.5% apart. The differences are
stb_truetype's: the new fill is exact to within 0.5 levels of each
pixel's area (a test), and against an 8×8 supersampled reference the two
err alike (2.902 against 2.905 levels on average for Atkinson
Hyperlegible Regular). The tests pin stb_truetype's indices, advances
and boxes for a spread of glyphs, and their coverage totals to within
4%. Malformed input: a corpus of 128 fonts broken in the directory,
every table, `loca`, simple and composite glyphs, `cmap` and a
collection's header (99 refused, the rest read and drawn), and a seeded
mutation fuzzer of 6,000 fonts (about half load, 100,928 glyphs drawn),
all in `text/truetype`'s `zig build test`, which takes 3 s in Debug; a
`std.testing.fuzz` entry runs the same body, but Zig 0.16.0's test
runner fails to compile any fuzz test under `zig build test --fuzz`
(`lib/compiler/test_runner.zig:566` passes a `builtin.StackTrace` to
`std.debug.writeStackTrace`), so it runs only once, on empty input,
until the toolchain is fixed. `stb_truetype.c` and the `stb` dependency
are gone; `renderers/sokol/src/composition.c`, the repository's last C
file, leaves with `18-gpu:08-retire-sokol`.

## 12-font-system:03-runs-and-atlas — Runs in the command, and a new atlas

A line is laid out once, when it is measured, and drawn from that.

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
  every prefix (`core/zui_widgets/zui_widgets.zig:3257`).
- **F-13: The glyph atlas thrashes and wastes.** The atlas is 1024 ×
  1024, fixed at comptime, keyed by font, whole pixel size and
  codepoint, with no eviction (`text/glyphs/src/atlas.zig:44-95`).
  `addGlyphs` returns at the first `error.Full`, which a single glyph
  box over 320 pixels also raises (`:133`); the retry after `reset`
  fails at the same glyph, so the atlas is wiped, rasterized again and
  uploaded again every frame, and the glyphs after it never appear
  (`:156-176`). Any new glyph uploads the whole image, and sokol makes a
  new 4 MiB texture for it (`renderers/sokol/src/renderer.zig:500`). The
  RGBA layout spends four bytes on one byte of coverage. Each glyph's
  origin is rounded to a whole pixel by itself
  (`text/glyphs/src/pixel_grid.zig:60`).

**Plan.** The run cache, and commands that carry runs. An atlas keyed by
face, glyph, size and a fraction of a pixel, with eviction, uploads of
only what changed, one byte for a texel of coverage and a page for
color. Renderers place glyphs and lay nothing out.

**Done when.**

- [ ] no renderer walks codepoints, and warm text draws with no call
  into the text contract
- [ ] glyphs sit at fractions of a pixel, and spacing at a scale of 1 is
  even, in the reference's snapshots
- [ ] a full atlas evicts what is least used and never wipes
- [ ] the renderer's cost for 1,000 warm lines is measured against
  today's

**Waits for** `12-font-system:01-contract`,
`12-font-system:02-own-face`, `17-draw:05-renderers-on-zui-draw`.

**Spec.** §9.3, §13.1, as `12-font-system:01-contract` writes them.

**Status.** Not started.

## 12-font-system:04-shaping — Shaping

Text in Latin, Greek and Cyrillic is set as its fonts intend, and every
script breaks into lines.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-12: The text rules forbid shaping.** `zui_glyphs.layOut` is a pen
  that adds one advance per codepoint in one font
  (`text/glyphs/src/layout.zig:53`). A renderer reaches fonts through
  `Fonts.advance(font, codepoint)` (`text/glyphs/src/fonts.zig:59`), and
  the font systems' conformance suite fails a glyph whose advance
  depends on its neighbours (`text/glyphs/src/conformance.zig:50`).
  `roadmap/12-font-system.md` records "commands carry the text and its
  style, not glyphs". `zui_truetype` declares no `zuiSegment`.

**Plan.** Kerning, ligatures and mark placement from the fonts' own
tables. Grapheme clusters and line-break opportunities from Unicode's
rules, as the default segmentation.

**Done when.**

- [ ] kerned pairs and ligatures are drawn, in the reference's snapshots
- [ ] a caret moves by grapheme cluster
- [ ] CJK and Thai text wraps
- [ ] Unicode's conformance files for segmentation and line breaking
  pass

**Waits for** `12-font-system:03-runs-and-atlas`.

**Spec.** §9.2, §9.4.

**Status.** Not started.

## 12-font-system:05-bidirectional-and-complex — Bidirectional and complex scripts

Arabic, Hebrew and the Indic scripts are shaped and ordered correctly.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-12: The text rules forbid shaping.** `zui_glyphs.layOut` is a pen
  that adds one advance per codepoint in one font
  (`text/glyphs/src/layout.zig:53`). A renderer reaches fonts through
  `Fonts.advance(font, codepoint)` (`text/glyphs/src/fonts.zig:59`), and
  the font systems' conformance suite fails a glyph whose advance
  depends on its neighbours (`text/glyphs/src/conformance.zig:50`).
  `roadmap/12-font-system.md` records "commands carry the text and its
  style, not glyphs". `zui_truetype` declares no `zuiSegment`.

**Plan.** Unicode's bidirectional algorithm, giving runs in visual order
for each line, and the shaping the complex scripts' tables ask for.

**Done when.**

- [ ] Unicode's bidirectional conformance file passes
- [ ] mixed Arabic and Latin lines draw, wrap, select and place a caret
  correctly
- [ ] shaping agrees with a reference shaper over a corpus for each
  script claimed

**Waits for** `12-font-system:04-shaping`.

**Spec.** §8.1, §9.2, §9.4.

**Status.** Not started.

## 12-font-system:06-fallback-and-system-fonts — Fallback and the system's fonts

A character no named font has is still drawn, and an application can use
what is installed.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-12: The text rules forbid shaping.** `zui_glyphs.layOut` is a pen
  that adds one advance per codepoint in one font
  (`text/glyphs/src/layout.zig:53`). A renderer reaches fonts through
  `Fonts.advance(font, codepoint)` (`text/glyphs/src/fonts.zig:59`), and
  the font systems' conformance suite fails a glyph whose advance
  depends on its neighbours (`text/glyphs/src/conformance.zig:50`).
  `roadmap/12-font-system.md` records "commands carry the text and its
  style, not glyphs". `zui_truetype` declares no `zuiSegment`.
- **F-14: The font parser is C that trusts its input.**
  `text/truetype/src/face.zig` binds stb_truetype, which checks no
  bounds; the web host loads fonts that arrive at run time and says so
  (`hosts/web/src/text.zig:31`). A collection's tables are read at
  offsets relative to the wrong start (`text/truetype/src/face.zig:81`,
  `:179`), and only its first face loads. A `Text` holds eight fonts
  (`text/truetype/src/root.zig:33`). Rasterizing is unhinted coverage
  with no subpixel offset (`text/truetype/src/face.zig:130`).

**Plan.** A chain of faces for each style, tried for each cluster. The
system's fonts found by the host, as a service. Color glyphs. No fixed
count of fonts.

**Done when.**

- [ ] text mixing scripts and emoji draws with no missing-glyph box
  where any installed font has the glyph
- [ ] an application lists and loads the system's fonts on Windows and
  Linux
- [ ] color emoji are drawn by every backend and the reference

**Waits for** `12-font-system:03-runs-and-atlas`.

**Spec.** §9.4, §16.3.

**Status.** Not started.
