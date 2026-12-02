## 08-effects:02-backdrop-blur — Backdrop blur

**Plan.** Backdrop blur of zui's own content, lowered to a tint. **Done
when:** snapshot and lowering tests; the renderer suite's reference
scene declares it, and one renderer that declares the command passes the
suite.

`Effects.backdrop_blur` (`zui.BackdropBlur`, a radius as CSS's standard
deviation and one tint) is emitted over the shadow and under the
background, in the decoration's corners, culled with its element, and
lowered to a rectangle in its tint, listed in `Diagnostics.lowered`
(`43e3d8f`). The renderer suite's viewport is 320 by 192 for a third
row: a blur floating over eight stripes, which a declared blur averages
under its tint and a lowered one tints stripe by stripe; its pixel
renderer passes both ways, box-averaging, and fails tinting without
blurring. The raylib and terminal renderers pass it lowered.

The sokol renderer (`d738cdc`) declares it and passes the suite on
Windows, read back by `glReadPixels`, and fails it drawing only the
tint. A frame with a blur is drawn into an offscreen target made like
the swapchain, so sokol_gl's pipelines and those of sokol's built-in
bitmap text draw into it unchanged, and copied to the swapchain at the
end; at each blur the scene's pass ends, a Gaussian runs along x then y
into two RGBA16F targets, its neighbouring pixels paired into one
filtered sample and the element's edge pixels repeated, and the pass
resumes with the result inside the rounded outline and the tint over it.
sokol_gl's vertex colors are 8-bit, so each weight is drawn as a coarse
part and a remainder scaled by a pipeline's fixed blend color of 1/255,
which sums the widest blur's weights to one within a quarter of a color
step. A frame without a blur is drawn as before. Its tour shows a
frosted pane drifting over the Light & Depth card, and on D3D11 the
title under it blurs in place, not mirrored.

Measured: the core's `counts` were unchanged in every scene, and
`bench-compare`, turbo off, called the box trees' `endFrame` 0.8% to
1.3% slower in the same instructions and simulated misses, `Effects`
having grown 12 bytes; moving the effects' storage last instead made
declaration 1% to 5% slower in most scenes, so it stays where
`08-effects:01-gradients-shadows-glow` put it. In the sokol renderer,
one D3D11 sample of the Light & Depth screen at 144 Hz reads "sokol
submit" 5.7 ms against 3.9 ms before, both holding 141 to 144 fps; the
GPU's cost is not timed.

Found on the way: an element whose decoration has a corner radius but no
background or border keeps no decoration (`core/src/context.zig:1223`,
`drawnDecoration`), so its effects are drawn square. Both the tour's
gradient card (`08-effects:01-gradients-shadows-glow`) and its frosted
pane show it; it is in ARCHITECTURE.md §7, and
`08-effects:03-corners-of-undrawn-decoration` fixes it.

Not done: the raylib and terminal renderers draw the tint alone. The
sokol renderer stops a blur's standard deviation at about 42 physical
pixels (129 taps per axis) and a frame at 16 blurs, drawing the rest as
their tint and counting them in `Renderer.backdrop_blurs.lowered`;
downsampling would lift the first.

**Spec.** §13.1, §13.3, §16.4.
