## 17-draw:14-views-on-paths — The views drawn with paths

`zui_widgets_views` draws its lines, curves and areas as paths, not
boxes, and reduces a series of more points than pixels.

**Grounding** (at `ed96987`).

- **The boxes.** SPEC.md §19.2.2 (`SPEC.md:6057`); `lineArea`,
  `polyline` and `curve` in
  `core/zui_widgets_views/zui_widgets_views.zig:402`, `:1219` and
  `:1250`, with `most_line_columns` at `:1790` and `most_curve_segments`
  at `:1809`.
- **What the research measured**
  (`VECTOR-RESEARCH-2026-12-02-ed96987.md` §5): keeping each pixel
  column's first, lowest, highest and last point (M4) reduces a series
  of 200,000 points over 1,240 pixels to 3,111 in 408 µs and draws the
  same pixels; the chart's 2,000 points over 1,240 pixels are too few to
  reduce.
- **The node graph's ports** are placed from its own data
  (`core/zui_widgets_views/zui_widgets_views.zig:1315`), so its edges
  need no anchors to move to paths.
- **What paths do not promise** (the report's §11): a translucent line
  blends twice where it zig-zags within its stroke's reach, which a
  dense series does; a non-finite point ends a subpath.

**Plan.** `sparkline`, `chart`, `timeline` and `nodeGraph` declare
paths: a line as a stroked path, an area as a filled one, an edge as a
cubic. `chart` and `sparkline` reduce a series by M4 when it has more
than four points a pixel column, mapping its domain to units in `f64`;
LTTB is a helper an application may call. A gap in a series is a
non-finite value, ending the line there, and a line's color is opaque
unless its design asks otherwise. The terminal draws a stroke in braille
and shades a fill's cells.

**Done when.**

- [ ] no view draws a line or curve in boxes, and §19.2.2 says so
- [ ] the tour's Telemetry and Dashboard are compared before and after
  in screenshots, commands per frame and `bench-compare`, and `counts`
  grows by no more than CI's 2% or falls
- [ ] the terminal's dump of every screen cuts nothing short

**Waits for** `17-draw:13-gpu-paths`.

**Spec.** §19.2.2.

**Status.** Not started.
