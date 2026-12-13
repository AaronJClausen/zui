## 16-defects:61-feature-tour-gpu — The feature tour shows the drawing stage and the GPU as they work

The feature tour lists the drawing stage and the GPU contract under
*Declared but not working yet*, though both now draw every frame.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `docs/feature-tour.md:4943` (`docs/feature-tour.html:3489`), section
  08, *Declared but not working yet*.
- Its `zui_draw` entry (`docs/feature-tour.html:3493`) says no window's
  renderer draws through the scene builder and no GPU backend executes
  its scenes; `renderers/gpu/` and the four backends do both.
- Its `zui_gpu` entry (`docs/feature-tour.md:4998`) lists working
  backends: OpenGL, OpenGL ES, Direct3D 12, Vulkan and WebGL 2, and the
  GPU renderer that draws through them.

**Plan.** Check each entry of section 08 that names `zui_draw`,
`zui_gpu` or a backend against the packages' READMEs. Move what works
into the tour's sections, each with an example in a consumer's own code,
and leave under section 08 only what is still declared and not built
(WebGPU, Metal, a producer in another process). Both files carry the
same content.

**Done when.**

- [ ] section 08 names nothing that draws today
- [ ] the drawing stage, the GPU contract and its backends each have an
  entry with an example in `docs/feature-tour.md` and
  `docs/feature-tour.html`

**Waits for** nothing.

**Spec.** none: the documents.

**Status.** Done 2026-12-13, folded into the documentation fix of that
day: `docs/feature-tour.md` and `docs/feature-tour.html` give
`zui_draw`, the `zui_gpu` contract, its backends and `zui_gpu_renderer`
entries of their own at the end of section 07, each checked against
`draw/README.md`, `gpu/README.md`, `renderers/gpu/README.md` and the
code (`draw/src/scene_builder.zig`, `gpu/src/gpu.zig`, each backend's
`zui_surfaces`, `renderers/gpu/src/root.zig` and `renderer.zig`);
section 08 keeps only paths on the GPU, streams from another process,
WebGPU and Metal, the model and journal nothing runs, the profiler's
later parts, multi-line text editing and the macOS, iOS and Android
hosts.
