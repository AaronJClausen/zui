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

- [ ] the page's drawer passes
  `17-draw:04-conformance-on-the-reference`'s suite in a browser
- [ ] no constant is written twice, in Zig and in JavaScript
- [ ] an image declared in a frame is drawn on the page
- [ ] the test card's scenes are drawn on the page and compared with the
  reference's, a failing pixel named by the card's region that holds it,
  as `11-polish:44-test-card-on-the-web` planned
- [ ] `test-demo` declares the test card's scenes in the worker and
  checks each against the scene the native build lays out, frame for
  frame

**Waits for** `18-gpu:04-opengl`.

**Spec.** §16.4, §20.1; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** In progress. Slice 1 is done: `gpu/webgl/` (`zui_gpu_webgl`)
holds `WebGl2`, the backend for WebAssembly in a page. Its Zig keeps the
contract's tables, capacities, staging and lost device, and packs each
execute into pass and draw records reserved at `zuiStart`; its executor,
`web/webgl2_backend.mjs`, runs them on a context of its own on an
`OffscreenCanvas`, compiling each pipeline from its `glsl_es` code, and
reads every record's layout, status, enumeration and WebGL name from
`webgl2_layout.mjs`, which `tools/write_layout.zig` writes from the Zig
at build time, so no constant is written twice. `hosts/web`'s `test-gpu`
runs its browser suite in headless Chromium (SwiftShader), 6 tests in
about 2 s: `expectGpuConforms` with the primitive pipeline into
`rgba8_unorm` and, extended color, into `rgba16_float`; `zui_gpu.Gpu`
starting `.webgl2` with the drawing stage's pipelines and the sheen
material; every pipeline made from GLSL ES; a broken stage refused with
its log; a `.web` canvas refused with `SurfaceUnsupported` and an
`offscreen` swapchain drawn and read; and the present pass copying SDR
exactly and decoding into scRGB. Off WebAssembly `zuiStart` returns
`DriverMissing`. Slice 2 is done: a `.web` canvas's swapchain. The
executor keeps a registry of canvases, `registerCanvas(id, canvas)` and
`unregisterCanvas(id)` exported from `webgl2_backend.mjs`, which the web
host's worker calls with the `OffscreenCanvas` the page transfers to it,
by the id its `.web` surface carries. WebGL 2 shares nothing between
contexts and draws a canvas only from the context made on it, so the
backend keeps one context and makes it on the canvas
`StartOptions.surface` names, as SPEC.md §16.8's table has it ("the
canvas's context", "the canvas"), and as OpenGL starts on its window's
display: every texture, buffer and pipeline lives in the canvas's
context, and a frame is drawn into its drawing buffer with no copy,
where a second context fed by a copy would cost a read-back or an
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
Slice 3 is built and parked on the branch
`park/18-gpu-05-webgl2-slice-3` (`3a150a9`, on `680cf31`):
`zui_webgl.Renderer` is the GPU renderer on `WebGl2`, presenting to the
page's `.web` canvas, and `frame_drawer.mjs` and its GLSL are gone; its
`test-draw` differs from the reference by at most 1 level, at a glyph.
Under SwiftShader the primitive program costs 250 to 575 ms a tour frame
against `frame_drawer.mjs`'s 47 ms, so `test-host` passed 2 of 5 runs,
and it waits on `18-gpu:10-cheap-primitives`. It also draws materials as
their fallback and runs `init` again after a lost context, which
allocates after `init`; both are to be settled before it lands. Next:
slice 3 rebased on `18-gpu:10-cheap-primitives`, then images on the
page, the backdrop blur's pixels through `zui_draw`, and the test card's
scenes on the page and in `test-demo`.
