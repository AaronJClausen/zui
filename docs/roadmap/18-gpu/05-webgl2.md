## 18-gpu:05-webgl2 — WebGL 2

The page executes the same primitives with the same shaders as OpenGL
ES.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-03: The drawing code exists three times** — at `6c8fd8e` no
  longer. `renderers/webgl/src/draw_list.zig` and
  `renderers/webgl/src/backdrop_blur.zig` are gone, and so is
  `renderers/raylib/`: the page draws a `zui_draw` scene, and
  `renderers/webgl/src/` holds only `renderer.zig`, `conformance.zig`,
  `root.zig` and its test runner. What remains copied is the page's own
  GLSL, `renderers/webgl/web/frame_drawer.mjs:26-500`, a second drawing
  of the primitives beside `zui_gpu`'s shaders.
- **F-26: The web path.** The host needs cross-origin isolation and
  throws without it (`hosts/web/web/host_page.mjs:30`), though its
  workers take turns one at a time (`hosts/web/src/stepped_io.zig:128`);
  there is no single-threaded build. Every `keydown` on the canvas is
  cancelled (`hosts/web/web/input_recorder.mjs:136`), which traps Tab
  and the browser's shortcuts. Two ways of running exist, a thin client
  over `zui_wire` and the host in a worker, and only the second is
  published (`hosts/web/build.zig:259`). The client is fixed to one
  context's shape (`hosts/web/src/browser.zig:9`), the package exports
  no module (`hosts/web/build.zig:160`), and the drawer's constants are
  copied by hand between Zig and JavaScript
  (`renderers/webgl/web/frame_drawer.mjs:1`). There is no URL, history,
  file dialog or fullscreen, and text entry on a phone is unproven. At
  `6c8fd8e` the isolation (`host_page.mjs:30`), the cancelled `keydown`
  (`input_recorder.mjs:135-136`), the workers' turns
  (`stepped_io.zig:128`) and the drawer's hand-copied constants
  (`frame_drawer.mjs:1-19`) still hold.

**Plan.** The page's JavaScript becomes a thin executor of batches. The
layout of every record it reads is generated from Zig, not copied by
hand. It draws images. It takes in `11-polish:44-test-card-on-the-web`,
retired into it: the test card's scenes are among what the page draws
and is compared on. WebGL 2 shares nothing between contexts, so a
content stream on the page takes `pixels_copied` from a worker's
`ArrayBuffer`, `SharedArrayBuffer` or `ImageBitmap`, or a layer the host
places over the canvas (SPEC.md §16.9.6), and declares no `zui_sharing`.

**Done when.**

- [x] the page's drawer passes
  `17-draw:04-conformance-on-the-reference`'s suite in a browser
- [x] no constant is written twice, in Zig and in JavaScript
- [x] an image declared in a frame is drawn on the page
- [x] the test card's scenes are drawn on the page and compared with the
  reference's, a failing pixel named by the card's region that holds it,
  as `11-polish:44-test-card-on-the-web` planned
- [x] `test-demo` declares the test card's scenes in the worker and
  checks each against the scene the native build lays out, frame for
  frame

**Waits for** `18-gpu:04-opengl`.

**Spec.** §16.4, §20.1; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Done, in five slices. Slice 1: `gpu/webgl/`
(`zui_gpu_webgl`) holds `WebGl2`, the backend for WebAssembly in a page.
Its Zig keeps the contract's tables, capacities, staging and lost
device, and packs each execute into pass and draw records reserved at
`zuiStart`; its executor, `web/webgl2_backend.mjs`, runs them on a
context of its own on an `OffscreenCanvas`, compiling each pipeline from
its `glsl_es` code, and reads every record's layout, status, enumeration
and WebGL name from `webgl2_layout.mjs`, which `tools/write_layout.zig`
writes from the Zig at build time, so no constant is written twice.
`hosts/web`'s `test-gpu` runs its browser suite in headless Chromium
(SwiftShader), 6 tests in about 2 s: `expectGpuConforms` with the
primitive pipeline into `rgba8_unorm` and, extended color, into
`rgba16_float`; `zui_gpu.Gpu` starting `.webgl2` with the drawing
stage's pipelines and the sheen material; every pipeline made from GLSL
ES; a broken stage refused with its log; a `.web` canvas refused with
`SurfaceUnsupported` and an `offscreen` swapchain drawn and read; and
the present pass copying SDR exactly and decoding into scRGB. Off
WebAssembly `zuiStart` returns `DriverMissing`. Slice 2 is done: a
`.web` canvas's swapchain. The executor keeps a registry of canvases,
`registerCanvas(id, canvas)` and `unregisterCanvas(id)` exported from
`webgl2_backend.mjs`, which the web host's worker calls with the
`OffscreenCanvas` the page transfers to it, by the id its `.web` surface
carries. WebGL 2 shares nothing between contexts and draws a canvas only
from the context made on it, so the backend keeps one context and makes
it on the canvas `StartOptions.surface` names, as SPEC.md §16.8's table
has it ("the canvas's context", "the canvas"), and as OpenGL starts on
its window's display: every texture, buffer and pipeline lives in the
canvas's context, and a frame is drawn into its drawing buffer with no
copy, where a second context fed by a copy would cost a read-back or an
`ImageBitmap` a frame. A start for a canvas not registered, or held by
another backend, makes a context of its own, and a swapchain for a
canvas other than the one it started on is refused with
`SurfaceUnsupported` and its reason, as are `scrgb_fp16` and a second
swapchain on the canvas. The canvas's context is opaque, as a window is
presented, and is not lost at `zuiStop`, since the canvas hands the same
context to the next start. `zuiResizeSwapchain` sizes the drawing
buffer, refusing a size the browser does not draw at; `zuiPresent`
flushes, and the browser shows the frame when the task that drew it
returns (an `OffscreenCanvas` in a worker commits then and clears its
drawing buffer), so a frame is drawn and presented in one task;
`readSwapchain` reads the drawing buffer before then, rows from the top.
The canvas's rows count up from the bottom, as `renderers/gpu` already
says for `.webgl2` (`windowRowsCountUp`), so the backend flips scissors
there; a lost context loses the device. `zui_surfaces` is `offscreen`
and `web`. `test-gpu` now runs 9 tests in about 2.5 s, the page
registering each canvas as the web host does, a canvas element's control
transferred to an `OffscreenCanvas`: the conformance suite again on a
registered canvas's swapchain (starting on it twice); a canvas drawn by
the present pipeline scissored to its top three rows, read back exactly
at every pixel, a second swapchain on it refused, resized to 4 × 2 and
presented twice; a canvas whose context is lost (`WEBGL_lose_context`)
answering `DeviceLost` on present and execute; and a canvas the backend
did not start on and an unregistered one refused with their reasons.
Slice 3 is done, on `18-gpu:10-cheap-primitives`: the page is drawn by
`zui_gpu`'s GLSL ES pipelines. `zui_webgl.Renderer` is the GPU renderer
on `WebGl2` alone
(`RendererWith(.{ .backends = &.{zui_gpu_webgl.WebGl2} })`, whose
`.materials` hand an application's materials to the backend), presenting
`.web` windows; `renderers/webgl/web/frame_drawer.mjs`, its GLSL,
`RendererOn(Page)`, the package's own conformance harness and its
compile-error case are gone, and the pages copy `webgl2_backend.mjs` and
`webgl2_layout.mjs` instead. The page, or the worker the canvas went to,
registers the canvas before the renderer starts; the client starts its
renderer at `zuiWebAttachCanvas(id)`, and a check that draws nothing
gives it imports that throw. A lost context drops the frames submitted
while it is lost, and the surface given back restarts the backend on the
canvas through the GPU renderer's new `restartBackend(surface)`, which
stops and starts the `Gpu` alone and keeps the scene's memory, passes,
draws and uniforms `init` reserved, as a test on a recording backend
checks; `test-host` sees Settings come back with 0.01% of it different.
The executor keeps the canvas's drawing buffer, so a check reads it back
after the task that drew it, deletes nothing of a lost context, reads
shared memory, and answers `canvasIsBehind(id)` from the last frame's
fence, which the worker's timer waits on. Over `test-draw`'s 13 tour
frames at 1440 × 900 the largest difference from the CPU reference is 1
level at a glyph and 0 at every other kind; with text, 91.4 draws a
frame on average and 187 at most, the batches drawn in runs of the
narrow programs, and 2,175,516 bytes written a frame on average, most of
it the glyph atlas; without text, 40.2 draws and 177,298 bytes. Slice 4
is done: images, the pattern material and the blur on the page.
`zui_webgl.Renderer` forwards `makeImage`, `updateImage` and
`destroyImage`, and `test-draw` draws a third canvas, a frame of a 4 × 4
image at its size, eightfold and stretched, tinted and rounded
(`hosts/web/src/image_frame.zig`), through a check's build of the client
(`browser_draw_check.zig`), against the CPU reference's drawing of it.
`zui_gpu.pipelines.patternMaterial` draws the sokol renderer's patterns
(`solid`, `sheen`, `aurora`) through the material hook, written in GLSL,
GLSL ES, HLSL, WGSL and MSL, its SPIR-V committed, and
`zui_gpu.Material.PatternMaterial` packs its two colors two channels to
a parameter; `zui_webgl.Renderer` and `zui_gpu_renderer.Default` list it
as their first material, and the tour's kit offers it
(`Kit.materialOfPattern`), so the Harbour map's satellite sea is drawn
through it on the page and natively; `renderers/gpu`'s `conformance`
checks its solid and aurora pixels on Direct3D 12, Vulkan, OpenGL and
OpenGL ES. Its DXBC, `material_pattern.frag.dxbc`, was compiled by
`zig build shaders-dxbc` with `fxc` 10.1 of Windows SDK 10.0.26100 and
its stage joined `Variant.all`, so `awaiting_dxbc` is gone and Direct3D
12 draws the pattern material instead of its fallback; the other eleven
DXBC files came out byte for byte as committed. On the RTX 2060 SUPER
and with `ZUI_DIRECT3D12_ADAPTER=warp`, `renderers/gpu`'s pattern
material check passes with no lowered material, and `gpu/direct3d`'s
`test` makes every pipeline from DXBC. The scene builder records a blur
batch's radius in pixels (`Batch.backdrop_blur_radius`), and
`zui_draw.reference.drawSceneBlurringBackdrops` blurs what lies beneath
a tint as the GPU renderer does, along rows into half floats and then
along columns, so `test-draw` no longer leaves the blur's region out.
Over the 13 tour frames the largest difference is still 1 level at a
glyph and 0 at every other kind, the Harbour map's blur (radius 12)
among them; with text, 91.8 draws a frame on average and 187 at most and
2,175,620 bytes on average (2,240,848 at most); without text, 40.5 draws
and 177,318 bytes, the rise the Harbour map's *Map* control the kit now
offers. The image frame differs by 1 level at most at an image and 0 at
an interior, in 4 draws and 2,097,984 bytes. `test-gpu`, `test-demo`,
`test-input`, `test-draw` and `test-site` pass, and `test-host` passed 5
of 5 runs, each forced, on an idle machine.

Slice 5 is done: the test card on the page. `test-draw` draws its six
scenes on a fourth canvas, declared by the check's build of the client
through the card's headless harness (`browser_draw_check.zig`), and
compares each with the CPU reference's drawing of it; the reference file
carries each region's id and rectangle from the card's own layout,
smallest first, and the value that marks a pixel not drawn, which Zig
and JavaScript had both written, the last such constant found on the
drawing path. The largest difference is 1 level, at a glyph and at a
rectangle's interior, and 0 at every other kind, in 105.5 draws a scene
on average and 112 at most. A slider moved in the page's card alone
fails all six scenes, each naming `test_card.controls`. `test-demo`
steps the card in a worker of its own, on the tour's path made generic
(`page_session.zig`, `session_worker.zig`, `session_worker.mjs`,
`tools/session_frames.zig`): 12 frames, each scene twice, are byte for
byte the native build's, and a scroll offset changed in the WebAssembly
build alone fails naming the `scrolled` scene. Neither `test-draw`, at a
scale of 1, nor `test-gpu`, the GPU contract's suite, ran
`17-draw:04-conformance-on-the-reference`'s suite, so `test-gpu` now
also runs `renderers/webgl/src/conformance.zig` with the backend's test
runner and page, in about 5 s: `expectRendererConforms` on a registered
canvas, read back from its drawing buffer, with backdrop blurs and a
solid pattern material, and again compared with the reference at scales
of 1, 1.25, 1.5 and 2.
