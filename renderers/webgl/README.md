# The WebGL renderer

`zui_webgl` is the browser's drawing of a frame: the renderer builds
each frame into a `zui_draw` scene, primitives in paint order cut into
batches, and `web/frame_drawer.mjs` draws the primitives on a canvas
through WebGL 2, each a quad over the pixels it may cover whose fragment
shader computes its coverage, gradient, shadow and glyph sample as
`zui_draw`'s CPU reference does, so its pixels are the reference's
within the renderer suite's tolerance for each kind: rectangles,
borders, clips, gradients, shadows and transforms, with round,
continuous and chamfered corners, and text, once the page hands over the
stream's fonts, from `zui_draw`'s atlas of RG8 texels; text in a font id
the text has no face for is not drawn. It draws any text's fonts, taken
as `anytype`, and depends on `zui_draw` and `zui_glyphs` alone. The
scene's records are uploaded once a frame into an integer texture, with
its clips and transforms in a float texture, and each batch is drawn in
runs of one variant of the shader, by kind, corners, border and
transform, one draw call of six vertices a primitive a run, each vertex
reading its primitive's record. SwiftShader, which draws where the
browser has no GPU, drew the tour's frames ten times slower with one
shader for every kind, and draws each instance of an instanced draw at
about the cost of a draw of its own. A pixel inside a shape, clear of
its edges and rounded corners, skips their coverage. After each frame
the drawer sets a fence, and `isBehind` says whether the GPU is still
drawing it: the web host waits for it before a turn on a timer, so
frames slower than their timer do not queue up. A backdrop blur is a
batch of its own: what was drawn beneath it is blurred along x and then
y into two float targets with `zui_draw.BlurTaps`, and its tint is drawn
over the blur inside its shape; a material's batch is drawn by the sokol
renderer's material shader, ported to GLSL ES. The blur is summed in
RGBA32F where WebGL can render, blend and filter it
(`EXT_color_buffer_float`, `EXT_float_blend`,
`OES_texture_float_linear`), and otherwise in RGBA16F, whose rounding
differs between drivers by several color steps; without
`EXT_color_buffer_float`, blurs are built as their tint alone. Images
are not drawn yet. `FrameDrawer.drawn` holds, for the last frame, the
bytes it uploaded, the glyph atlas's apart, and the draw calls it made.

`zui_webgl.Renderer` is the renderer: it draws into a `.web` surface, a
native window whose handle is `.{ .web = .{ .canvas = id } }`, building
each frame into a scene in memory reserved by `init`
(`zui_draw.SceneMemory`), in the same WebAssembly instance, and handing
the built frame, a `zui_webgl.DrawnFrame` that points at the scene's
primitives, clips, transforms and batches, to the `FrameDrawer` the page
keeps for that canvas id, through the two imports `frameDrawerImports`
gives the module. A canvas given back after its WebGL context was lost
is `zuiAttachSurface`, and the next frame hands the page the whole glyph
atlas, since the page's copy went with the context. Its
`init(setup, text)` takes a `zui.RendererSetup`, whose surface it needs
(`error.SurfaceRequired` without one), and the text the frames were
measured with, or anything `zui_glyphs.Fonts.of` erases, and reserves
its memory from the setup's allocator; it declares the commands and the
corner shapes it draws, with the sokol renderer's image and material
shapes, so a context configured for it carries what it draws:

```zig
const Ui = zui.Context(zui_app.contextConfig(zui_webgl.Renderer, .{ .Text = zui_truetype.Text }));
var renderer: zui_webgl.Renderer = .{};
const canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 1280, 720 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };
try renderer.init(.{ .gpa = gpa, .io = io, .surface = canvas }, &text);
defer renderer.deinit();
try renderer.zuiSubmit(canvas, ui.endFrame());
```

```js
// the page: the module draws canvas 0 on this drawer
import { FrameDrawer, frameDrawerImports } from "./frame_drawer.mjs";
const drawers = new Map();
const { instance } = await WebAssembly.instantiateStreaming(fetch("app.wasm"), frameDrawerImports(drawers, () => instance.exports.memory));
drawers.set(0, new FrameDrawer(canvas)); // or an OffscreenCanvas
```

A canvas whose WebGL cannot render into float textures answers so before
each frame, and its blurs are built as their tint alone, among the other
primitives. A frame's first 16 blurs are blurred; those past them are
their tint alone, counted by `sceneOverflows`, with the commands a full
scene left out. The renderer runs only in WebAssembly: called elsewhere
it is a compile error, and a test draws onto a page of its own with
`zui_webgl.RendererOn(Page)`, whose `Page` declares
`blursBackdrops(self, canvas) bool` and
`draw(self, canvas, frame: *const DrawnFrame) void`.

Everything in it compiles for `wasm32-freestanding`.

```zig
// build.zig, with `zui` the dependency from the main README, for a module the browser runs
const browser = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
const zui_webgl = zui.builder.dependency("zui_webgl", .{ .target = browser, .optimize = optimize });
app.root_module.addImport("zui_webgl", zui_webgl.module("zui_webgl"));
```

`zig build test` runs zui's renderer conformance suite on it natively,
its frames handed to a page that draws none, so it checks what the
renderer accepts without reading pixels back. The web host's `test-draw`
checks its drawing against the CPU reference's, pixel by pixel (see
[hosts/web/](../../hosts/web/README.md)).

## Development

Run from `renderers/webgl/`:

| Command | What it does |
|---|---|
| `zig build test` | run the unit tests, the renderer suite on a page that draws nothing, and the compile errors |
| `zig build check` | compile the unit tests natively and for `wasm32-freestanding` without running them |
