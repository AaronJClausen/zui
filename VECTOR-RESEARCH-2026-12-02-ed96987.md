# Vector Research: Lines, Curves, Shapes and Trails

| | |
|---|---|
| Repository | zui |
| Commit | `ed96987` (`main`) |
| Date | 2026-12-02 |
| Item | `17-draw:10-vector-research` (`docs/progress/17-draw/10-vector-research.md`) |
| Method | Reading of the literature and libraries named in each section; prototypes of each technique on the CPU and on OpenGL 3.3 through `gpu/gl/`'s EGL loader, offscreen; the six scenes of question 6 measured at scales of 1, 1.25, 1.5 and 2. The CPU was in its normal mode (Turbo Boost on), so every time is an indication: the numbers compare techniques with each other in one run, not with SPEC.md §20.2's budgets. GPU times are the median of 30 frames' `GL_TIME_ELAPSED` queries, after 5, on an NVIDIA RTX 2060 SUPER, and on Mesa's llvmpipe, whose times are noisy and indicate only order. |
| Prototypes | throwaway, and deleted before the item closed: `draw/bench/vector_prototypes.zig` (each lowering and a CPU drawing of each), `draw/bench/vector_research.zig` (its timings, `zig build bench-vector-research` in `draw/`) and `gpu/gl/src/vector_gpu_prototype.zig` (the same lowerings drawn by five GLSL 3.30 pipelines, `zig build vector-gpu-prototype` in `gpu/gl/`). What stays: the six scenes, `draw/bench/vector_scenes.zig`, and `zig build bench-vector` in `draw/`, which builds them in today's boxes. |

## 1. Summary

zui should draw lines, curves and trails as **segments**: the scene
builder flattens every curve to straight pieces within a quarter of a
device pixel (Wang's formula), and each piece is one 64-byte primitive
whose coverage is the reference's own exact area of a pixel inside a
straight edge, taken at the distance to the piece. A segment knows the
points before and after it on its line, so a pixel is drawn only by the
piece nearest it: a translucent line blends once at every join, and
joins are round. Fills are of two kinds: an outline that does not change
between frames, such as an icon, is accumulated on the CPU into the
glyph atlas, as a glyph is, and drawn as a glyph; any other fill is
drawn by **winding in the shader, in bands**: the builder cuts the
fill's bounds into strips 8 pixels wide, and each strip is one primitive
that counts the crossings of the few edges in it, read from a table of
the frame's edges.

This keeps SPEC.md §13.6's model whole: one record per primitive, its
pixels a function of the pixel's centre, nothing tessellated and nothing
multisampled, every frame one batch. It needs nothing of a backend in
`18-gpu` that OpenGL ES 3.0 and WebGL 2 do not have.

What was measured, at a scale of 1 (2 in brackets), with today's boxes
for comparison:

| Scene | Today, in boxes | Recommended | GPU time, recommended |
|---|---|---|---|
| a chart of 16 series of 2,000 points | 3,840 rectangles, 240 KiB, built in 30 µs; a column every 2 units, stairs on a slope | 31,984 segments, 2.0 MiB, built in 88 µs | 0.082 ms (0.099) |
| 200 sparklines with their areas | 25,494 rectangles, 1.6 MiB, 196 µs | 19,800 segments and 3,400 bands | 0.051 + 0.140 ms (0.048 + 0.241) |
| 500 node-graph edges | 31,995 rectangles, 2.0 MiB, 240 µs | 19,350 segments (27,267), 1.2 MiB, 116 µs | 0.084 ms (0.226) |
| 300 icons | 300 glyphs of an icon font | 300 glyphs of 4 outlines rasterized once, 6.2 µs (14.1) | 0.004 ms (0.012) |
| a trail of 1,000 points | 998 rectangles, 7 µs, alpha in steps | 999 segments, 62 KiB, 3.6 µs, width and alpha along each | 0.005 ms (0.012) |
| 100 shapes between elements | 3,849 rectangles, 31 µs | 2,065 segments and 100 arrowheads, routed in 0.19 µs | 0.014 ms (0.032) |

The recommendation, its primitives, its API and its budgets are in §8;
how `17-draw:11-paths-in-spec` to `17-draw:16-anchored-shapes` take it,
in §9; what needs the owner, in §10; what a review of this report found
after it closed, and which item takes each finding, in §11.

## 2. The scenes and how they were measured (question 6)

The six scenes are `draw/bench/vector_scenes.zig`, made the same on
every run from a fixed xorshift seed, in a viewport of 1,440 × 900
units:

| Scene | Geometry | Points |
|---|---|---|
| chart, 16 × 2,000 points | 16 polylines across a plot of 1,240 × 700 units, width 1.5 | 32,000 |
| 200 sparklines | 200 polylines of 100 points in 128 × 32 units, width 1.5, each with the area beneath it, a polygon of 102 points at a quarter alpha | 40,400 |
| 500 node-graph edges | horizontal cubics from the left half to the right, as `nodeGraph` draws them, width 2 | 2,000 |
| 300 icons | 24-unit icons of four outlines (a ring, a star, a framed square, a drop) of 42 quadratics in all, non-zero | 9,450 |
| a trail of 1,000 points | a spiral whose width grows from 1 to 12 units and alpha from 0 to 1 | 1,000 |
| 100 shapes between elements | 200 bordered elements, and between 100 pairs a route from one's right side to the other's left, half orthogonal and half a cubic, each with an arrowhead | 700 |

**Where they live.** The Plan put the scenes in `core/bench/bench.zig`.
They measure building `zui_draw`'s primitives, not the core's layout, so
they are in `draw/bench/`, beside the scene builder's benchmark, and
`zig build bench-vector` in `draw/` runs them: each scene declared in
boxes as the views draw today, built by `SceneBuilder` and drawn by the
CPU reference at each scale. When `17-draw:12-reference-paths` builds
paths, the same scenes gain the path rows; the core's benchmark keeps
timing layout, which paths change little.

**Today, in boxes,** from `zig build bench-vector` (build: the fastest
of 50; reference: the CPU reference drawing the scene, the fastest of 3;
the builder's memory fixed at `init` is its default, 9,825 KiB, in every
scene):

| Scene | Commands | Primitives | KiB | Build | Reference ×1 | ×1.25 | ×1.5 | ×2 |
|---|---|---|---|---|---|---|---|---|
| chart | 3,840 | 3,840 | 240 | 30.0 µs | 9.4 ms | 13.8 | 18.9 | 30.6 |
| sparklines | 25,556 | 25,494 | 1,593 | 196 µs | 36.6 ms | 52.5 | 69.1 | 116.0 |
| node graph | 31,995 | 31,995 | 2,000 | 240 µs | 126.1 ms | 191.5 | 264.8 | 446.0 |
| icons | 300 | 300 | 19 | 7.0 µs | 1.9 ms | 2.8 | 3.8 | 6.8 |
| trail | 999 | 998 | 62 | 7.0 µs | 5.9 ms | 8.9 | 12.4 | 21.3 |
| shapes between elements | 3,849 | 3,849 | 241 | 30.7 µs | 52.3 ms | 78.0 | 112.0 | 191.0 |

The node graph shows what the boxes cost: a curve is up to 64 boxes, so
500 edges are 32,000 rectangles, more than the 19,350 segments that draw
them exactly. The chart shows the opposite: 240 columns a line are fewer
primitives than its 1,999 pieces, and they are why a slope is stairs.

**Each technique,** at each scale, on the same scenes: lowering into
records, their bytes, the prototype's CPU drawing, and the GPU's time.
Building times are the prototype's, with no clip or transform lookup.

| Scene, ×1 | Segments | Segments, joined | Lines and quadratics | Triangles (CPU stroke) | Band fills |
|---|---|---|---|---|---|
| chart: records | 31,984, 2.0 MiB | the same | the same | 128,000 vertices, 575,712 indices, 3.7 MiB | |
| built | 88 µs | 88 µs | 89 µs | 331 µs | |
| drawn on the CPU | 13.4 ms | 11.6 ms | 13.1 ms | | |
| GPU ×1 / ×2 | 0.065 / 0.080 ms | 0.082 / 0.099 ms | the same | 0.046 / 0.063 ms | |
| sparklines: records | 19,800, 1.2 MiB | the same | the same | 80,000 vertices, 356,400 indices, 2.3 MiB | 3,400 bands of 26,800 edges |
| built | 49 µs | 49 µs | 49 µs | 207 µs | |
| drawn on the CPU | 9.6 ms | 9.6 ms | 9.6 ms | | areas accumulated: 3.6 ms (11.8 at ×2) |
| GPU ×1 / ×2 | 0.041 / 0.039 ms | 0.051 / 0.048 ms | | 0.031 / 0.036 ms | 0.140 / 0.241 ms; unbanded 1.31 / 3.57 ms |
| node graph: records | 19,350, 1.2 MiB (27,267 at ×2) | the same | 3,088 quadratics, 193 KiB | 79,400 vertices, 348,300 indices, 2.2 MiB | |
| built | 116 µs (158 at ×2) | the same | 47 µs | 277 µs | |
| drawn on the CPU | 40.9 ms | 43.9 ms | 409.6 ms | | |
| GPU ×1 / ×2 | 0.069 / 0.172 ms | 0.084 / 0.226 ms | 0.304 / 1.063 ms | 0.100 / 0.243 ms | |
| trail: records | 999, 62 KiB | the same | the same | 4,000 vertices, 17,982 indices, 117 KiB | |
| built | 3.6 µs | 3.6 µs | 2.6 µs | 10.3 µs | |
| drawn on the CPU | 2.7 ms | 2.3 ms | 2.6 ms | | |
| GPU ×1 / ×2 | 0.004 / 0.010 ms | 0.005 / 0.012 ms | | 0.003 / 0.005 ms | |
| shapes between elements: records | 2,065, 129 KiB | the same | 150 lines and 306 quadratics, 29 KiB | 8,660 vertices, 37,170 indices, 247 KiB | 200 bands of 500 edges (arrowheads) |
| built | 11.5 µs | 11.5 µs | 5.0 µs | 28.9 µs | |
| drawn on the CPU | 6.4 ms | 7.1 ms | 43.6 ms | | arrowheads accumulated: 0.05 ms |
| GPU ×1 / ×2 | 0.011 / 0.026 ms | 0.014 / 0.032 ms | 0.038 / 0.110 ms | 0.017 / 0.037 ms | 0.001 / 0.002 ms |

The icons, by the two ways a fill can be drawn:

| Icons | ×1 | ×1.25 | ×1.5 | ×2 |
|---|---|---|---|---|
| 4 outlines accumulated on the CPU into masks | 6.2 µs, 24 × 24 | 7.9 µs, 30 × 30 | 9.8 µs, 36 × 36 | 14.1 µs, 48 × 48 |
| all 300, each accumulated, no cache | 462 µs | 590 µs | 739 µs | 1,059 µs |
| atlas bytes for the 4 | 2,304 | 3,600 | 5,184 | 9,216 |
| GPU: 300 drawn from the atlas | 0.004 ms | 0.005 ms | 0.007 ms | 0.012 ms |
| GPU: 300 drawn by winding in the shader, 3,150 quadratics | 0.045 ms | 0.057 ms | 0.082 ms | 0.133 ms |

On llvmpipe, the GPU a machine without one gets, the order holds but the
times are a hundred to three hundred times larger and noisy: the chart's
segments 14 ms and its triangles 12 to 18 ms; the sparklines' segments
1.8 ms and triangles 11 ms; their areas unbanded 75 ms and in bands 2.5
to 5.3 ms; the icons from the atlas 0.3 ms and by winding 2 to 4.6 ms.
Segments are as fast as triangles there and much faster where triangles
are many and thin.

## 3. Techniques (question 1)

### 3.1 What was read

| Technique | Read | What it needs of a backend | What it costs |
|---|---|---|---|
| Strokes and fills expanded into triangles on the CPU | Lyon (`lyon_tessellation`: the fill tessellator's sweep line, the stroke tessellator's joins and caps); Dear ImGui's `AddPolyline`, which adds a pixel's fringe for anti-aliasing; tiny-skia, which instead rasterizes on the CPU with Skia's supersampling scan converter | vertices and indices; anti-aliasing by MSAA (Lyon) or a fringe of faded vertices (ImGui) | 4 vertices a point and 18 indices a piece: 1.9 times the segments' bytes and 3.7 times their building; a fringe is not the area of the pixel, and a join's overlap blends twice |
| Analytic coverage per piece | zui's own rectangles (SPEC.md §13.6.4); Skia's analytic hairlines and its GPU operations for stroked rectangles and circles; Raph Levien and Arman Uguray, "GPU-friendly Stroke Expansion" (HPG 2024), on what a stroke's pieces must hold | a record per piece and its quad; nothing more | one record of 64 bytes a piece; the GPU's cost is the pixels each piece's band covers |
| Curves evaluated in the shader | Charles Loop and Jim Blinn, "Resolution Independent Curve Rendering using Programmable Graphics Hardware" (SIGGRAPH 2005); Eric Lengyel, "GPU-Centered Font Rendering Directly from Glyph Outlines" (JCGT 6(2), 2017, Slug); Inigo Quilez's distance to a quadratic Bézier | Loop and Blinn: a triangulation of each curve's hull, on the CPU, and MSAA or a derivative's estimate for anti-aliasing; Slug: a table of curves the fragment shader reads, and bands that bound how many it reads | Loop and Blinn fill exactly, but their edges are aliased without MSAA; a stroke's distance to a quadratic solves a cubic per pixel |
| Stencil, then cover | Yoshiyuki Kokojima et al., "Resolution Independent Rendering of Deformable Vector Objects using Graphics Hardware" (SIGGRAPH 2006 sketch); Mark Kilgard and Jeff Bolz, "GPU-accelerated Path Rendering" (SIGGRAPH Asia 2012, `NV_path_rendering`) | a stencil attachment, two passes a path, and MSAA for anti-aliasing | each path ends a batch twice; zui's targets have no stencil and are not multisampled (§13.6.1) |
| Signed distances | Chris Green, "Improved Alpha-Tested Magnification for Vector Textures and Special Effects" (SIGGRAPH 2007); Viktor Chlumský's multi-channel distance fields (`msdfgen`, 2015) | a distance texture made ahead of time | for drawing one outline at many sizes; zui draws at the device's own size, where a coverage mask is exact and smaller |
| Compute rasterizers in tiles | Vello (Linebender: binning, tiling and a prefix sum of each tile's winding in compute shaders, and its CPU and hybrid "sparse strips" work of 2025); Pathfinder (Patrick Walton: tiles made on the CPU and filled by fragment shaders in its D3D9 mode, all on the GPU in its D3D11 mode) | compute shaders and storage buffers: Vulkan, Direct3D 11, Metal and WebGPU, but not OpenGL 3.3, OpenGL ES 3.0 or WebGL 2, the baseline of `18-gpu` | the fastest for scenes of many thousands of large paths; for a UI's lines and small fills, the setup of its stages outweighs the drawing |

### 3.2 What was prototyped and found

- **Segments** draw a line as instanced quads, one per piece, each
  covering the band of its piece; the fragment takes the distance to the
  piece and the reference's `edgeCoverage` at it, with the normal of the
  nearest point, which is how the reference already covers a round
  corner. The prototype held its records to 64 bytes. GPU time follows
  the pixels covered: 0.065 ms for 32,000 pieces of the chart, 0.004 ms
  for the trail.
- **Joined segments** add the points before and after each piece to its
  record, and a pixel is drawn only by the piece nearest it, covered at
  the nearest distance of the three. A translucent line then blends once
  at each join, which plain capsules do not: they overlap at every join
  and darken it. It costs 20 to 30% more GPU time (0.082 against 0.065
  ms on the chart), and about the same on the CPU (11.6 against 13.4 ms
  on the chart, 43.9 against 40.9 ms on the node graph).
- **Quadratics** take a cubic in about 6 pieces instead of about 39, so
  their records are a sixth (193 KiB against 1.2 MiB for the node
  graph), but each pixel solves a cubic for the distance and the quad
  covers the hull's box: 4.4 times the GPU time at ×1 and 6 times at ×2,
  10 times on the CPU. Their coverage is the distance's, not the
  reference's exact area, and it needs `cbrt` and `acos`, whose results
  no shading language promises to match the CPU's.
- **Triangles** are the GPU's cheapest (0.046 ms for the chart), but
  they are 3.7 MiB a frame for the chart, built in 331 µs, a second
  pipeline with an index buffer beside the primitives, anti-aliased by a
  fringe that is not the pixel's area, and they contradict §13.6.1.
- **Fills by winding in the shader** loop over a fill's edges for every
  pixel. Over a whole sparkline's 102 edges that is 1.3 ms at ×1 and 3.6
  ms at ×2; cut into strips 8 pixels wide, each strip reading only the
  edges that cross it (with rays along the strip, as Slug chooses
  between horizontal and vertical bands), the same areas take 0.14 and
  0.24 ms, 9 to 15 times less.
- **Fills accumulated on the CPU** are `zui_truetype`'s rasterizer: each
  edge adds its signed area to the cells it crosses
  (`text/truetype/src/raster.zig:55`, `:112`), and a running sum along a
  row is the coverage, exact for lines. The four icon outlines take 6.2
  µs at ×1 and 14.1 µs at ×2; drawn from the atlas, 300 icons take 0.004
  ms of the GPU, a tenth of winding in the shader. A fill that changes
  every frame would upload its mask every frame: the 200 sparkline areas
  are 0.8 MiB of texels at ×1 and 3.3 MiB at ×2, and 3.6 to 11.8 ms of
  CPU.
- **Stencil, then cover; signed distances; compute** were read and not
  prototyped: each needs what §13.6.1 rules out or `18-gpu`'s baseline
  lacks, as the table says.

### 3.3 The costs at each scale

A segment's band grows with the scale, and the number of segments with
its square root: the node graph's cubics flatten to 19,350 pieces at ×1
and 27,267 at ×2 (×1.41), and its GPU time grows 2.5 times. A polyline's
pieces do not change with the scale, and the chart's GPU time grows only
1.2 times. Fills grow with their area: the icons by winding 3 times, the
banded areas 1.7 times. Every recommended technique stays under a
quarter of a millisecond of this GPU for each scene at ×2.

## 4. Primitives (question 2)

- **Lines and polylines** are the segment itself.
- **Quadratic and cubic Béziers** are flattened by the builder: Wang's
  formula gives the fewest pieces within the tolerance, ceil(sqrt(0.75 ·
  M / tolerance)) for a cubic, M the larger second difference of its
  control points, with the tolerance a quarter of a device pixel. A
  cubic of the node graph is about 39 pieces at ×1. Raph Levien's
  parabola-integral flattening ("Flattening quadratic Béziers", 2019)
  takes fewer pieces for the same error, and can replace Wang's formula
  later without changing a primitive.
- **Rational quadratics** (conics) draw exact circles, ellipses and arcs
  and are what Skia's `SkConic` is: an arc of up to 90° is one conic.
  The builder flattens a conic as it flattens a quadratic, from its
  weight. A path's arc is given as an arc and becomes conics in the
  core, so an application never writes a weight.
- **Polygons** are a closed polyline, filled.
- **Catmull-Rom, Hermite and uniform B-splines** are converted exactly
  to cubic Béziers, a span at a time (a Catmull-Rom span from P1 to P2
  has inner controls P1 + (P2 − P0)/6 and P2 − (P3 − P1)/6). That is a
  module's helpers on the public API, not new commands.
- **NURBS** split at their knots into rational Béziers (Böhm's knot
  insertion), and a rational cubic has no exact place in a segment's
  flattening that a conic and a cubic do not give. No view or design
  needs them, and they do not earn their place: none, unless the owner
  asks (§10).
- **Strokes.** Width; round joins, from the joined segments, with bevels
  and mitres left out until a design needs them (§10); caps butt, round
  or square, a flag in the first and last piece's record; dashes, split
  by the builder into pieces, an array of lengths and an offset in the
  path; a gradient along the stroke, a color at each end of each piece;
  and **trails**, a width and a color at each point, which the segment
  already holds at both ends.
- **Fills.** Non-zero and even-odd, both from the same winding count:
  the absolute value clamped to 1, or its distance from the nearest even
  number.

## 5. Data and memory (question 3)

- **In the frame, in columns.** A path is a command holding where its
  data starts and how long it is; the data is columns of the frame, each
  a pool fixed at `init` from `Limits`: `points`, a `[2]f32` a point;
  `verbs`, a byte a piece (move, line, quadratic, cubic, conic, close);
  a conic's weight in a column of `f32` only conics touch; and only for
  a path that declares them, a width and a color a point (a trail's).
  The chart is 32,000 points, 250 KiB of points and 31 KiB of verbs. A
  path whose data does not fit is left out whole and counted by the
  limit's name, as §17.2 says; one that fits is never cut.
- **In the scene, as primitives.** A segment is one primitive, so the
  builder's existing `primitives` capacity bounds them; a band is one
  too, and the edges bands read are a new table beside clips and
  transforms, fixed at `init` from `Capacities.edges`, 24 bytes an edge
  (a quadratic; a line's control at its middle). The sparklines' areas
  are 26,800 edges, 628 KiB.
- **What is kept between frames:** an outline's mask in the glyph atlas,
  found by a hash of its outline, its device size and its fill rule, as
  `text_store` keeps a text's glyphs. Flattening is not kept: it is 2 to
  5 ns a piece, cheaper than finding it.
- **More points than pixels.** The chart's 2,000 points cross 1,240
  pixels, too few to reduce: keeping each pixel column's first, lowest,
  highest and last point (M4: Uwe Jugel et al., "M4: A
  Visualization-Oriented Time Series Data Aggregation", VLDB 2014) kept
  all 32,000 in 52 µs. A series of 200,000 points over 1,240 pixels kept
  3,111 points in 408 µs, and draws the same pixels as all 200,000.
  Largest-triangle-three-buckets (Sveinn Steinarsson, 2013) keeps any
  count asked for, 1,240 in 341 µs, but changes the pixels. The view
  reduces, by M4, when a series has more than four points a pixel
  column, since only it knows its width; LTTB is a helper an application
  may call to keep fewer points than that.
- **Precision.** `f32` spacing is 128 at 1.76 × 10⁹ (a Unix time in
  seconds) and 131,072 at 1.76 × 10¹² (in milliseconds): a timestamp as
  a point is minutes off. Points are in the element's units, from its
  top left, so they are at most 16,384, where the spacing is 1/512 of a
  unit. A chart maps its domain to units in `f64` before it declares a
  point.

## 6. The API (question 4)

- **Inside an element's box, in its units.** A path is content of an
  element, as a text is: the element's layout sizes it, and the path is
  drawn in its content box, its points from its top left, so layout,
  clipping, transforms and stacking contexts hold for it as they do for
  every command. A path does not size its element.

- **Slices, and a builder.** `ui.path(points, style)` copies a slice of
  points into the frame with one copy, for a polyline or a polygon; a
  builder writes straight into the frame's columns, for curves and arcs:

  ```zig
  ui.open(.{ .id = .of("p95"), .semantics = .{ .role = .image, .label = "p95 latency" }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) } } });
  ui.path(history_points, .{ .stroke = .{ .width = 1.5, .color = line } });
  ui.close();

  var edge = ui.beginPath(.{ .stroke = .{ .width = 2, .color = wire, .cap = .round } });
  edge.moveTo(output);
  edge.cubicTo(.{ output[0] + reach, output[1] }, .{ input[0] - reach, input[1] }, input);
  edge.end();
  ```

  A trail gives a width and a color a point:
  `.stroke = .{ .widths = trail_widths, .colors = trail_colors }`.

- **Hit testing on a stroke.** `.hit = .stroke(4)` on an interactive
  element makes its hit region the stroke within 4 units, so an edge can
  be clicked. The core tests a pointer against each path's bounds first:
  3.9 µs a pointer for the 500 edges, whose bounds overlap a great deal,
  against 77 µs over every piece.

- **Semantics and the agent's outline.** A path has no role of its own;
  its element's semantics name it, as the views' `.image` role and label
  do today. An agent's outline (`29-agents`) says of a path its kind,
  stroke or fill, point count and bounds, never its points.

- **Its size on the wire:** 8 bytes a point and a byte a verb, beside
  the command; the chart's 32,000 points are 281 KiB, its reduced series
  no more than 16 × 4 × 1,240 points.

- **A renderer that draws no path** gets it lowered, as other optional
  commands are (§13.3): into rectangles along it, as the views draw
  today, and counted in `zui_draw`'s `lowered`. **The terminal** draws a
  stroke in braille: each cell is 2 × 4 dots, a piece is stepped across
  the dots, a cell takes the color of its last stroke; a fill shades the
  cells it covers wholly and dots the rest.

## 7. Shapes between elements (question 5)

**Worth building, resolved by the core at emission.** An anchor is an
element, a point on its box (a side and a fraction along it, a corner or
its centre) and an offset, or a point the element declares; a route is
straight, orthogonal or a curve, with an optional arrowhead. At emission
the core knows every element's rectangle, after scrolling and floating,
and its transform, so a shape costs a lookup of two rectangles and a few
points: 100 routes took 0.19 µs. A module on the public API would read
the last frame's rectangles, a frame late: while a view pans, a list
scrolls or a node is dragged, every edge would trail its ends by 16 ms
at 60 Hz, which is the defect such a feature exists to remove.

- **Across scrolling and clips,** the anchors' rectangles are where
  layout put them, visible or not, and the shape is clipped by its
  declaring element's clip.
- **Across transforms,** an anchor's point goes through its element's
  transform to the device, then through the declaring element's inverse
  into its units.
- **Floating elements and stacking contexts:** the shape is painted in
  its declaring element's stacking context, at its place in it. The
  other option, above the higher of its two anchors, is the owner's to
  choose (§10).
- **An anchor whose element is not in the frame** leaves the shape out,
  counted in the diagnostics.
- **`nodeGraph`** places its ports from its own data
  (`core/zui_widgets_views/zui_widgets_views.zig:1315`, which
  `core/zui_widgets_views/tests.zig:662` checks by computing a port's
  rim by hand), so it has no frame of lag today. On anchors, an edge
  would name its two ports, and a node whose content wraps would still
  meet its edges; it is simpler, but it is not what moves it to paths.
  `17-draw:14-views-on-paths` does not wait for anchors.

## 8. The recommendation

**The technique.** Strokes as joined segments, flattened by the scene
builder at a quarter of a device pixel. Fills as winding in the shader
over bands 8 pixels wide, reading the frame's edge table, and an outline
that does not change between frames accumulated into the glyph atlas by
the CPU's signed-area rasterizer and drawn as a glyph. The CPU reference
computes each the same way, with `edgeCoverage` for a segment's coverage
and the exact signed area for a band's winding.

**The primitives,** each 64 bytes (72 with `ExtendedColor`), in the same
array, batch and pipeline as today's:

| Kind | Holds |
|---|---|
| `segment` | `from`, `to`; a half width at each; a color at each; the point before `from` and the one after `to` on its line, or none; caps of its first and last piece |
| `fill` | a band's rectangle; the first edge and the count it reads from the frame's `edges`; the ray's direction; the fill rule; a color |

A glyph from an outline is today's `glyph`. The edge table is a buffer
of the frame, bound once, so it ends no batch.

**The API,** §6: `ui.path` with a slice, `ui.beginPath` for a builder,
the stroke's width or widths, colors, caps, dashes and the fill's rule,
`.hit = .stroke(reach)`, and anchors, §7, as an item of their own.

**The memory:** `Limits.max_path_points`, 65,536 by default (512 KiB),
the verbs a byte each beside them; `Capacities.edges`, 65,536 by default
(1.5 MiB); segments and bands in the existing primitives.

**The budgets** proposed for SPEC.md §20.2, in benchmarking mode, which
`17-draw:11-paths-in-spec` asks the owner to approve: the prototypes
measured here with Turbo Boost on, with room for the builder's lookups
of clips and transforms:

| Scenario | Budget |
|---|---|
| a segment | one primitive, 64 bytes; 72 with `ExtendedColor` |
| a chart of 16 series of 2,000 points: building primitives | < 150 µs |
| 500 node-graph edges: building primitives | < 250 µs |
| 200 sparklines with their areas: building primitives | < 150 µs |
| 300 icons of 4 outlines, warm atlas: building primitives | < 15 µs |
| a trail of 1,000 points: building primitives | < 10 µs |
| 100 shapes between elements: resolving anchors and building primitives | < 40 µs |
| each of the six scenes | one batch |

And, for `17-draw:13-gpu-paths` on this machine's RTX 2060 SUPER at a
scale of 2: the chart under 0.25 ms; the sparklines under 0.6 ms; the
node graph under 0.5 ms; the icons, the trail and the shapes between
elements each under 0.1 ms.

## 9. The roadmap

| Item | What it now does |
|---|---|
| `17-draw:11-paths-in-spec` | writes §8 into SPEC.md: the commands, the `segment` and `fill` primitives and the edge table, each coverage as code with its tolerance, the API, the limits and what happens past them, the budgets for the owner; settles §10's questions with the owner |
| `17-draw:12-reference-paths` | builds the core's path commands, the builder's flattening and bands, and the reference's coverage; adds the path rows to `zig build bench-vector` and holds them to their budgets; a scene of paths on the test card |
| `17-draw:13-gpu-paths` | the two kinds in the primitives' shaders, in every language, for every backend, against the reference; the GPU times of §8 |
| `17-draw:14-views-on-paths` | the views on paths, M4 reduction in `chart` and `sparkline`, the terminal's braille |
| `17-draw:15-outline-icons`, new | an outline drawn as a glyph from the atlas, by its hash; an icon with no icon font, which `17-draw:07-vocabulary` takes instead of waiting for `17-draw:13-gpu-paths` |
| `17-draw:16-anchored-shapes`, new | shapes between elements, resolved at emission, §7 |

## 10. What needs the owner

1. **Joins and caps.** Planned: round joins only, from the joined
   segments, and butt, round and square caps. The other option adds
   mitre and bevel joins, which a segment can hold by clipping its band
   at the bisector, at the cost of a seam where two clipped pieces meet.
2. **Anchored shapes' stacking context.** Planned: a shape between
   elements is resolved by the core at emission and painted in its
   declaring element's stacking context. The other option paints it
   above the higher of its two anchors.
3. **The curves zui takes.** Planned: lines, quadratic and cubic
   Béziers, conics and arcs, with Catmull-Rom, Hermite and B-splines
   converted by a module's helpers; no NURBS. The other option adds
   NURBS, split at their knots into rational cubics, which the builder
   would flatten.

## 11. Findings of a review

A review of this report on 2026-12-02, from the report, the items it
rewrote and the code at `c87c29d` (the prototypes were deleted, so their
code was not read), found these. None changes the technique; each is
taken by the item named.

**The mathematics,** for `17-draw:11-paths-in-spec`:

1. **"Nearest of three" does not blend once.** A piece draws a pixel
   when it is nearer than its two neighbours, a local test, so pieces
   two or more apart both draw a pixel where the distance along the line
   has two local minima: wherever a line zig-zags within a stroke's
   reach, and wherever it crosses itself. The chart's random walk, 1.6
   points a pixel column at a reach of 1.25 pixels, does both. A
   translucent dense line still blends twice at its spikes; §3.2's
   "blends once at each join" holds for gentle curves only.
2. **Ties between neighbours are not watertight.** A pixel equally near
   two neighbours is drawn by both or by neither, and the GPU and the
   reference break such ties differently (contracted multiply-adds,
   reassociation): a dark dot or a hole at a join. Owning a pixel by the
   side of the join's bisector its centre is on, computed from the
   join's three points in one stated order, gives both neighbours the
   same answer.
3. **The seam of a mitre or a bevel is avoidable.** It arises only when
   each clipped piece anti-aliases its own clip, and two partial
   coverages blended one over the other never sum to one. With a pixel
   owned outright at the bisector (2) and the owner computing the
   coverage of the whole join, there is no seam.
4. **One edge's coverage draws a thin stroke too heavy.**
   `edgeCoverage(d − w, n)`, w the half width, is the area inside one
   half-plane; a stroke narrower than a pixel crosses it with both
   sides. A straight strip's exact area is
   `edgeCoverage(d − w, n) − edgeCoverage(d + w, n)`. §3.2 does not say
   which the prototype took.
5. **A tapered piece is not a capsule of interpolated width.** A trail's
   piece from a width of 1 to 12 is an uneven capsule, whose outline is
   not at the interpolated half width from its centre line; its exact
   distance costs more a pixel than the trail's measured 0.005 ms
   reflects.
6. **Wang's formula does not bound rational curves.** §4 flattens a
   conic "from its weight", and the owner has since taken NURBS as
   rational cubics; each needs a bound of its own (Skia subdivides its
   conics by one), or the quarter-pixel tolerance fails at high weights.

**What was measured apart,** for `17-draw:12-reference-paths` and
`17-draw:13-gpu-paths`:

7. **The GPU's times are of five pipelines, not one.** §8 puts segments
   and bands in the primitives' one pipeline; a loop of varying length
   reading a texture raises that shader's register use, and with it
   every rectangle's and glyph's cost, and kinds mixed in one draw
   diverge. Neither was measured, and today's boxes were not timed on
   the GPU, so there is no baseline.
8. **The two columns of §1's table were not built alike.** Today's boxes
   are built by `SceneBuilder`, with its clip and transform lookups; the
   recommended rows by the prototypes, without them; both with Turbo
   Boost on.
9. **Three costs the budgets assume were not measured:** building the
   sparklines' 3,400 bands and 26,800 edges; finding an icon by a hash
   of its outline, which copies and hashes 300 icons' 9,450 points each
   frame, much of the proposed 15 µs; and `.hit = .stroke`, which needs
   the previous frame's points kept (another 512 KiB) and a flattening
   in the core that must match the builder's.

**Capacity and input,** for `17-draw:11-paths-in-spec` and
`17-draw:12-reference-paths`:

10. **Segments share `Capacities.primitives`, 65,536 by default, and
    curves' pieces grow with the scale.** The chart is 31,984 segments;
    the node graph 19,350 at ×1 and 27,267 at ×2. A frame of both passes
    59,000 at ×2 before its boxes and text, so an application that fits
    on one display loses shapes on a denser one, and which depends on
    declaration order. The bands' edges grow the same way, 26,800 to
    33,200.
11. **Degenerate and non-finite points.** A repeated point is a piece
    with no direction; a gap in a series is usually a NaN. Neither is
    said, and both reach the shaders.
12. **The records are full.** A segment's two points, two half widths,
    two neighbours and two `zui.Color`s are 56 bytes after the header:
    its caps, join, mitre limit and "no neighbour" fit only in the
    header's spare bits. An edge of 24 bytes is one and a half `RGBA32F`
    texels.

## Appendix: the measurements as printed

`zig build bench-vector` in `draw/`, today's boxes:

```text
scene, in boxes                scale   points commands   primitives      KiB   build min   build med     reference    init KiB
chart, 16 x 2000 points         1.00    32000     3840         3840    240.0      30.0us      30.1us       9.37 ms        9825
chart, 16 x 2000 points         1.25    32000     3840         3840    240.0      29.7us      29.8us      13.84 ms        9825
chart, 16 x 2000 points         1.50    32000     3840         3840    240.0      30.2us      30.3us      18.93 ms        9825
chart, 16 x 2000 points         2.00    32000     3840         3840    240.0      29.1us      29.2us      30.64 ms        9825
200 sparklines                  1.00    40400    25556        25494   1593.4     196.3us     196.6us      36.58 ms        9825
200 sparklines                  1.25    40400    25556        25508   1594.3     192.5us     192.9us      52.48 ms        9825
200 sparklines                  1.50    40400    25556        25542   1596.4     192.2us     192.6us      69.08 ms        9825
200 sparklines                  2.00    40400    25556        25527   1595.4     192.5us     192.7us     115.97 ms        9825
500 node-graph edges            1.00     2000    31995        31995   1999.7     240.0us     241.5us     126.14 ms        9825
500 node-graph edges            1.25     2000    31995        31995   1999.7     240.1us     240.5us     191.47 ms        9825
500 node-graph edges            1.50     2000    31995        31995   1999.7     240.2us     240.6us     264.76 ms        9825
500 node-graph edges            2.00     2000    31995        31995   1999.7     240.1us     240.7us     446.03 ms        9825
300 icons                       1.00     9450      300          300     18.8       7.0us       7.0us       1.91 ms        9825
300 icons                       1.25     9450      300          300     18.8       7.0us       7.0us       2.78 ms        9825
300 icons                       1.50     9450      300          300     18.8       7.0us       7.0us       3.81 ms        9825
300 icons                       2.00     9450      300          300     18.8       7.0us       7.0us       6.83 ms        9825
trail of 1000 points            1.00     1000      999          998     62.4       7.0us       7.0us       5.86 ms        9825
trail of 1000 points            1.25     1000      999          998     62.4       7.0us       7.0us       8.88 ms        9825
trail of 1000 points            1.50     1000      999          998     62.4       7.0us       7.0us      12.44 ms        9825
trail of 1000 points            2.00     1000      999          998     62.4       7.0us       7.0us      21.31 ms        9825
100 shapes between elements     1.00      700     3849         3849    240.6      30.7us      30.8us      52.28 ms        9825
100 shapes between elements     1.25      700     3849         3849    240.6      30.7us      30.8us      77.99 ms        9825
100 shapes between elements     1.50      700     3849         3849    240.6      30.7us      30.8us     111.95 ms        9825
100 shapes between elements     2.00      700     3849         3849    240.6      30.7us      30.8us     191.04 ms        9825
allocations after init: 0 in every scene
```

The CPU prototypes, `zig build bench-vector-research` in `draw/`
(deleted):

```text
== chart, 16 x 2000 points: 32000 points
  x1.00 segments drawn joined, each pixel once: 11.64 ms
  x1.00 segments: 31984 (1999.0 KiB) built 89.4 us, drawn 13.40 ms | lines+quadratics: 31984+0 (1999.0 KiB) built 92.2 us, drawn 13.14 ms | triangles: 128000 vertices 575712 indices (3748.9 KiB) built 330.9 us
  x1.25 segments drawn joined, each pixel once: 13.76 ms
  x1.25 segments: 31984 (1999.0 KiB) built 87.6 us, drawn 15.73 ms | lines+quadratics: 31984+0 (1999.0 KiB) built 88.6 us, drawn 15.97 ms | triangles: 128000 vertices 575712 indices (3748.9 KiB) built 329.3 us
  x1.50 segments drawn joined, each pixel once: 16.22 ms
  x1.50 segments: 31984 (1999.0 KiB) built 88.0 us, drawn 18.88 ms | lines+quadratics: 31984+0 (1999.0 KiB) built 88.5 us, drawn 18.59 ms | triangles: 128000 vertices 575712 indices (3748.9 KiB) built 330.2 us
  x2.00 segments drawn joined, each pixel once: 22.11 ms
  x2.00 segments: 31984 (1999.0 KiB) built 88.1 us, drawn 25.88 ms | lines+quadratics: 31984+0 (1999.0 KiB) built 88.7 us, drawn 25.71 ms | triangles: 128000 vertices 575712 indices (3748.9 KiB) built 330.2 us
  x1.00 reduction of 32000 points: per-column first, low, high, last keeps 32000 in 51.7 us; LTTB to 1240 a series keeps 19840 in 218.9 us
  x1.25 reduction of 32000 points: per-column first, low, high, last keeps 32000 in 55.8 us; LTTB to 1550 a series keeps 24800 in 254.1 us
  x1.50 reduction of 32000 points: per-column first, low, high, last keeps 32000 in 69.3 us; LTTB to 1860 a series keeps 29760 in 291.3 us
  x2.00 reduction of 32000 points: per-column first, low, high, last keeps 32000 in 53.9 us; LTTB to 2480 a series keeps 32000 in 7.7 us
  one series of 200000 points over 1240 pixels: per-column keeps 3111 in 407.7 us; LTTB keeps 1240 in 340.5 us

== 200 sparklines: 40400 points
  x1.00 segments drawn joined, each pixel once: 9.59 ms
  x1.00 segments: 19800 (1237.5 KiB) built 49.2 us, drawn 9.61 ms | lines+quadratics: 19800+0 (1237.5 KiB) built 49.0 us, drawn 9.63 ms | triangles: 80000 vertices 356400 indices (2329.7 KiB) built 207.0 us
        fills: 200 polygons accumulated on the CPU in 3.55 ms
  x1.25 segments drawn joined, each pixel once: 11.58 ms
  x1.25 segments: 19800 (1237.5 KiB) built 49.1 us, drawn 11.92 ms | lines+quadratics: 19800+0 (1237.5 KiB) built 49.2 us, drawn 11.85 ms | triangles: 80000 vertices 356400 indices (2329.7 KiB) built 207.2 us
        fills: 200 polygons accumulated on the CPU in 5.20 ms
  x1.50 segments drawn joined, each pixel once: 14.52 ms
  x1.50 segments: 19800 (1237.5 KiB) built 49.4 us, drawn 14.32 ms | lines+quadratics: 19800+0 (1237.5 KiB) built 49.3 us, drawn 14.35 ms | triangles: 80000 vertices 356400 indices (2329.7 KiB) built 207.2 us
        fills: 200 polygons accumulated on the CPU in 7.12 ms
  x2.00 segments drawn joined, each pixel once: 19.70 ms
  x2.00 segments: 19800 (1237.5 KiB) built 49.3 us, drawn 20.68 ms | lines+quadratics: 19800+0 (1237.5 KiB) built 49.2 us, drawn 20.54 ms | triangles: 80000 vertices 356400 indices (2329.7 KiB) built 206.9 us
        fills: 200 polygons accumulated on the CPU in 11.75 ms

== 500 node-graph edges: 2000 points
  x1.00 segments drawn joined, each pixel once: 43.92 ms
  x1.00 segments: 19350 (1209.4 KiB) built 115.7 us, drawn 40.85 ms | lines+quadratics: 0+3088 (193.0 KiB) built 47.0 us, drawn 409.63 ms | triangles: 79400 vertices 348300 indices (2291.0 KiB) built 276.8 us
  x1.25 segments drawn joined, each pixel once: 59.82 ms
  x1.25 segments: 21615 (1350.9 KiB) built 127.9 us, drawn 55.44 ms | lines+quadratics: 0+3328 (208.0 KiB) built 49.6 us, drawn 587.64 ms | triangles: 88460 vertices 389070 indices (2556.4 KiB) built 307.1 us
  x1.50 segments drawn joined, each pixel once: 77.43 ms
  x1.50 segments: 23645 (1477.8 KiB) built 138.4 us, drawn 71.65 ms | lines+quadratics: 0+3503 (218.9 KiB) built 52.0 us, drawn 810.73 ms | triangles: 96580 vertices 425610 indices (2794.3 KiB) built 334.6 us
  x2.00 segments drawn joined, each pixel once: 121.53 ms
  x2.00 segments: 27267 (1704.2 KiB) built 157.8 us, drawn 111.05 ms | lines+quadratics: 0+3856 (241.0 KiB) built 56.9 us, drawn 1311.46 ms | triangles: 111068 vertices 490806 indices (3218.8 KiB) built 384.0 us
  hit tests through each path's bounds first: 3884.1 ns each, 796 hits
  hit tests: 1000 points against 19350 segments in 76902.6 us (76902.6 ns each), 797 hits

== 300 icons: 9450 points
  x1.00 segments drawn joined, each pixel once: 0.00 ms
  x1.00 segments: 0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | lines+quadratics: 0+0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | triangles: 0 vertices 0 indices (0.0 KiB) built 0.0 us
        icons: 4 outlines of 42 quadratics into 24x24 masks in 6.2 us (2304 bytes of atlas); all 300 uncached 461.6 us
  x1.25 segments drawn joined, each pixel once: 0.00 ms
  x1.25 segments: 0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | lines+quadratics: 0+0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | triangles: 0 vertices 0 indices (0.0 KiB) built 0.0 us
        icons: 4 outlines of 42 quadratics into 30x30 masks in 7.9 us (3600 bytes of atlas); all 300 uncached 590.3 us
  x1.50 segments drawn joined, each pixel once: 0.00 ms
  x1.50 segments: 0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | lines+quadratics: 0+0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | triangles: 0 vertices 0 indices (0.0 KiB) built 0.0 us
        icons: 4 outlines of 42 quadratics into 36x36 masks in 9.8 us (5184 bytes of atlas); all 300 uncached 738.6 us
  x2.00 segments drawn joined, each pixel once: 0.00 ms
  x2.00 segments: 0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | lines+quadratics: 0+0 (0.0 KiB) built 0.0 us, drawn 0.00 ms | triangles: 0 vertices 0 indices (0.0 KiB) built 0.0 us
        icons: 4 outlines of 42 quadratics into 48x48 masks in 14.1 us (9216 bytes of atlas); all 300 uncached 1058.6 us

== trail of 1000 points: 1000 points
  x1.00 segments drawn joined, each pixel once: 2.28 ms
  x1.00 segments: 999 (62.4 KiB) built 3.6 us, drawn 2.66 ms | lines+quadratics: 999+0 (62.4 KiB) built 2.6 us, drawn 2.64 ms | triangles: 4000 vertices 17982 indices (117.1 KiB) built 10.3 us
  x1.25 segments drawn joined, each pixel once: 3.19 ms
  x1.25 segments: 999 (62.4 KiB) built 3.6 us, drawn 3.68 ms | lines+quadratics: 999+0 (62.4 KiB) built 2.6 us, drawn 3.69 ms | triangles: 4000 vertices 17982 indices (117.1 KiB) built 10.3 us
  x1.50 segments drawn joined, each pixel once: 4.23 ms
  x1.50 segments: 999 (62.4 KiB) built 3.6 us, drawn 5.07 ms | lines+quadratics: 999+0 (62.4 KiB) built 2.6 us, drawn 4.89 ms | triangles: 4000 vertices 17982 indices (117.1 KiB) built 10.3 us
  x2.00 segments drawn joined, each pixel once: 6.91 ms
  x2.00 segments: 999 (62.4 KiB) built 3.6 us, drawn 7.83 ms | lines+quadratics: 999+0 (62.4 KiB) built 2.6 us, drawn 7.87 ms | triangles: 4000 vertices 17982 indices (117.1 KiB) built 10.3 us

== 100 shapes between elements: 700 points
  x1.00 segments drawn joined, each pixel once: 7.10 ms
  x1.00 segments: 2065 (129.1 KiB) built 11.5 us, drawn 6.35 ms | lines+quadratics: 150+306 (28.5 KiB) built 5.0 us, drawn 43.62 ms | triangles: 8660 vertices 37170 indices (246.7 KiB) built 28.9 us
        fills: 100 polygons accumulated on the CPU in 0.05 ms
  x1.25 segments drawn joined, each pixel once: 9.38 ms
  x1.25 segments: 2288 (143.0 KiB) built 12.6 us, drawn 8.22 ms | lines+quadratics: 150+332 (30.1 KiB) built 5.3 us, drawn 63.37 ms | triangles: 9552 vertices 41184 indices (272.8 KiB) built 32.0 us
        fills: 100 polygons accumulated on the CPU in 0.07 ms
  x1.50 segments drawn joined, each pixel once: 12.39 ms
  x1.50 segments: 2490 (155.6 KiB) built 13.6 us, drawn 10.83 ms | lines+quadratics: 150+352 (31.4 KiB) built 5.6 us, drawn 85.76 ms | triangles: 10360 vertices 44820 indices (296.5 KiB) built 34.9 us
        fills: 100 polygons accumulated on the CPU in 0.10 ms
  x2.00 segments drawn joined, each pixel once: 19.91 ms
  x2.00 segments: 2847 (177.9 KiB) built 15.5 us, drawn 17.03 ms | lines+quadratics: 150+381 (33.2 KiB) built 6.0 us, drawn 138.26 ms | triangles: 11788 vertices 51246 indices (338.3 KiB) built 39.9 us
        fills: 100 polygons accumulated on the CPU in 0.14 ms
  anchors: 100 routes from element boxes in 0.19 us

f32 spacing at 1.76e9 (Unix seconds): 210.39247; at 1.76e12 (Unix ms): 210392.47; at 1e6: 0.11920929; at 16384: 0.001953125
```

The GPU prototypes, `zig build vector-gpu-prototype` in `gpu/gl/`
(deleted), on the RTX 2060 SUPER:

```text
renderer: NVIDIA GeForce RTX 2060 SUPER/PCIe/SSE2

== chart, 16 x 2000 points
  x1.00 | segments 31984: 0.065 ms, joined 0.082 ms | triangles 191904: 0.046 ms
  x1.25 | segments 31984: 0.068 ms, joined 0.084 ms | triangles 191904: 0.043 ms
  x1.50 | segments 31984: 0.072 ms, joined 0.089 ms | triangles 191904: 0.053 ms
  x2.00 | segments 31984: 0.080 ms, joined 0.099 ms | triangles 191904: 0.063 ms

== 200 sparklines
  x1.00 | segments 19800: 0.041 ms, joined 0.051 ms | triangles 118800: 0.031 ms | fills by winding in the shader, 200 of 20400 pieces: 1.314 ms | in bands of 8 pixels, 3400 bands of 26800 pieces: 0.140 ms
  x1.25 | segments 19800: 0.043 ms, joined 0.055 ms | triangles 118800: 0.034 ms | fills by winding in the shader, 200 of 20400 pieces: 1.962 ms | in bands of 8 pixels, 4200 bands of 28400 pieces: 0.178 ms
  x1.50 | segments 19800: 0.046 ms, joined 0.057 ms | triangles 118800: 0.040 ms | fills by winding in the shader, 200 of 20400 pieces: 2.042 ms | in bands of 8 pixels, 5000 bands of 30000 pieces: 0.166 ms
  x2.00 | segments 19800: 0.039 ms, joined 0.048 ms | triangles 118800: 0.036 ms | fills by winding in the shader, 200 of 20400 pieces: 3.572 ms | in bands of 8 pixels, 6600 bands of 33200 pieces: 0.241 ms

== 500 node-graph edges
  x1.00 | segments 19350: 0.069 ms, joined 0.084 ms | lines+quadratics 0+3088: 0.304 ms | triangles 116100: 0.100 ms
  x1.25 | segments 21615: 0.091 ms, joined 0.111 ms | lines+quadratics 0+3328: 0.436 ms | triangles 129690: 0.127 ms
  x1.50 | segments 23645: 0.116 ms, joined 0.142 ms | lines+quadratics 0+3503: 0.588 ms | triangles 141870: 0.154 ms
  x2.00 | segments 27267: 0.172 ms, joined 0.226 ms | lines+quadratics 0+3856: 1.063 ms | triangles 163602: 0.243 ms

== 300 icons
  x1.00 | fills by winding in the shader, 300 of 3150 pieces: 0.045 ms | from an atlas: 0.004 ms
  x1.25 | fills by winding in the shader, 300 of 3150 pieces: 0.057 ms | from an atlas: 0.005 ms
  x1.50 | fills by winding in the shader, 300 of 3150 pieces: 0.082 ms | from an atlas: 0.007 ms
  x2.00 | fills by winding in the shader, 300 of 3150 pieces: 0.133 ms | from an atlas: 0.012 ms

== trail of 1000 points
  x1.00 | segments 999: 0.004 ms, joined 0.005 ms | triangles 5994: 0.003 ms
  x1.25 | segments 999: 0.005 ms, joined 0.006 ms | triangles 5994: 0.003 ms
  x1.50 | segments 999: 0.006 ms, joined 0.008 ms | triangles 5994: 0.004 ms
  x2.00 | segments 999: 0.010 ms, joined 0.012 ms | triangles 5994: 0.005 ms

== 100 shapes between elements
  x1.00 | segments 2065: 0.011 ms, joined 0.014 ms | lines+quadratics 150+306: 0.038 ms | triangles 12390: 0.017 ms | fills by winding in the shader, 100 of 300 pieces: 0.001 ms | in bands of 8 pixels, 200 bands of 500 pieces: 0.001 ms
  x1.25 | segments 2288: 0.014 ms, joined 0.017 ms | lines+quadratics 150+332: 0.052 ms | triangles 13728: 0.022 ms | fills by winding in the shader, 100 of 300 pieces: 0.001 ms | in bands of 8 pixels, 200 bands of 500 pieces: 0.001 ms
  x1.50 | segments 2490: 0.018 ms, joined 0.022 ms | lines+quadratics 150+352: 0.070 ms | triangles 14940: 0.027 ms | fills by winding in the shader, 100 of 300 pieces: 0.002 ms | in bands of 8 pixels, 200 bands of 500 pieces: 0.001 ms
  x2.00 | segments 2847: 0.026 ms, joined 0.032 ms | lines+quadratics 150+381: 0.110 ms | triangles 17082: 0.037 ms | fills by winding in the shader, 100 of 300 pieces: 0.002 ms | in bands of 8 pixels, 200 bands of 500 pieces: 0.002 ms
```

The same on llvmpipe:

```text
renderer: llvmpipe (LLVM 23.1.3, 256 bits)

== chart, 16 x 2000 points
  x1.00 | segments 31984: 14.079 ms, joined 12.840 ms | triangles 191904: 17.942 ms
  x1.25 | segments 31984: 14.315 ms, joined 13.995 ms | triangles 191904: 17.708 ms
  x1.50 | segments 31984: 14.732 ms, joined 13.797 ms | triangles 191904: 11.872 ms
  x2.00 | segments 31984: 15.303 ms, joined 14.146 ms | triangles 191904: 12.713 ms

== 200 sparklines
  x1.00 | segments 19800: 1.760 ms, joined 2.206 ms | triangles 118800: 11.226 ms | fills by winding in the shader, 200 of 20400 pieces: 74.770 ms | in bands of 8 pixels, 3400 bands of 26800 pieces: 5.271 ms
  x1.25 | segments 19800: 1.768 ms, joined 1.854 ms | triangles 118800: 11.298 ms | fills by winding in the shader, 200 of 20400 pieces: 47.835 ms | in bands of 8 pixels, 4200 bands of 28400 pieces: 2.479 ms
  x1.50 | segments 19800: 1.660 ms, joined 2.181 ms | triangles 118800: 11.505 ms | fills by winding in the shader, 200 of 20400 pieces: 52.236 ms | in bands of 8 pixels, 5000 bands of 30000 pieces: 2.572 ms
  x2.00 | segments 19800: 1.950 ms, joined 1.882 ms | triangles 118800: 12.085 ms | fills by winding in the shader, 200 of 20400 pieces: 74.889 ms | in bands of 8 pixels, 6600 bands of 33200 pieces: 2.504 ms

== 500 node-graph edges
  x1.00 | segments 19350: 2.107 ms, joined 2.672 ms | lines+quadratics 0+3088: 4.671 ms | triangles 116100: 15.877 ms
  x1.25 | segments 21615: 3.371 ms, joined 17.333 ms | lines+quadratics 0+3328: 5.395 ms | triangles 129690: 16.487 ms
  x1.50 | segments 23645: 19.274 ms, joined 18.154 ms | lines+quadratics 0+3503: 2.503 ms | triangles 141870: 17.001 ms
  x2.00 | segments 27267: 20.993 ms, joined 19.880 ms | lines+quadratics 0+3856: 10.174 ms | triangles 163602: 20.670 ms

== 300 icons
  x1.00 | fills by winding in the shader, 300 of 3150 pieces: 3.510 ms | from an atlas: 0.308 ms
  x1.25 | fills by winding in the shader, 300 of 3150 pieces: 2.086 ms | from an atlas: 0.268 ms
  x1.50 | fills by winding in the shader, 300 of 3150 pieces: 3.909 ms | from an atlas: 0.548 ms
  x2.00 | fills by winding in the shader, 300 of 3150 pieces: 4.627 ms | from an atlas: 0.541 ms

== trail of 1000 points
  x1.00 | segments 999: 4.459 ms, joined 4.026 ms | triangles 5994: 0.822 ms
  x1.25 | segments 999: 1.272 ms, joined 1.649 ms | triangles 5994: 2.224 ms
  x1.50 | segments 999: 1.217 ms, joined 1.516 ms | triangles 5994: 0.656 ms
  x2.00 | segments 999: 2.548 ms, joined 0.759 ms | triangles 5994: 0.712 ms

== 100 shapes between elements
  x1.00 | segments 2065: 2.958 ms, joined 0.852 ms | lines+quadratics 150+306: 3.960 ms | triangles 12390: 1.163 ms | fills by winding in the shader, 100 of 300 pieces: 0.625 ms | in bands of 8 pixels, 200 bands of 500 pieces: 1.989 ms
  x1.25 | segments 2288: 1.055 ms, joined 1.332 ms | lines+quadratics 150+332: 2.604 ms | triangles 13728: 0.633 ms | fills by winding in the shader, 100 of 300 pieces: 0.586 ms | in bands of 8 pixels, 200 bands of 500 pieces: 0.712 ms
  x1.50 | segments 2490: 0.350 ms, joined 0.391 ms | lines+quadratics 150+352: 2.191 ms | triangles 14940: 0.414 ms | fills by winding in the shader, 100 of 300 pieces: 0.909 ms | in bands of 8 pixels, 200 bands of 500 pieces: 1.116 ms
  x2.00 | segments 2847: 0.452 ms, joined 0.256 ms | lines+quadratics 150+381: 2.688 ms | triangles 17082: 0.379 ms | fills by winding in the shader, 100 of 300 pieces: 1.348 ms | in bands of 8 pixels, 200 bands of 500 pieces: 2.013 ms
```
