## 18-gpu:11-webgl1 — WebGL 1, the page's last resort

A page draws with the best the browser has: WebGPU, else WebGL 2, else
WebGL 1, with no change to the application.

**Grounding** (at `8c23062a`; asked for by the owner on 2026-12-24).
`18-gpu:07-webgpu` plans WebGPU first with WebGL 2 as its fallback, and
`zui_gpu.Gpu` already keeps the first backend of its list that starts,
so the order is that list. WebGL 1 is the new part, and lacks what the
page's shaders and executor are written on:

- **Shaders.** GLSL ES 3.00 only (`gpu/src/shader_sources.zig:22`). GLSL
  ES 1.00 has no `uint`, no `flat` varyings, no `texelFetch` or
  `textureSize`, no uniform blocks and no `gl_VertexID`. The primitive
  shaders use each of them (`gpu/src/shaders/primitive.vert.glsl`,
  `primitive_interface.glsl`, `draw_uniforms.glsl`).
- **Instances.** They need `ANGLE_instanced_arrays`, and their integer
  attributes must become floats.
- **The executor.** `gpu/webgl/web/webgl2_backend.mjs` calls
  `bindBufferRange`, `texStorage2D`, `createVertexArray` and
  `fenceSync`, which WebGL 1 has not, or only by extension.
- **Half-float targets** (wide backdrops, extended color) are an
  extension's, and may be missing.

Who it reaches: WebGL 2 has about 97% of page views (caniuse, read on
2026-12-24), so WebGL 1 adds at most the last 3%, and less, since some
of those have neither.

**Plan.** Slice 1, before any code: find which browsers and devices have
WebGL 1 and no WebGL 2, whether they run the WebAssembly the page needs,
and what the primitive pipeline costs there; put the count to the owner
if it is near nothing. Then a dialect of GLSL ES 1.00 and an executor of
its own beside WebGL 2's, both passing the GPU contract's suite. What
the device cannot do is lowered and reported in `Diagnostics`, and an
application's material without a source for it draws its fallback color.
The shaders follow open decision 7 (`17-draw:19-layers-and-shading`).

**Done when.**

- [ ] the page tries WebGPU, WebGL 2 and WebGL 1 in that order, and
  `gpu.report()` names the one that started
- [ ] with WebGL 2 and WebGPU off in Chromium, the test card's scenes
  draw through WebGL 1 and are compared with the reference
- [ ] a page that never falls back downloads none of WebGL 1's code

**Waits for** `18-gpu:07-webgpu`.

**Spec.** §16.4, §16.8.

**Status.** Not started.
