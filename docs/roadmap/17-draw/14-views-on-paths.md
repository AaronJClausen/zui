## 17-draw:14-views-on-paths — The views drawn with paths

`zui_widgets_views` draws its lines and curves as paths, not boxes.

**Grounding.** SPEC.md §19.2.2's boxes (`SPEC.md:4299`);
`core/zui_widgets_views/zui_widgets_views.zig:1213`, `:1754`, `:1773`.

**Plan.** `sparkline`, `chart`, `timeline` and `nodeGraph` declare
paths; a chart's series reduced as the research says; the terminal's
lowering of a line. If the research recommends shapes between elements,
`nodeGraph`'s edges take them, and that work is an item of its own.

**Done when.**

- [ ] no view draws a line or curve in boxes, and §19.2.2 says so
- [ ] the tour's Telemetry and Dashboard are compared before and after
  in screenshots, commands per frame and `bench-compare`, and `counts`
  grows by no more than CI's 2% or falls
- [ ] the terminal's dump of every screen cuts nothing short

**Waits for** `17-draw:13-gpu-paths`.

**Spec.** §19.2.2.

**Status.** Not started.
