## 10-reach:08-ring-edges-agree — WebGL and sokol agree on a ring's inner edge

**Grounding** (at the commit of `11-polish:19-default-design`'s slice
2). `hosts/web`'s `test-draw` compares each frame the page draws with
WebGL against `zui_sokol`'s, and fails on frame 60, Harbor X-ray, on
NVIDIA here: 26 pixels differ by more than 2, 2 of them matching no
pixel of the other image within 1, where 1 is allowed. All are on the
inner edge of the numbered dots' rings
(`apps/tour/src/screens/harbor.zig`, 18 units tall, a 2-unit border,
radius 9), four to a ring at its diagonals, where sokol draws the dot's
fill and WebGL the ring. Both renderers build the ring from the same
outlines (`renderers/webgl/src/draw_list.zig`, `strokeBorder`;
`renderers/sokol/src/renderer.zig`, `strokeBorder`), so the two GPU
paths rasterize a triangle edge through a pixel's center differently.
The parent commit passes only because the dots sat at other fractional
positions before slice 2 made the controls taller.

**Plan.** Find where the two disagree, whether the corner's segment
count, the outline's points or the rasterizer's rule for an edge through
a pixel's center, and make them agree without relaxing `check_draw`'s
tolerance: draw a border's inner outline from the same points in both,
or snap its vertices as both rasterize them alike.

**Done when.** `test-draw` passes here, and in CI, at the tour's current
layout and with the dots moved by a quarter unit each way.

**Spec.** §13.

**Status.** Done. The two renderers traced the same points, with the
same eight segments a corner; what disagreed was where the rasterizers
put them. The page draws in headless Chromium's SwiftShader, which snaps
a vertex to a sixteenth of a pixel, and the reference on a GPU, which
snaps to a 256th (NVIDIA here, llvmpipe in CI), so a corner's off-grid
point moved by up to a 32nd of a pixel in one and not the other. The
four failing pixels a ring had were 0.020 of a pixel inside the inner
outline at its exact points, where sokol drew the fill and SwiftShader's
moved edge took them into the ring. Both renderers now snap every
outline point to a sixteenth of a physical pixel (`SubpixelGrid`, from
the viewport and its rounded pixel size, in
`renderers/sokol/src/renderer.zig` beside a `Tracing` that carries it
with `corner_segments`, and the same in
`renderers/webgl/src/draw_list.zig`), so a fill, a ring and both its
edges are on points both rasterizers keep as they are. `test-draw`
passes here on NVIDIA, at the tour's layout and with the dots offset by
(+¼, +¼), (−¼, −¼), (+¼, −¼) and (−¼, +¼) units (an offset in
`harbor.zig` that was reverted), and against a reference drawn on
llvmpipe at all five, as CI's is. `renderers/webgl` tests in three modes
and `check`; `renderers/sokol` tests, `check` native, for
`wasm32-freestanding`, `x86_64-windows` and `-Dgl=true`, and
`conformance`; `hosts/web` tests in three modes and `check`; the native
tour's cycle (0 layer overflows, 0 glyph atlas overflows, diagnostics
ok); `test-all` and `check-all` pass. Only CI can confirm its own
container's run. Points under a transform are snapped before it, so a
turned or scaled outline is still off the grid.
