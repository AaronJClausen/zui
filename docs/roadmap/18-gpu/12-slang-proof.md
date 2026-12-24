## 18-gpu:12-slang-proof — Slang draws zui's main shader on every backend

One Slang source of the primitive pipeline replaces four hand-written
ones, at no cost in pixels or speed, before anything else is converted.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`)). Tried on 2026-12-24 with slangc
2026.18.2, dxc 1.10 and naga, compiling and validating only; nothing was
drawn:

- zui's HLSL for `primitive.vert`, `primitive.frag` and
  `blurred_backdrop.frag` compiles as Slang to SPIR-V that `spirv-val`
  accepts, HLSL, DXIL (through dxc, on Linux), MSL and WGSL, with
  warnings on `?:` over vectors, which wants `select`.
- Bindings need `[[vk::binding(slot, set)]]` beside `register`: without
  it textures and uniforms share a set and collide. With it a test
  material kept its numbers in HLSL, MSL and WGSL.
- Slang writes no GLSL ES and only Vulkan's GLSL. Its SPIR-V through
  naga gives GLSL ES 3.00 and GLSL 3.30 that `glslangValidator` accepts
  for both fragment stages, `primitive.frag` in about 5,500 lines. The
  vertex stage fails: Slang subtracts a base vertex, and naga writes
  `gl_BaseVertex`, which neither version has.
- naga refused the WGSL of the fragment stages ("input/output binding is
  not consistent") and, without explicit sets, of the vertex stage. In a
  browser it was not tried. Slang calls WGSL and Metal experimental.
- DXBC still needs fxc. Direct3D 12 takes DXIL, which was not tried on
  Windows, nor whether what dxc signs on Linux is accepted there.
- The narrow programs of `18-gpu:10-cheap-primitives` exist because a
  software rasterizer is slow on a wide one, so generated GLSL is
  measured there.

**Plan.** `primitive` in Slang, its variants from the same defines,
compiled by `zig build shaders` with slangc and naga at pinned versions,
the output committed, so that building zui still runs no shader tool.
Then each backend draws with it. A backend that cannot keeps its
hand-written source, which this item says, with why.

**Done when.**

- [ ] the test card and the renderer suite pass within today's
  tolerances with the Slang pipeline on Vulkan, OpenGL 3.3, OpenGL ES 3
  and WebGL 2 here, and on Direct3D 12 with DXIL on Windows
- [ ] its WGSL is accepted by naga and by Chromium, and its MSL by CI's
  Metal toolchain
- [ ] start-up, a tour frame's GPU time and a tour frame under
  SwiftShader are no slower than with the hand-written shaders, measured
  side by side
- [ ] the owner is told what passed, and `18-gpu:13-slang-shaders` is
  planned to it

**Waits for** nothing.

**Spec.** §13.6, §16.8.

**Status.** Not started.
