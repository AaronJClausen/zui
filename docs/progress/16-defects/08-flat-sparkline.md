## 16-defects:08-flat-sparkline — A flat sparkline above about 8 draws NaN geometry

A sparkline of a series that does not change draws a level line at any
value.

**Grounding** (at `56ece10`). `zui_widgets_views` widens a flat series'
span by `flat_span`, 1e-6
(`core/zui_widgets_views/zui_widgets_views.zig:364` to `:366`, `:1740`).
In f32, 1e-6 is lost beside a value above about 8, so a series such as
{50, 50} keeps a span of zero, scales by its inverse and makes NaN
geometry, which the frame's safety sweep panics on. The tour's Dashboard
and Vessels avoid it with `.baseline = 0`
(`apps/tour/src/screens/dashboard.zig:518`,
`apps/tour/src/screens/vessels.zig:866`). Found by
`11-polish:57-operations-pages`.

**Plan.** Widen a flat span relative to its magnitude, or draw a flat
series as a level line at its value without dividing by the span; check
the other uses of `flat_span` (`:479`, `:798`, `:1371`) for the same
loss.

**Done when.**

- [x] a test draws sparklines of flat series at 0, 50, 1e6 and -1e6,
  with and without a baseline, and every frame sweeps clean
- [x] the tour's `.baseline = 0` workarounds can be removed without a
  failure

**Waits for** nothing.

**Spec.** §17.2, §19.2.2.

**Status.** Done. A flat scale no longer divides by its span: `Scale.y`
puts every value of a scale whose span is not positive at mid-height, so
the sparkline drops its widening by `flat_span`, and a flat series draws
a level line at any magnitude: mid-height alone or beside a baseline at
its value, at the top or bottom beside a baseline below or above it. The
other uses of `flat_span` lose nothing: the chart's range always holds
0, so it is flat only at 0, and the timeline's ticks and `niceStep` use
it as a share in f64. A test draws flat series at 0, 50, 1e6 and -1e6,
with no baseline and with one at 0 or at the value; each frame sweeps
clean, every command's bounds are finite and the line sits where it
should; without the fix it crashes. With the tour's two `.baseline = 0`
workarounds removed, the tour's 108 tests pass; their removal lands with
the tour's own work. Core's `zig build test` passes in Debug,
ReleaseSafe, ReleaseFast and on x86-linux, and `check` on
wasm32-freestanding.
