## 17-draw:15-outline-icons — Icons from outlines

An icon is an outline the application declares, drawn as a glyph from
the atlas, so no icon font is needed.

**Grounding** (at `ed96987`, `VECTOR-RESEARCH-2026-12-02-ed96987.md`
§3.2).

- **Every icon is a font glyph today** (`17-draw:07-vocabulary`'s F-06).
- **The atlas already holds coverage** the CPU computed: a glyph is
  rasterized by `zui_truetype`'s signed-area accumulation
  (`text/truetype/src/raster.zig:28`) and kept by `text_store`. The
  research's four icon outlines, 42 quadratics, were accumulated into
  masks in 6.2 µs at a scale of 1 and 14.1 µs at 2; 300 icons drawn from
  the atlas took the GPU 0.004 ms, a tenth of winding in the shader.
- **Found by identity, not by a hash** (the report's §11): hashing the
  outline each frame copies and hashes 300 icons' 9,450 points, much of
  the proposed budget of 15 µs.
- **Built as fills, they are far over it**
  (`17-draw:12-reference-paths`' slice 4): `bench-vector` builds the 300
  icons as paths, each into bands with no atlas, in 1,609 µs at a scale
  of 1 in benchmarking mode, so their §20.2 row is this item's, not
  `17-draw:18-path-builder-speed`'.
- **An application's own icons have no route** (the capability test of
  2026-12-16, `zui-effect-capability-test`, `notes/zui-friction.md`):
  the Tabler subset lacks layers, key and every brand mark, so the app
  drew them from a Nerd Font, whose 0.6 em advance left each icon's gap
  to its label 4 units short until it was wrapped in a fixed box.

**Plan.** An outline is a path the application declares once, as a
constant; `ui.icon(outline, size, color)` places it. The scene builder
finds its mask in the glyph atlas by the outline's identity (the
constant's address, or an id the application gives), its device size and
its fill rule, never reading its points while warm, accumulates it there
on a miss, and emits a `glyph`, so no renderer changes. An outline that
does not fit the atlas is left out and counted, as a glyph is.

An outline is also made at comptime from SVG path data (a `d` attribute
and its view box), so an application takes any icon set's or a brand's
mark as published; an icon is placed in a box of its size, not at a
glyph's advance.

**Done when.**

- [ ] the test card's scene of paths draws icons from outlines, approved
  from the reference, with no icon font loaded
- [ ] an icon made from SVG path data draws as the same outline written
  as a path, centered in its box
- [ ] the icon scene of `zig build bench-vector` meets its §20.2 budget
  with a warm atlas, and allocates nothing after `init`

**Waits for** `17-draw:12-reference-paths`.

**Spec.** §9.4, §13.6.

**Status.** Not started.
