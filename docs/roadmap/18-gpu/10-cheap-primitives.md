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

**Plan.** A pixel inside a shape skips the coverage of its edges and
corners, in every dialect, the same pixels drawn; then, if that is not
enough, variants of the primitive program by kind, chosen for each run
of a batch. The HLSL and its DXBC follow on Windows if this item is
worked on Linux, its program drawing the same pixels meanwhile.

**Done when.**

- [ ] a tour frame at 1440 × 900 costs SwiftShader no more than
  `frame_drawer.mjs`'s did, measured on the parked slice
- [ ] every backend's test card and the renderer suite draw the same
  pixels as before, within tolerance of the reference
- [ ] `hosts/web`'s `test-host` passes five runs in five on the parked
  slice
- [ ] the HLSL and its DXBC match the other dialects

**Waits for** `18-gpu:02-shaders`.

**Spec.** §13.6.4, §16.4.

**Status.** Not started.
