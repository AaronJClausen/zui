# zui_gpu_webgl

zui's GPU backend on WebGL 2 (SPEC.md §16.8): `WebGl2`, which keeps the
GPU contract of `zui_gpu` and draws the drawing stage's pipelines,
`zui_gpu.pipelines`, from their GLSL ES 3.00 code, into textures of its
own and into the page's canvas, for WebAssembly in a page. It is what
the page draws with until WebGPU passes, and what a browser without
WebGPU falls back to.

```zig
const zui_gpu = @import("zui_gpu");
const zui_gpu_webgl = @import("zui_gpu_webgl");

var gpu: zui_gpu.Gpu(.{ zui_gpu_webgl.WebGl2, zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &.{ zui_gpu.pipelines.primitives(.{}), zui_gpu.pipelines.present(.{}) } });
defer gpu.stop();
// gpu.report().startedApi() is .webgl2 in a page with WebGL 2
```

The page instantiates the module with the executor's imports, from
`web/webgl2_backend.mjs`, served beside the layout module it imports,
`webgl2_layout.mjs`:

```js
import { webgl2Imports } from "./webgl2_backend.mjs";

const { instance } = await WebAssembly.instantiate(bytes, {
  ...webgl2Imports(() => instance.exports.memory),
  // the module's other imports
});
```

To draw a window, the realm that instantiates the module lends the
backend the window's canvas, by the id its `.web` surface carries, and
starts the backend for that surface:

```js
import { registerCanvas } from "./webgl2_backend.mjs";

// in the worker the page transferred the canvas to
onmessage = ({ data }) => registerCanvas(data.canvasId, data.canvas);
```

```zig
const window: zui.Surface = .{ .window = .main, .pixel_size = size, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = canvas_id } } } };
try backend.zuiStart(gpa, &.{ .surface = window });
try backend.zuiCreateSwapchain(swapchain, window, .of(window));
```

## The executor

The Zig side keeps the contract: the tables of textures, buffers,
pipelines and swapchains, sized by `Capacities` and reserved at
`zuiStart` with an array of pass records and one of draw records, the
staging count, the fences in flight and the lost device. Every check of
a caller's mistake is there, a `violation` panic as on the other
backends. It calls the executor through `extern "zui_webgl2"` imports,
and an execute is two calls: it packs each pass and each draw into its
records, `PassRecord` and `DrawRecord` in `src/records.zig`, and hands
the executor their address.

The executor, `webgl2Imports(memory)`, is a thin layer of JavaScript.
Each `zuiStart` makes one context, with `powerPreference` from
`StartOptions.power`: on the canvas `StartOptions.surface` names when it
is registered (`registerCanvas(id, canvas)`, an `OffscreenCanvas` or a
canvas element) and no other backend holds it, opaque, as a window is
presented, and keeping its drawing buffer between frames, so a check can
read back what it shows; and otherwise on an `OffscreenCanvas` of its
own. WebGL 2 shares nothing between contexts, and a canvas is drawn only
by the context made on it, so the backend's one context is the canvas's,
and every texture, buffer and pipeline lives in it: its frame is drawn
into the canvas's drawing buffer with no copy. Each `zuiStop` deletes
its objects; it loses a context of its own (`WEBGL_lose_context`), so a
page that starts many backends keeps under the browser's count of live
contexts, but keeps a canvas's, which the canvas hands the next start,
and deletes nothing of a context lost since it started, whose objects
went with it. It holds WebGL's objects in tables by the indices the
backend hands out, and answers each call with a `Status`, from
`getError`, `isContextLost` and `webglcontextlost`. Shared memory, as a
module on threads has, is read as any other. `canvasIsBehind(id)` says
whether the GPU is still drawing the last frame executed on a registered
canvas, for a host that draws on a timer to wait for it.

No constant is written in both languages. `zig build check` runs
`tools/write_layout.zig`, which writes `webgl2_layout.mjs` from the
backend's Zig: each record's size and field offsets, each status and
enumeration, the WebGL names of each texture format, buffer use, blend
and instance attribute, `zui_gpu.pipelines.opengl_names`, and the
contract's binding counts and uniform alignment. The package publishes
it as the named path `webgl2_layout`.

## What it draws

Every texture is a texture of its own (`texStorage2D`), with a
framebuffer when it is drawn into or read back; a pass binds its
target's and clears it or keeps it; a draw binds its pipeline's program,
the textures of its slots to the units of the same number, its uniform
ranges to the uniform blocks of the same binding and its instances to
the one vertex array, and draws an instanced triangle strip. An integer
attribute a draw without instances leaves unbound is given an integer
value, as WebGL requires. Each pipeline is compiled and linked when it
is made, never while drawing, its samplers and blocks bound by
`zui_gpu.pipelines.opengl_names`; a stage that does not compile is
`error.PipelineRejected`, its log in `failureMessage()`.
`zuiReadTexture` is `readPixels`, synchronous. An execute ends with a
fence, and the next past `Capacities.frames_in_flight` waits for the
oldest. WebGL cannot block on a fence (`clientWaitSync` waits at most
`MAX_CLIENT_WAIT_TIMEOUT_WEBGL`, often 0), so the executor polls it, and
calls `finish` when it is not yet reached. A lost context, or memory
running out where a call has no other way to say so, loses the device:
every later call returns `error.DeviceLost`.

| | |
|---|---|
| `Capabilities` | `api` `.webgl2`; `adapter` the context's `RENDERER`; every format sampled; `rgba8_unorm` and `rg8_unorm` drawn into, `rgba16_float` and `scrgb_fp16` output with `EXT_color_buffer_float`, and `rgba32_float` with `EXT_float_blend` too; `read_back`; every corner shape; no `sharing` |
| surfaces | `web`: the canvas the backend started on, one swapchain, `sdr`, opaque, its drawing buffer sized to the swapchain's size (a size the browser does not draw at is refused), its rows counting up from the bottom as `zui_gpu.pipelines.DrawUniforms.rows_count_up` says and its scissors flipped to match; `readSwapchain` reads it rows from the top; presenting flushes it, and the browser shows the frame once the task that drew it returns, an `OffscreenCanvas` in a worker committing then, its drawing buffer kept until the next frame is drawn. Another canvas, an unregistered one or a second swapchain on it is refused with `error.SurfaceUnsupported` and its reason. `offscreen`: a swapchain is a texture of its own, `rgba8_unorm` or `rgba16_float` as its output format says, read with `readSwapchain`; presenting it counts it |

## Limits

- A canvas is `sdr` and opaque; `scrgb_fp16` and a transparent canvas
  are not drawn.
- A 32-bit float texture is sampled from the nearest texel without
  `OES_texture_float_linear`, which the shaders' texel fetches read
  alike. `rg8_unorm` and `rgba16_float` textures are read back as RGBA a
  piece of a row at a time, in bytes or floats, narrowed into their
  bytes.
- Uniform blocks must bind at 256 bytes, and hold at least 16,384; a
  device that cannot is `error.FeatureMissing`.
- Off WebAssembly, `zuiStart` returns `error.DriverMissing`.
- No `zui_sharing`: WebGL 2 shares nothing between contexts.
- `StartOptions.validation` is not read: WebGL validates every call.
- Writes reach WebGL when they are made, so no staging memory is
  reserved; `Capacities.staging_bytes` still bounds them.

## Development

Run from `gpu/webgl/`:

| Command | What it does |
|---|---|
| `zig build test` | natively: the backend keeps `zui.checkGpu`, does not start off WebAssembly and allocates nothing then, `zui_gpu.Gpu` starts the next backend in its place, and the records keep their size and offsets |
| `zig build check` | compiles the tests natively and the browser's suite for `wasm32-freestanding`, and writes the layout module |
| `zig build fmt` | formats the package |

The browser's suite, `src/browser_tests.zig`, runs in `hosts/web/`,
which holds the headless browser: `zig build test-gpu` there loads it in
headless Chromium on SwiftShader, through `src/browser_test_runner.zig`,
a test at a time, with what each prints. It runs the backend through
`zui_gpu.expectGpuConforms` with the primitive pipeline of either color,
into `rgba8_unorm` and, where it can, `rgba16_float`; `zui_gpu.Gpu`
starting it with the drawing stage's pipelines and the sheen material;
every pipeline of the drawing stage made; a broken one refused with its
log; the conformance suite again on a registered canvas's swapchain; a
canvas drawn and scissored, read back rows from the top, resized and
presented, and its lost context losing the device; a canvas the backend
did not start on and an unregistered one refused, and an `offscreen`
swapchain drawn; and the present pass copying an SDR scene exactly and
decoding into scRGB. The page registers each canvas as the web host
does, a canvas element's control transferred to an `OffscreenCanvas`.
