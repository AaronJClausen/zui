# The page's renderer

`zui_webgl` is the browser's drawing of a frame: `zui_webgl.Renderer` is
the GPU renderer, [`zui_gpu_renderer`](../gpu/README.md), on the WebGL 2
backend, [`zui_gpu_webgl.WebGl2`](../../gpu/webgl/README.md). It builds
each frame into a `zui_draw` scene in the same WebAssembly instance and
draws it through the drawing stage's GLSL ES pipelines, the shaders
every GPU backend draws with, into the drawing buffer of the canvas a
`.web` surface names, a native window whose handle is
`.{ .web = .{ .canvas = id } }`: rectangles, borders, clips, gradients,
shadows and transforms, with every corner shape, text from `zui_draw`'s
atlas, and backdrop blurs in two passes where the context draws into
`rgba16_float` (`EXT_color_buffer_float`), each a tint alone otherwise.
It keeps no JavaScript of its own: the page instantiates the module with
the backend's executor, `webgl2Imports` from `webgl2_backend.mjs`, and
lends it the canvas by its id with `registerCanvas` before the renderer
starts, in the realm that instantiates the module.

Its `init(setup, text)` takes a `zui.RendererSetup`, whose surface the
backend starts on, and the text the frames were measured with, or
anything `zui_glyphs.Fonts.of` erases, and reserves everything a frame
needs from the setup's allocator. It declares the GPU renderer's
commands, corner shapes, `zui_gpu.Image` and `zui_gpu.Material`, and SDR
alone, so a context configured for it carries what it draws:

```zig
const Ui = zui.Context(zui_app.contextConfig(zui_webgl.Renderer, .{ .Text = zui_truetype.Text }));
var renderer: zui_webgl.Renderer = .{};
const canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 1280, 720 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };
try renderer.init(.{ .gpa = gpa, .io = io, .surface = canvas }, &text);
defer renderer.deinit();
try renderer.zuiSubmit(canvas, ui.endFrame());
```

```js
// the page, or the worker the canvas was transferred to
import { registerCanvas, webgl2Imports } from "./webgl2_backend.mjs";
registerCanvas(0, canvas); // a canvas element or an OffscreenCanvas
const { instance } = await WebAssembly.instantiateStreaming(fetch("app.wasm"), webgl2Imports(() => instance.exports.memory));
```

A WebGL context the browser takes away loses the device: a frame
submitted while it is lost is dropped and counted in
`frames_dropped_while_lost`, and the surface given back once the context
returns (`zuiAttachSurface`) stops the backend and starts it again on
the canvas (the GPU renderer's `restartBackend`), in the memory `init`
reserved, the glyph atlas written whole with the next frame and images
made again by `makeImage`. `sceneOverflows` counts the frames whose
scene was full and the blurs past a frame's 16 drawn as their tint;
`lastFrame` says what the last frame sent the GPU. `makeImage`,
`updateImage` and `destroyImage` make the frames' `zui_gpu.Image`s. Its
one material is zui's pattern material,
`zui_gpu.pipelines.patternMaterial`, the first, which
`zui_gpu.Material.PatternMaterial` names: a pattern between two colors
(`solid`, `sheen`, `aurora`) moved by its phase, as the tour's Harbour
map draws its sea under *Satellite*. It shows content streams of `.cpu`
producers, whose pixels it copies into a texture (SPEC.md §16.9).
`RendererWith(options)` is the same renderer built with the GPU
renderer's `Options`: the application's materials, made with GLSL ES
code, as `.materials`, or other backends, as its tests run it on a
recording one.

`hosts/web`'s `test-draw` draws a frame of images through it, the tour's
frames, backdrop blurs among them, and the test card's seven scenes, and
compares each with the CPU reference. Its `test-gpu` runs
`src/conformance.zig` in the same headless Chromium, zui's renderer
suite on a page's canvas, read back from its drawing buffer: once with
backdrop blurs and the pattern material's `solid`, and once compared
with the CPU reference at scales of 1, 1.25, 1.5 and 2. The pixels of
`sheen` and `aurora` are compared with nothing yet, since the reference
draws a material as its fallback.

Everything in it compiles for `wasm32-freestanding`; off WebAssembly the
backend does not start.

```zig
// build.zig, with `zui` the dependency from the main README, for a module the browser runs
const browser = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
const zui_webgl = zui.builder.dependency("zui_webgl", .{ .target = browser, .optimize = optimize });
app.root_module.addImport("zui_webgl", zui_webgl.module("zui_webgl"));
```

The web host's `test-draw` checks its drawing in headless Chromium
against the CPU reference's, pixel by pixel, `test-gpu` its conformance,
and `test-host` a lost context coming back (see
[hosts/web/](../../hosts/web/README.md)).

## Development

Run from `renderers/webgl/`:

| Command | What it does |
|---|---|
| `zig build test` | run the unit tests natively: the renderer contract, and on a recording backend a frame drawn, one on a lost device dropped, and the surface given back starting the backend again |
| `zig build check` | compile the unit tests natively and for `wasm32-freestanding`, and the conformance suite for `wasm32-freestanding`, without running them |
