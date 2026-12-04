## 17-draw:13-gpu-paths — Paths in every backend

Every GPU backend draws segments and bands, matching the reference.

**Grounding** (at `ed96987`, `VECTOR-RESEARCH-2026-12-02-ed96987.md`).

- **What the prototypes drew** on OpenGL 3.3 through `gpu/gl/`'s EGL
  loader, offscreen on the RTX 2060 SUPER: joined segments as instanced
  quads, the chart's 31,984 in 0.082 ms at a scale of 1 and 0.099 ms at
  2; fills by winding over bands, read from an `RGBA32F` texture by
  `texelFetch`, the sparklines' areas in 0.140 and 0.241 ms. Both are in
  the primitives' own pipeline, needing nothing OpenGL ES 3.0 and WebGL
  2 lack.
- **What each backend needs:** the edge table bound beside the
  primitives (a float texture on OpenGL and WebGL 2, a buffer on
  Direct3D, Vulkan, Metal and WebGPU), and a loop in the fragment
  shader.
- **Measured apart** (the report's §11): the prototypes drew each
  technique in a pipeline of its own, so what a band's loop does to the
  register use, and the time, of every rectangle and glyph in the one
  pipeline was not measured; nor were today's boxes on the GPU.

**Plan.** Today's boxes of the six scenes, and the test card's frames,
timed on the GPU first, as the baseline. The two kinds in the
primitives' shaders, in every language `18-gpu:02-shaders` writes, and
the edge table in each backend of Direct3D, OpenGL and WebGL 2; a
backend added later (`18-gpu:06-vulkan`, `18-gpu:07-webgpu`,
`14-macos:05-metal`) passes the same suite, so draws them too. With the
GPU renderer declaring `.path`, the test card gains its scene of paths,
`17-draw:12-reference-paths`' first box, approved from the reference.

**Done when.**

- [ ] each backend passes the renderer suite's scene of paths against
  the reference at its four scales
- [ ] the test card's frames, which hold no path, draw in the GPU time
  of the baseline; a growth is reported to the owner, with what a
  pipeline of its own for fills, ending a batch, would cost instead
- [ ] on this machine's RTX 2060 SUPER at a scale of 2, the chart draws
  in under 0.25 ms, the sparklines under 0.6 ms, the node graph under
  0.5 ms, and the icons, the trail and the shapes between elements each
  under 0.1 ms

**Waits for** `17-draw:12-reference-paths`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`, `18-gpu:05-webgl2`.

**Spec.** §13.6, §16.8.

**Status.** Not started.
