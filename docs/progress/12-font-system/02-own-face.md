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
