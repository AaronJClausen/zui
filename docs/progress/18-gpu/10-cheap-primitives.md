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

- [x] a tour frame at 1440 × 900 costs SwiftShader no more than
  `frame_drawer.mjs`'s did, measured on the parked slice
- [x] every backend's test card and the renderer suite draw the same
  pixels as before, within tolerance of the reference
- [x] `hosts/web`'s `test-host` passes five runs in five on the parked
  slice

**Waits for** `18-gpu:02-shaders`.

**Spec.** §13.6.4, §16.4.

**Status.** Done, pending review. A first slice, the interior skip, was
built, measured and dropped at the owner's choice on 2026-12-03
(`7388d8a`, not landed): skipping the edges' and corners' coverage
inside a shape, in GLSL, WGSL and MSL, drew the same pixels, but
SwiftShader runs every branch at every pixel, so a tour frame at 1440 ×
900 on the parked slice went from 335 ms (234 to 438) to 331 ms (229 to
436\) with text, and 291 ms to 283 ms without, medians of `test-draw`'s
13 frames. Measured on the parked slice: a program that branches on a
kind no primitive has and fills every pixel with its first color costs
314 ms a frame, the fill alone 19 ms; the solid rectangle's program
alone about 100 ms, and with no corners and no transform about 35 ms. So
only variants of the program reach `frame_drawer.mjs`'s 47 ms.
`test-host` on the parked slice passed five runs in five on an idle
machine with and without the skip; its 2 in 5 came under the load of
other builds. Next: variants by kind, corners, border and transform for
the backends that compile at run time and for Vulkan and WGSL, Direct3D
12 and Metal keeping the one program.

Slice 2, the variants, is built, and the *Done when* is met; the item
waits for review before it moves to progress. Eleven narrow programs of
the primitive program (solid rectangles with or without rounded corners
and a border; gradients, images and shadows with or without rounded
corners; glyphs; all untransformed),
`zui_gpu.pipelines.primitiveVariant`, in GLSL, GLSL ES, SPIR-V and WGSL;
their HLSL and MSL are the one program's, which Direct3D 12 and Metal
draw every primitive with (`ARCHITECTURE.md` §7), and the committed DXBC
is unchanged. A backend whose device runs every branch at every pixel
says so in `Capabilities.prefers_narrow_programs`, which WebGL 2 sets;
`Gpu.start` makes the narrow programs only there, and the GPU renderer
draws each batch there in runs of one of them, in order, its runs' draws
reserved at `init`, a batch whose runs do not fit drawn on by the one
program and counted. On the parked slice (`70735b6`), each of
`test-draw`'s 13 tour frames at 1440 × 900 drawn again and read back,
Debug: with text a median of 335 ms (228 to 444) before and 45 ms (27 to
115\) after, without text 283 ms and 35 ms; `frame_drawer.mjs` took 47
ms. Draws a frame went from 2.3 to 91.4 with text (187 at most) and 40.2
without, as `frame_drawer.mjs` makes 91.9. `test-host` passed five runs
in five, `test-draw` and `test-site` passed. On an RTX 2060 SUPER the
test card makes 6 draws over its six scenes and costs 226 to 238 µs a
frame on Vulkan and OpenGL, as before; splitting there would have made
627 draws and cost OpenGL 436 µs and llvmpipe 1.39 ms instead of 1.04,
which is why it is kept to devices that prefer it. Runs merged into the
broader variant of their kind (rounded and bordered where any primitive
of the run is) made fewer draws, 77.2 with text and 12.0 without, but
cost more, 56 ms and 84 ms, so runs stay exact. Done.

**Changes.** The plan's first step, a pixel inside a shape skipping its
edges' and corners' coverage, was built and dropped: SwiftShader runs
every branch at every pixel, so it saved 1 to 3%. The variants are made
and drawn only on a device that sets
`Capabilities.prefers_narrow_programs`, WebGL 2 alone today, since
splitting batches into runs cost OpenGL 86% and llvmpipe a third more on
the test card, at the owner's choice of 2026-12-03.
