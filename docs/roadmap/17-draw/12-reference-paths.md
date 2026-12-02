## 17-draw:12-reference-paths — Paths in the scene builder and the CPU reference

The core declares and emits paths, the scene builder turns them into
segments and bands, and the reference draws them, the same pixels on
every machine and in every optimize mode.

**Grounding** (at `ed96987`, `VECTOR-RESEARCH-2026-12-02-ed96987.md`).

- **The scenes exist.** `draw/bench/vector_scenes.zig` makes the six
  scenes, and `zig build bench-vector` in `draw/` builds them in today's
  boxes: the node graph is 31,995 rectangles built in 240 µs and drawn
  by the reference in 126 ms at a scale of 1.
- **The prototypes measured** (report §2): the chart's 31,984 segments
  built in 88 µs and drawn on the CPU in 11.6 ms joined; the sparklines'
  200 areas accumulated in 3.6 ms; 4 icon outlines rasterized in 6.2 µs.
- **What it reuses.** The reference's `edgeCoverage`
  (`draw/src/reference.zig`), and `zui_truetype`'s signed-area
  accumulation for a band's winding (`text/truetype/src/raster.zig:55`,
  `:112`).

**Plan.**

1. The core's `path` command and its declaration, `ui.path` and
   `ui.beginPath`, writing into the frame's columns of points, verbs
   and, for a trail, widths and colors, each a pool fixed at `init`; a
   path past a limit left out whole and counted.
2. The builder: curves flattened by Wang's formula within a quarter of a
   device pixel, each piece a `segment` with its neighbours, a mitre or
   bevel join clipping both pieces at its bisector; a NURBS split at its
   knots into rational cubics before it is flattened; a fill cut into
   bands 8 pixels wide, its edges in the frame's edge table; dashes
   split; on a device that draws no path, the path lowered into
   rectangles and counted in `lowered`.
3. The reference's coverage of each, as SPEC.md writes it.
4. The path rows of `zig build bench-vector`, beside the boxes, held to
   their §20.2 budgets.
5. A scene of paths on the test card, and its approved image.

**Done when.**

- [ ] the test card gains a scene of paths, approved from the reference
- [ ] the six scenes of `zig build bench-vector` meet their §20.2
  budgets in benchmarking mode, each in one batch, and allocate nothing
  after `init`
- [ ] a path past a limit is left out whole and counted

**Waits for** `17-draw:11-paths-in-spec`.

**Spec.** §13.6, §17.2, §20.2.

**Status.** Not started.
