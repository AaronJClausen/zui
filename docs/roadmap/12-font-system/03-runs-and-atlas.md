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
- **From `12-font-system:01-contract`.** Each frame copies its lines'
  runs, about 20 bytes a glyph, into memory it owns (SPEC.md §9.4,
  §15.2); that copy is measured against SPEC.md §20.2's budget for 1,000
  warm texts. The font systems' conformance suite finds `zuiShape`'s key
  and glyph types by reflection, since `zui_glyphs` cannot import `zui`,
  so a font system that declares `zuiShape` is held to its rules with no
  change to the suite.

**Plan.** The run cache, and commands that carry runs. An atlas keyed by
face, glyph, size and a fraction of a pixel, with eviction, uploads of
only what changed, one byte for a texel of coverage and a page for
color. Renderers place glyphs and lay nothing out.

The `text` command is 80 bytes in the default context, and its size is
paid by every command of a frame (`12-font-system:07-underline`), so it
should not grow: `first_glyph` and `glyph_count` beside its `line` and
`decoration` would make it 88. Those two are 4 bytes together, as an
index into a column of the frame with a record for each line would be,
holding its glyph range, its index and its decoration.

**Done when.**

- [ ] no renderer walks codepoints, and warm text draws with no call
  into the text contract
- [ ] glyphs sit at fractions of a pixel, and spacing at a scale of 1 is
  even, in the reference's snapshots
- [ ] a full atlas evicts what is least used and never wipes
- [ ] the renderer's cost for 1,000 warm lines is measured against
  today's

**Waits for** `12-font-system:01-contract`,
`12-font-system:02-own-face`, `17-draw:05-renderers-on-draw`.

**Spec.** §9.3, §13.1, as `12-font-system:01-contract` writes them.

**Status.** Not started.
