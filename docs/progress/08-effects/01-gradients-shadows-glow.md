## 08-effects:01-gradients-shadows-glow — Gradients, shadows and glow

**Plan.** Gradients and shadows as optional commands, interpolated in
OKLab, declared by elements and lowered for renderers that do not draw
them. **Done when:** snapshot and lowering tests; the renderer suite's
reference scene declares both, and one renderer that declares the
commands passes the suite.

Elements declare `.effects = &zui.Effects{ .gradient, .shadow }`, a
pointer copied when declared; emission paints shadow, background,
gradient, culls a shadow by what it paints, and for a renderer that does
not declare them lowers a gradient to its OKLab middle and a shadow to
nothing, listing both in `Diagnostics.lowered`. `limits.max_effects`
(256) bounds their copies. The renderer suite's reference scene declares
both; its pixel renderer passes it drawing them and with them lowered,
and fails it interpolating in sRGB.

The sokol renderer (`c5b5de4`) declares both and passes the suite on
Linux, read back by `glReadPixels`: a gradient in bands at most 4 units
long, each vertex its OKLab `colorAt`, so sokol_gl's sRGB blend between
vertices stays within a step of it; a shadow as its box at the offset
grown by the spread, then six rings fading out to the blur. Its tour
shows them on a Light & Depth screen.

Against `c7810b7`, `counts` moves no scene by more than +0.77% (the
tooltip grids' `endFrame`) and no declaration at all; `bench-compare`,
turbo off, calls ten scenes faster (the documents view's declaration
−10.3%, the others −0.9% to −3.0%), none of the frame scenes slower, and
`init` +1.5% and the documents view's first frame +1.6% for the effects'
storage. One shadowed element makes the box tree's `endFrame` 3.1% more
instructions, the walk that looks for them.

Found on the way, each against the parent by `counts`: `Element.effects`
as a value made the interactive boxes' declaration 22% slower; a
`Style.effects` cost the static box tree's declaration 3.5%; one compare
added to the walk moved `endFrame` by up to 3.5%, and a second
instantiation of the walk stopped `emitText`, `floatingLayer` and
`sortLayers` being inlined, 4%; storage for every element made `init`
21% slower.

Not done: the raylib and terminal renderers still draw the lowered
forms.

**Spec.** §13.1, §13.3, §16.4.
