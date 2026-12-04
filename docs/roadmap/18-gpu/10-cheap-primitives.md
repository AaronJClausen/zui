## 18-gpu:10-cheap-primitives — Primitives cheap on a software rasterizer

The drawing stage's primitive program costs a software rasterizer what
it costs `frame_drawer.mjs`'s program did, so the page can draw through
`zui_gpu` in headless Chromium.

**Grounding** (at `23e5a4c`, found by `18-gpu:05-webgl2`'s slice 3,
parked on the branch `park/18-gpu-05-webgl2-slice-3`, `3a150a9`).

- **One program does every kind's work at every pixel.** With the page
  drawing through `zui_gpu_webgl.WebGl2` and `zui_gpu`'s GLSL ES
  (`gpu/src/shaders/primitive.frag.glsl`,
  `gpu/src/shaders/primitive_coverage.glsl`), a tour frame at 1440 × 900
  costs SwiftShader 250 to 575 ms of GPU work, the module's own 1 to 5
  ms; `hosts/web`'s `test-host` then sees fewer than 30 animation frames
  in 2 s and passed 2 of 5 runs.
- **What fixed it before.** `17-draw:05-renderers-on-draw` brought
  `frame_drawer.mjs` to about 47 ms a frame: a pixel inside a shape
  skips its edges' and corners' coverage, each batch drawn in runs of
  one variant of the program by kind, corners, border and transform, and
  a turn on a timer waiting for the GPU to finish the last frame (the
  parked slice keeps that wait as `canvasIsBehind`).
- **The shaders' variants exist.** `gpu/src/shader_sources.zig` writes
  each stage's text from `Defines`, `ZUI_<FIELD>` defined or not in
  GLSL, HLSL and MSL, a `bool` constant in WGSL.
- **DXBC is compiled only on Windows.** CI's `gpu-shaders-hlsl` fails
  when `zig build shaders-dxbc` changes the committed DXBC, and `fxc`
  does not run on Linux.

**Plan.** Variants of the primitive program by kind, corners, border and
transform, chosen for each run of a batch, in GLSL, GLSL ES, Vulkan's
SPIR-V and WGSL; Direct3D 12 and Metal keep the one program, which a GPU
runs without the untaken branches' cost.

**Done when.**

- [ ] a tour frame at 1440 × 900 costs SwiftShader no more than
  `frame_drawer.mjs`'s did, measured on the parked slice
- [ ] every backend's test card and the renderer suite draw the same
  pixels as before, within tolerance of the reference
- [ ] `hosts/web`'s `test-host` passes five runs in five on the parked
  slice

**Waits for** `18-gpu:02-shaders`.

**Spec.** §13.6.4, §16.4.

**Status.** In progress. A first slice, the interior skip, was built,
measured and dropped at the owner's choice on 2026-12-03 (`7388d8a`, not
landed): skipping the edges' and corners' coverage inside a shape, in
GLSL, WGSL and MSL, drew the same pixels, but SwiftShader runs every
branch at every pixel, so a tour frame at 1440 × 900 on the parked slice
went from 335 ms (234 to 438) to 331 ms (229 to 436) with text, and 291
ms to 283 ms without, medians of `test-draw`'s 13 frames. Measured on
the parked slice: a program that branches on a kind no primitive has and
fills every pixel with its first color costs 314 ms a frame, the fill
alone 19 ms; the solid rectangle's program alone about 100 ms, and with
no corners and no transform about 35 ms. So only variants of the program
reach `frame_drawer.mjs`'s 47 ms. `test-host` on the parked slice passed
five runs in five on an idle machine with and without the skip; its 2 in
5 came under the load of other builds. Next: variants by kind, corners,
border and transform for the backends that compile at run time and for
Vulkan and WGSL, Direct3D 12 and Metal keeping the one program.
