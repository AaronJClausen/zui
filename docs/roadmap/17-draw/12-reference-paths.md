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
- **What the prototypes did not build** (the report's §11): bands and
  their edges were not timed; the builder's clip and transform lookups
  were left out; everything ran with Turbo Boost on.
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
   device pixel, and conics and rational cubics within the bound of
   SPEC.md §13.6.2, each piece a `segment` with its neighbours, a mitre
   past its limit made a bevel; `zui_curves` (SPEC.md §19.16), a module
   converting a NURBS at its knots, and Catmull-Rom and Hermite curves,
   onto the builder's verbs when they are declared; a fill cut into
   bands 8 device rows tall, its edges in the frame's edge table; dashes
   split; a piece of two equal points dropped and a non-finite point
   ending its subpath; on a device that draws no path, the path lowered
   into rectangles and counted in `lowered`.
3. The reference's coverage of each, as SPEC.md writes it, with tests of
   what the review found: a join's pixels owned once when its distances
   tie; a mitre and a bevel with no seam; a hairline of 0.25 pixels
   against its exact area; a trail tapering from 1 to 12; a translucent
   zig-zag, drawn as SPEC.md promises.
4. The path rows of `zig build bench-vector`, beside the boxes, built by
   the scene builder with its lookups and the bands built, in
   benchmarking mode, held to their §20.2 budgets or reported to the
   owner where the provisional budget does not hold; the most primitives
   and edges each scene uses at each scale.
5. A scene of paths on the test card, and its approved image.

**Done when.**

- [ ] the test card gains a scene of paths, approved from the reference
  (with or after `17-draw:13-gpu-paths`)
- [ ] the six scenes of `zig build bench-vector` meet their §20.2
  budgets in benchmarking mode, each in one batch, and allocate nothing
  after `init` (met by `17-draw:18-path-builder-speed`; the icons' row
  by `17-draw:15-outline-icons`)
- [x] a path past a limit is left out whole and counted
- [x] a frame of no paths builds in the same time as before, by
  `bench-compare`
- [x] every new public API of paths is exercised in
  `core/tests/instantiate.zig`, and each configuration mistake's message
  SPEC.md quotes for paths pinned by a compile-error case (`path()`,
  `beginPath()`, `Stroke.widths` and `colors`, `Dashes.of`,
  `zui_curves.nurbs`), as `17-draw:11-paths-in-spec` left them

**Waits for** `17-draw:11-paths-in-spec`, and for its budgets
`17-draw:18-path-builder-speed`.

**Spec.** §13.6, §17.2, §20.2.

**Status.** In progress. Slice 1 is done: the core declares, stores and
emits paths in a context whose `Config.limits.max_path_points` is above
zero. `ui.path`, `ui.beginPath` and its builder, with every verb and
`arc` written as conics, write into the frame's columns of points,
verbs, weights and a trail's widths and colors, each fixed at `init` and
zero-sized without paths; a path past `max_path_points` or `max_paths`
is left out whole and counted; a renderer that declares `.path` gets
each fill's command and then its stroke's, after the element's
background and gradient and before its children, with its origin,
tolerance and bounds, and `Frame.paths()`; one that does not gets
nothing yet, listed in `Diagnostics.lowered`.
`core/tests/instantiate.zig` exercises it all and five compile-error
cases pin the messages of `path()`, `beginPath()`, `Stroke.widths`,
`Stroke.colors` and `Dashes.of`. The two new limits grow `Diagnostics`
from 96 to 112 bytes. Against its parent, `bench-compare -- 6a7a1f6` in
benchmarking mode (73 rounds on core 3, bands not yet calibrated for
that setup, so 2%) calls no change: no scenario's interval lies wholly
beyond its band. The largest medians are
`4096 interactive, clicked every frame, declare` at +2.7% (+1.2% to
+3.7%) and `1000 cells, nested overlays` at +2.2% (+2.0% to +2.6%), at
the band's edge, and a calibrated run would settle those two.

Slice 2 is done: the core's flattening, `zui.paths`, is `pieceCount` and
`curvePoint` as SPEC.md §13.6.2 writes them and `Flattening`, an
iterator that needs no memory of its own, turning a path's verbs into
subpaths of straight pieces with, at each point, where a trail's width
and color come from; a piece under 1/1024 of a pixel is dropped, a point
that is not finite or past 2²⁴ pixels, or a weight that is not finite
and above 0, ends its subpath, and a fill's subpaths are closed. Its
tests sample each kind of curve, conics of weight 0.05 to 20 among them,
at scales of 1, 2 and 3.5 and find it within its tolerance, and a
quarter circle of radius 100 takes the 15 pieces, and at weights of 0.01
and 50 the 119, that §13.6.2 gives. A renderer without `.path` now gets
each path as §13.3's rectangles: a fill's rows, one device step tall,
each run where its rule finds the winding inside, found crossing by
crossing so lowering keeps no memory either; a stroke's dots every half
width, at least a device step, along each piece, following its dashes
and a trail's widths and colors, and a lone point a dot when its cap is
round; a path whose rectangles do not all fit `max_render_commands` is
left out whole and counted. An interactive element with
`.hit = .{ .stroke = reach }` is hit within reach of its flattened line
inside its clip, in place of its box: `interaction.Results` keeps those
paths' columns, at most `max_path_points`, so a region in a context with
paths grows by 4 bytes and one without paths not at all. 24 new tests,
and `core/tests/instantiate.zig` drives the flattening and a lowered,
hit-tested path. `bench-compare` was not run in this slice: the machine
is not in benchmarking mode and other work was compiling; a frame with
no paths runs no new code, the lowering and the kept columns being
behind `Config.limits.max_path_points`.

Slice 3 is done: `zui_draw` builds paths and the reference draws them.
The primitive format gains `segment` and `fill` (`End`, `SegmentHeader`,
`FillHeader`, `FillEdge`) as SPEC.md §13.6.2 lays them out, the four
existing kinds' layouts unchanged, and the scene the edge table,
`Scene.edges`. `SceneBuilder.buildWithPaths` takes the frame's columns,
`Frame.paths()`; `build` on commands that draw paths is a compile error,
pinned by a case. Each `path` command is flattened through
`zui.paths.Flattening` at the frame's `scale × zoom`, so it is drawn
where the core hits and lowers it: a stroke's pieces become segments as
soon as the point after each is known, each holding its neighbours, a
mitre past its limit a bevel, a trail's joints round and its widths and
colors at each point; dashes split the pieces where they end, in the
primitive's own pixels, a dash of no length a dot under a round cap; a
closed subpath's last piece joins its first, and with dashes when a dash
covers its start, found by walking the dashes once without making
anything; a lone point under a round cap is a disc, a rectangle of its
radius. A fill is device bands 8 rows tall within the clip, each with
the edges crossing its rows, re-flattening the outline for each band so
nothing is kept but the edge table. Their capacities are
`Capacities.edges` (65,536, reserved only by a builder whose commands
draw paths, and by `SceneMemoryOf(ImageHandle, true)`, 1 MiB, while
`SceneMemory` reserves none) and `primitives`; a path past either is
left out whole and counted. `Diagnostics` gains `peak_needed`,
`segments`, `bands`, the capacity `edges` and the lowering `path`.
`Device.paths` is false by default, so every GPU backend's device, which
names none, gets each path as rectangles, a fill's runs one pixel tall
and a stroke's dots, listed as lowered; `CpuRenderer` declares `.path`
and builds them. The reference computes each segment's and band's
coverage as SPEC.md §13.6.4 writes it, its code taken from there. 22 new
tests in `draw/src/path_tests.zig` (draw's unit tests 55 to 77): a
join's pixels owned once where their distances tie, a translucent mitre
drawing 128 over black on all 16 pixels of its corner; a mitre and a
bevel with no seam, every pixel at least 0.75 pixels inside drawn at
255, and only the mitre reaching past the bevel's cut; a quarter-pixel
hairline at level 64, its exact area, along a row, and its exact
thickness summed down columns at a slope; a trail tapering from 1 to 12
as thick at each column as its exact outline within 14/510; a
translucent zig-zag blending once, at most 128, and a line crossing
itself twice, 192, where SPEC.md says it does; both fill rules, a fill's
exact edge areas, a circle within 0.25 of its flattened polygon's area,
a fill under a transform keeping its area; a path past a capacity left
out whole and counted, with `peak_needed` kept across frames; nothing
allocated after `init`; and a scene of every part hashed alike in Debug,
ReleaseFast and wasm32-wasi. Two readings of SPEC.md, written into it:
an edge crossing several bands is stored cut to each band's rows, since
stored whole a band drew the rows of the next that its touched pixels
reach, a second time; and a dash pattern shorter than 1/1024 of a pixel
draws the line whole, so walking its dashes is bounded. The bench rows,
their §20.2 budgets and `bench-compare` come with the next slice; a
frame with no paths runs no new code in the builder but an edge count in
its rollback mark and the peak needs kept at the end of each build.
Slice 4 is done: `zui_curves` (SPEC.md §19.16), a module on `zui` alone,
writes a NURBS curve of degree 1 to 3 onto a path's builder, a span at a
time, split at its knots by `DecomposeCurve` in homogeneous coordinates
after the domain's first knot is inserted to full depth, as lines,
conics or rational cubics, and Catmull-Rom and Hermite splines as
cubics; a curve whose counts do not match panics naming them in safe
builds and is left out otherwise. 11 tests sample each kind against de
Boor's evaluation in f64, or the spline's own basis, within 0.002 units,
and flatten it within the quarter-pixel tolerance; two compile-error
cases pin the degree's message and `core/tests/instantiate.zig` drives
every function. `zig build bench-vector` gains the path rows, each scene
declared as paths (`declareAsPaths`) and built by `buildWithPaths` with
its clip and transform lookups and its bands, and `--scene <kind>`. In
benchmarking mode (Turbo Boost off, `performance` governor, i9-10900K at
3.7 GHz), the median build of 50 at a scale of 1 against §20.2's
provisional budgets, every scene in one batch and none allocating after
`init`:

| Scene | Build ×1 | ×1.25 | ×1.5 | ×2 | Budget | Primitives ×1 / ×2 | Edges ×1 / ×2 |
|---|---|---|---|---|---|---|---|
| chart | 2,430 µs | 2,429 | 2,428 | 2,423 | < 150 µs, not met | 31,984 / 31,984 | 0 |
| sparklines | 4,810 µs | 5,396 | 5,827 | 6,744 | < 150 µs, not met | 20,663 / 21,327 | 24,132 / 28,672 |
| node graph | 2,043 µs | 2,269 | 2,471 | 2,839 | < 250 µs, not met | 19,350 / 27,267 | 0 |
| icons | 1,609 µs | 2,006 | 2,372 | 2,838 | < 15 µs, not met | 1,040 / 1,800 | 7,270 / 10,810 |
| trail | 483 µs | 485 | 486 | 482 | < 10 µs, not met | 998 / 998 | 0 |
| shapes between elements | 273 µs | 297 | 324 | 369 | < 40 µs, not met | 2,690 / 3,590 | 540 / 747 |

In boxes, on the same machine, the icons build in 10.6 µs, the trail in
9.5 µs and the shapes between elements in 42 µs. Callgrind on the path
builds alone puts `zui.paths.Flattening.next` at 43% to 75% of each
scene's instructions, about 330 a polyline point, and a fill's outline
flattened again for each of its bands; the stroke walk
(`StrokeRun.piece`, `walkLines`, `segmentPaintedArea`) most of the rest;
and in the trail, 70% mixing colors in OKLab at every point, even where
the amount is 0 or 1. `17-draw:18-path-builder-speed` takes these on, to
the budgets; the icons' budget assumes a warm atlas of outline masks, so
`17-draw:15-outline-icons` holds it. Against `f6ffec3`, `bench-compare`
in core in benchmarking mode (77 rounds, 3 layouts, bands not
calibrated, so 2%) calls no change: every interval lies within ±3%, the
largest median `documents view, declare` at +0.6% (−0.5% to +1.4%); this
slice changes no code of the core or the builder.

The test card's scene of paths waits: the card's context has no path
limits; enabling them moves `gpu/*/card_drawing.zig` to
`buildWithPaths`; and the GPU renderer does not declare `.path`, so its
lowered rectangles would fail `expectEverySceneApproved` against the
reference's image until `17-draw:13-gpu-paths`. The scene lands with or
after `17-draw:13`. Next: `17-draw:18-path-builder-speed`, then this
item's budgets measured again.
