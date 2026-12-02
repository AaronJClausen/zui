## 08-effects:04-transforms — Transforms

**Plan.** Transforms applied when painting only; hit testing inverts
them. **Done when:** snapshot and lowering tests; the renderer suite's
reference scene declares it, and one renderer that declares the command
passes the suite; an interaction test clicks a rotated button.

`Effects.transform` (`zui.Transform`, its `affine(bounds)` and
`zui.Affine`) is emitted as `transform_begin` before the element's
shadow and `transform_end` after its subtree and clip, begun again on a
floating element's own layer, culled through the box around the clip in
the element's units, and lowered to the element as laid out, listed in
`Diagnostics.lowered` (`592e305`). Each transformed element enters a
space in the hit results, and every hit test goes through
`Results.hits`, which maps the pointer into the region's space and
checks the clip around each transform. `core/src/tests/transforms.zig`
clicks a rotated button where it is drawn and not where it was laid out,
and through nested transforms up to the clip around them.
`checkCommands` checks transforms and clips nest; snapshots write a
transform's fields. The renderer suite's reference scene turns a box of
two halves a quarter, and its pixel renderer passes drawing it and with
it lowered, and fails turning it the wrong way; the raylib and terminal
renderers pass it lowered.

The sokol renderer (`f153f57`) declares it and passes the suite on
Linux, read back by `glReadPixels`. Each `transform_begin` composes its
affine with those around it and loads the result as sokol_gl's modelview
matrix, which sokol_gl bakes into each draw, so it holds across the
layers paint order needs. sokol's built-in bitmap text has no matrix, so
bitmap text inside a transform is drawn as sokol_gl quads from a texture
of its own font bits. A clip inside a transform is scissored to the box
around it in the window, and a backdrop blur inside one blurs that box
and samples each vertex where it is drawn. Its tour gains a Transforms
screen: a card turned, moved and scaled from sliders and pressed where
it is drawn, turned tiles, clock hands turned about their foot, and
sokol's six built-in bitmap fonts turned.

Measured: against `cceecfa`, `counts` moved no declaration and every
`endFrame` by −0.04% to −0.39%; `bench-compare`, turbo off, called no
frame scene slower and `init` 2.9% slower (+1.0% to +6.6%), `Effects`
having grown 32 bytes for each of its 256 copies a frame. The sokol
renderer's Transforms screen held 144 fps at 144 Hz on Linux, its "sokol
submit" reading 2.8 ms in one sample; the GPU's cost is not timed.

Not done: a pan or wheel over a transformed scroll container moves it
along the window's axes, and `Drag` and the pointer events report window
units; SPEC.md does not yet say which units they take inside a
transform. The sokol renderer cuts a clip inside a turned transform to
the box around it, since a scissor is upright; a stencil would cut it
exactly. The raylib and terminal renderers draw the element as laid out.

**Spec.** §13.1, §13.3, §16.4.
