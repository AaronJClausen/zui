# zui_gpu_renderer

The GPU renderer: `zui_gpu_renderer.Renderer(.{ .backends = … })` keeps
zui's renderer contract (SPEC.md §16.2) on a `zui_gpu.Gpu` of the
backends named, the first that starts on the machine drawing. Each frame
is built into a `zui_draw` scene and its primitives drawn by the drawing
stage's pipelines, `zui_gpu.pipelines`. It names no third-party library
and fetches nothing.

`zui_gpu_renderer.Default` names this target's backends: Direct3D 12
(`zui_gpu_direct3d`) on Windows, OpenGL then OpenGL ES (`zui_gpu_gl`)
elsewhere.

```zig
// build.zig, with `zui` the dependency from the main README
const zui_gpu_renderer = zui.builder.dependency("zui_gpu_renderer", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("zui_gpu_renderer", zui_gpu_renderer.module("zui_gpu_renderer"));
```

```zig
const zui_gpu_renderer = @import("zui_gpu_renderer");
const Renderer = zui_gpu_renderer.Default;

var text: zui_truetype.Text = .{};
var renderer: Renderer = .{};
try renderer.init(.{ .gpa = gpa, .io = io, .surface = null, .preferences = .{} }, &text);
defer renderer.deinit();
renderer.clear_color = background;

const logo = try renderer.makeImage(.{ .size = .{ 64, 64 }, .rgba = logo_rgba });
// ... declare the UI, ui.image(logo, ...) among it ...
try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 640, 384 } }), frame);
try renderer.readFrame(.main, pixels);
```

## What it draws

`init` reserves the scene's memory, the clip and transform tables, the
glyph atlas, the primitives' and the uniforms' buffers, the passes and
draws of a frame and a table of `max_surfaces` surfaces, then starts the
`Gpu` with the drawing stage's pipelines and `Options.materials`, and
logs `gpu.report()`: which backend started and why each before it did
not, as `ReportText` writes it
(`direct3d12 started, after recording failed with error.DriverMissing`).
Nothing is allocated after it.

`zuiSubmit` builds the frame's scene, writes the primitives, the tables
and every batch's uniforms once each and the glyph atlas only when it
changed, and executes the frame's passes into the surface's texture,
`rgba8_unorm` for `.sdr` and `rgba16_float` for `.scrgb_fp16`. It draws
every optional command: gradients, shadows, every corner shape,
transforms, extended colors, backdrop blurs and materials.

- A **backdrop blur** ends the scene's pass, blurs the region's rows
  into a half-float texture of the surface's, and resumes the scene's
  pass with the blurred backdrop and its tint; past
  `Options.max_backdrop_blurs` a frame, a blur is drawn as its tint and
  counted in `backdrop_blurs_lowered`.
- A **material** is drawn by its pipeline when the frame's colors and
  output are `Options.material_target`'s, the one target its pipeline
  was made for, and the device made it; otherwise as its fallback,
  counted in `gpuDiagnostics().lowered_materials`.
- **Images** are `zui_gpu.Image` (`ImageHandle`), made once by
  `makeImage`, changed by `updateImage` and freed by `destroyImage`, up
  to `Options.max_images`; `MaterialHandle` is `zui_gpu.Material`.

## Windows

`zui_surfaces` holds `offscreen` and the native windows the backends
named present to: `win32` through Direct3D 12 so far; Wayland and X11
come with `18-gpu:09-gpu-renderer`'s slice 3. The window `init` is given
in `setup.surface` gets its swapchain there, each later one at
`zuiAttachSurface`, and `zuiDetachSurface` frees it, all within
`max_surfaces`.

- A window's frame is drawn into its texture, then copied into its
  swapchain by the present pipeline; `readFrame` reads the frame before
  it was presented, and `swapchainOf` names the swapchain, for reading
  back what it shows.
- A swapchain is resized, or made again in another output format, before
  a frame of another size or format is drawn, so the frame acknowledges
  the size the host gave. A present that returns `error.OutOfDate`
  resizes it and presents the frame again, counted in
  `presents_out_of_date`; `error.SurfaceLost` and `error.DeviceLost` are
  returned from `zuiSubmit`.
- An `.scrgb_fp16` window is presented at the monitor's SDR white, read
  from Windows' display configuration at most every half second.
- A Win32 swapchain is premultiplied, so a system material the host lays
  behind the window shows where the frame is transparent.

```zig
try renderer.init(.{ .gpa = gpa, .io = io, .surface = main_window }, &text);
try renderer.zuiAttachSurface(inspector_window);
try renderer.zuiSubmit(inspector_window, inspector_frame);
renderer.zuiDetachSurface(inspector_window);
```

What building a scene left out is in `diagnostics` and
`frames_left_out`, the backend's in `gpuDiagnostics()`, and each frame's
passes, draws and bytes uploaded in `last_frame`.

## Limits

- It presents to Win32 windows alone; a Wayland or X11 window is
  `error.UnsupportedSurface` until `18-gpu:09-gpu-renderer`'s slice 3.
- `zui_gpu.Material` offers no patterns, so the tour's Harbour map draws
  its materials as their fallbacks.
- With no backend starting, `init` returns `error.NoBackendStarted` and
  `startReport()` says why each failed; drawing through the CPU renderer
  instead comes with the item's slice 5.
- Through OpenGL and OpenGL ES it compiles but has not yet been run.

## Development

From this directory:

- `zig build test`: its unit tests, on `Default` and on a recording
  backend, among them a recording backend made to fail before Direct3D
  12 starts; and every scene of the test card drawn on Direct3D 12 with
  an allocator that fails after `init`, compared with its approved
  image. Where Direct3D 12 does not start, the tests that need it skip.
- `zig build conformance`: the renderer suite on Direct3D 12 with the
  debug layer, offscreen, at a scale of 1 with backdrop blurs and a
  material of its own (`src/solid_material.zig`), and against the CPU
  reference at scales of 1, 1.25, 1.5 and 2 in `.sdr` and `.scrgb_fp16`,
  offscreen and presented to a Win32 window never shown, printing the
  largest difference at each; a second window attached, drawn and
  detached and the first resized with an allocator that fails after
  `init`; the swapchain read back after the present pass, an scRGB one's
  at the SDR white; and a window resized behind the renderer's back,
  then destroyed. `ZUI_DIRECT3D12_ADAPTER=warp` runs it on WARP.
- `zig build check`, `zig build fmt`.

The solid material's DXBC is `src/solid_material.frag.hlsl` compiled by
the Windows SDK's fxc, as `src/solid_material.zig` says; a test fails
when the HLSL no longer matches the material's color function.
