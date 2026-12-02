## 17-draw:10-vector-research — Research: lines, curves, shapes and trails

Before zui draws a line, the research says how it should: which
techniques, which primitives, what API, what memory and what it costs,
each answered with prototypes measured on this machine, and whether
shapes anchored between elements are worth having.

**Grounding** (at `31c1edc`).

- **The commands draw no line or curve.** "The views draw theirs in
  boxes: a line of values as a column of boxes every 2 units, at most
  240 to a line, and a curve as boxes along short segments of it"
  (SPEC.md §19.2.2, `SPEC.md:4299`). `sparkline`, `chart`, `timeline`
  and `nodeGraph` do so
  (`core/zui_widgets_views/zui_widgets_views.zig:1213`,
  `most_line_columns` at `:1754`, `most_curve_segments` of 64 at
  `:1773`), which shows as stairs on a slope.
- **Paths are one bullet of `17-draw:07-vocabulary`'s Plan,** "filled
  and stroked paths, which the text rasterizer also fills", with no
  primitive, API or budget behind it.
- **What zui has to build on.** A primitive is one record of 64 bytes
  (§13.6.2), its coverage the exact area of a pixel cut by straight
  edges (§13.6.4). `zui_truetype`'s rasterizer flattens quadratic
  outlines and accumulates their area per cell on the CPU
  (`text/truetype/src/raster.zig:28`, `:55`, `:112`).
- **Edges between elements are placed by hand.** `nodeGraph` runs each
  edge from a port's rim, which it computes from the layout itself
  (`core/zui_widgets_views/tests.zig:662`).

**Plan.** A report, `VECTOR-RESEARCH-<date>-<commit>.md` at the
repository's root as the platform audit is, answering each question with
what was read, what was prototyped and what was measured. Prototypes are
throwaway, on `zui_draw`'s reference and on whatever GPU path exists
when the research is done.

1. **Techniques.** Expanding strokes and filling into triangles on the
   CPU (Lyon, tiny-skia); analytic coverage per segment, as zui's
   rectangles have, for lines, polylines and trails; curves evaluated in
   a shader (Loop and Blinn; Slug's bands); stencil, then cover; signed
   distances; and compute rasterizers in tiles (Vello, Pathfinder), with
   what each needs of a backend in `18-gpu`, and what each costs at 1,
   1.25, 1.5 and 2 times scale.
2. **Primitives.** Lines and polylines, quadratic, cubic and rational
   quadratic curves (exact circles, ellipses and arcs), polygons, and
   what reduces to them: Catmull-Rom, Hermite and B-splines, and NURBS,
   split into rational pieces at their knots, and whether NURBS earn
   their place. Strokes: width, joins, caps, dashes, a gradient along
   the stroke, and trails, whose width, color and alpha vary per point.
   Fills: even-odd and non-zero.
3. **Data and memory.** Points and segment kinds in columns, pools fixed
   at `init` from `Config`, a path that does not fit left out whole and
   counted (§17.2); what is kept between frames, such as an icon's
   flattened outline by its hash; how a chart of more points than pixels
   is reduced (per-column min and max, largest-triangle-three- buckets),
   and by whom; the precision of `f32` at a chart's extremes.
4. **The API.** How an application declares a path: inside an element's
   box, in its units, so layout, clipping, transforms and the stacking
   contexts hold; a builder, slices of points, or both; hit testing on a
   stroke, so an edge can be clicked; semantics and what an agent's
   outline says of a path; its size on the wire; its lowering for a
   renderer that draws none, and the terminal's cells (braille dots).
5. **Shapes between elements.** A shape anchored to elements rather than
   to coordinates: an anchor as an element, a point on its box or border
   (a side and a fraction along it, a corner, the centre) and an offset,
   snapping to points the element declares, routed straight,
   orthogonally or as a curve, for node graphs, diagrams, callouts and a
   tutorial's arrows. The questions: anchors resolved by the core at
   emission, once layout is known, or a module on the public API reading
   the last frame's rectangles, a frame late while anything moves; what
   happens across scrolling, clips, transforms, floating elements and
   stacking contexts, and which context paints it; whether `nodeGraph`
   is simpler on it. The research may conclude it is not worth building,
   and says why.
6. **The scenes measured,** added to `core/bench/bench.zig`: a chart of
   16 series of 2,000 points, a wall of 200 sparklines, 500 node-graph
   edges, 300 icons, a trail of 1,000 points, and 100 shapes between
   elements; each for building the primitives, their bytes, the memory
   fixed at `init`, and GPU time.

**Done when.**

- [ ] the report answers the six questions with its measurements, and
  recommends a technique, a set of primitives, an API and budgets
- [ ] `17-draw:11-paths-in-spec` to `17-draw:14-views-on-paths` are
  rewritten from it, items added or retired as it finds, and what needs
  the owner's choice is under *Open* in `docs/roadmap/decisions.md` and
  in SPEC.md §22

**Waits for** `17-draw:05-renderers-on-draw`.

**Spec.** §13.6, §17.2, §19.2.2, §20.2.

**Status.** Not started.
