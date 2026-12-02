## 16-defects:05-glyph-atlas — The glyph atlas, until it is replaced

One glyph that cannot be placed costs only itself.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-04: Overflow and failure in the renderer are silent.** The glyph
  atlas is `create(...) catch null`
  (`renderers/sokol/src/renderer.zig:139`), so text disappears if it
  fails.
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

**Plan.** Skip and count a glyph too large for the atlas. Stop wiping
the atlas when the retry cannot succeed. Make a failed atlas an error at
`init`. `12-font-system:03-runs-and-atlas` replaces the atlas; this is
the fix until then.

**Done when.**

- [ ] a frame with one oversize glyph draws every other glyph and
  rasterizes nothing again in the next frame
- [ ] a frame needing more glyphs than fit reports it once and keeps
  what fit
- [ ] a renderer whose atlas cannot be made fails at `init`

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done (`2184868`). A glyph larger than `max_raster_side` is
kept as an empty glyph and counted in `oversize_glyphs`, once; the atlas
starts over only when a frame's glyphs do not fit beside glyphs it no
longer uses, and otherwise keeps what fit and counts the frame in
`overflows`, so a frame repeated rasterizes and uploads nothing (tested:
nine of twelve 300-pixel glyphs kept, no rasterizing in the next frame).
`zui_sokol.Renderer.init` returns `error{OutOfMemory}!Renderer`, so an
atlas that cannot be made fails at `init`; every renderer's
`glyphOverflows()` and the test card's diagnostics count oversize
glyphs.
