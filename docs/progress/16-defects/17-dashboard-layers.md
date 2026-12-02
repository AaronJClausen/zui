## 16-defects:17-dashboard-layers — The Dashboard draws within the sokol renderer's layers once its trends fill

**Grounding** (at `6ddb93f`). The sokol renderer starts a layer at each
clip after drawing and keeps 1,024. A sparkline draws a floating box for
every two units of its width, for its line and again for its shaded
area, so its layers grow with the window. Counted as the renderer starts
them, the Dashboard takes about 1,250 layers at 1440×900 and 1920×1080
after six simulated hours, from its KPI sparklines and charts. The
cycles leave too little time on the Dashboard to build that history, so
they print 0 overflows. Telemetry had the same fault, fixed in `6ddb93f`
with sparklines of a fixed width and a test that counts its layers
(`apps/tour/src/telemetry_tests.zig`).

**Plan.** Count the Dashboard's layers the same way after six hours at
1100×700 to 2560×1440. Then either draw its trends within a fixed number
of layers, or have the sparkline draw its line and area in fewer boxes.
The second is `zui_widgets_views`'s, and it helps every page.

**Done when.**

- [ ] a tour test holds the Dashboard to 512 layers after six simulated
  hours at every window size from 1100×700 to 2560×1440

**Waits for** nothing.

**Spec.** §13.6, §17.2.

**Status.** Done. Found on 2026-11-29 while fixing Telemetry's layers
for `11-polish:58-telemetry`. The Dashboard's test, "the Dashboard draws
in a few hundred layers at any window size once its trends have filled"
(`apps/tour/src/dashboard_tests.zig`), steps six simulated hours, until
each KPI's history holds its 36 samples, and counts layers with
`telemetry_tests.layersStartedAtClips`. Counted so, the Dashboard took
865 layers at 1100×700 and 1,248 at 1440×900, 1920×1080 and 2560×1440;
now it takes 45 at 1100×700 and 46 at the others, under the test's 512.
The 1,248 were the five KPI sparklines, each 83 boxes for its line and
83 for its area, and the tide chart's two lines of 191 boxes, every box
a floating element and so a clip. The fix is the sparkline's and the
chart's, so it helps every page: `zui_widgets_views` lays a line's
columns, an area's and a baseline's dashes out as boxes in flow inside
one floating row, which clips once, instead of a floating box each. The
look is the same, 2 units a column and at most 240, and a sparkline or
chart line is now at most two layers however wide (`tests.zig` counts a
sparkline's clips at widths 120 to 2000). The sparkline is in no counted
scenario of `core/bench/`. A column is now two elements, its column and
its box, where a floating box was one, so a full-width line takes up to
480 elements, which the tour's 16,384 holds.
