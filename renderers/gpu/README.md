# zui_gpu_renderer

The GPU renderer: `zui_gpu_renderer.Renderer(.{ .backends = … })` keeps
zui's renderer contract (SPEC.md §16.2) on a `zui_gpu.Gpu` of the
backends named, the first that starts on the machine drawing, or the CPU
renderer where none does. Each frame is built into a `zui_draw` scene
and its primitives drawn by the drawing stage's pipelines,
`zui_gpu.pipelines`. It names no third-party library and fetches
nothing.

`zui_gpu_renderer.Default` names this target's backends: Direct3D 12
(`zui_gpu_direct3d`), then Vulkan (`zui_gpu_vulkan`), on Windows;
Vulkan, then OpenGL and OpenGL ES (`zui_gpu_gl`), on Linux; OpenGL then
OpenGL ES elsewhere. Its one material is zui's pattern material,
`zui_gpu.pipelines.patternMaterial(.color)`, which
`zui_gpu.Material.PatternMaterial` names, as the tour's Harbour map
draws its sea under *Satellite*.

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
Nothing is allocated after it. `restartBackend(surface)` stops a backend
whose device was lost and starts it again, on `surface` when it is a
native window, in the memory `init` reserved; the first restart
allocates what a backend that fails before the one that starts needs,
and no other allocates. Every swapchain, texture and image went with the
old device, so other windows are attached again and images made again.

`RendererSetup.device` gives it a device the program made, on Direct3D
12 or Vulkan, which the program keeps, with the extensions and features
it names, until `deinit` (SPEC.md §16.10.1). A device lacking something
zui needs leaves the CPU renderer drawing, and
`gpuDiagnostics().missing` names it.
`RendererPreferences.queue_priority` and `memory_budget_bytes` reach the
backend, and `gpuDiagnostics().memory.held_bytes` is what it holds.

`zuiSubmit` builds the frame's scene, writes the primitives, the tables
and every batch's uniforms once each and the glyph atlas only when it
changed, and executes the frame's passes into the surface's texture,
`rgba8_unorm` for `.sdr` and `rgba16_float` for `.scrgb_fp16`. It draws
every optional command: gradients, shadows, every corner shape,
transforms, extended colors, backdrop blurs, materials and paths.

- A **path** is drawn as rectangles, a fill's pixel-row runs and a
  stroke's dots, and counted in `diagnostics.lowered`: no backend draws
  a path's segments and bands yet. `init` reserves no edge table.

- A **backdrop blur** ends the scene's pass, blurs the region's rows
  into a half-float texture of the surface's, and resumes the scene's
  pass with the blurred backdrop and its tint. From a radius of 8 pixels
  the region is first reduced into one of two half-size half-float
  textures and blurred there, so a wide blur costs less than one of 4
  pixels. The textures are made at the first blur that needs them; past
  `Options.max_backdrop_blurs` a frame, a blur is drawn as its tint and
  counted in `backdrop_blurs_lowered`.

- A **material** is drawn by its pipeline on every backend: Direct3D 12,
  Vulkan, OpenGL, OpenGL ES and WebGL 2, in SDR and HDR windows alike. A
  frame whose colors are not `Options.material_target.colors`, or whose
  output is not among its `outputs`, draws the fallback, counted in
  `diagnostics.lowered`; so does a material the device made no pipeline
  for, counted in `gpuDiagnostics().lowered_materials`. Each output adds
  a pipeline a material at `init`; WebGL 2 makes the SDR one alone.

- On a backend whose capabilities say it **prefers narrow programs**,
  WebGL 2, each batch is drawn in runs of primitives that one variant of
  the primitive program draws, in order, each run a draw
  (`draws_in_variant_runs`); a frame of the tour makes about 90 draws
  there instead of 2, and costs SwiftShader about 45 ms at 1440 × 900
  instead of 335. `Options.variant_runs` reserves the draws past one a
  batch, 4,096 by default where a backend named is WebGL 2 and none
  elsewhere, where no variant is made; a batch whose runs do not fit
  draws the rest by the one program, counted in
  `batches_past_variant_runs`. Every other backend draws each batch in
  one draw, by the one program.

- **Images** are `zui_gpu.Image` (`ImageHandle`), made once by
  `makeImage`, changed by `updateImage` and freed by `destroyImage`, up
  to `Options.max_images`; `MaterialHandle` is `zui_gpu.Material`.

## Content streams

`Options.streams` reserves at `init` what an application's streams need
(SPEC.md §16.9). By default that is 8 streams of `.cpu` producers and
`copied_texels` of their pixels, `1 << 23`: one 1920 by 1080 stream with
its ring of 4 and a little more, which holds 32 MiB from `init`. Each
newer frame is copied into a texture within `staging_bytes`, 16 MiB,
which leaves one 1920 by 1080 frame (8 MiB) beside a scene's own
uploads, and a copy that does not fit keeps the last frame, counted in
`streamCopiesRefused()`.

A stream that passes a limit is `error.TooLarge` from `zuiMakeStream`,
and `lastStreamRefusal()` says which: `copied_texels`, `staging_bytes`
or `side_length` (the device's or the drawing's longest side, which no
option changes), the value it was and the least that would have fitted.
The renderer logs the same as a warning.

```zig
const Renderer = zui_gpu_renderer.Renderer(.{ .backends = zui_gpu_renderer.default_backends, .streams = .{ .on_device = 2 } });

const minimap = try renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = .{ 512, 512 } });
try game.drawMinimapWith(renderer.nativeDevice().?.vulkan, renderer.zuiStreamProducer(minimap.id)); // on a thread of the game's
```

- **`on_device`** above 0 adds `.gpu` producers, which draw into a
  stream's textures with Vulkan, OpenGL, OpenGL ES or Direct3D 12 on
  `nativeDevice()`; with 0 no queue or context is made for them. What a
  producer leaves in its texture is in SPEC.md §16.9.4. One that keeps
  `k` frames queued on the GPU needs a `ring` of at least `k + 3`.
- **`layers_below`** makes the pipelines that clear the window over a
  layer below it; without them a hole draws nothing.
- **After `restartBackend`** a stream of pixels goes on; one on the
  device is closed and reported `producer_lost`, to be destroyed and
  made again. Its producer stops before the restart.
- Streams are SDR. Through the CPU renderer, a `.gpu` producer is
  `error.Unsupported`.

## Windows

`zui_surfaces` holds `offscreen` and the native windows the backends
named present to: `win32` through Direct3D 12 and Vulkan, `wayland` and
`x11` through Vulkan, OpenGL and OpenGL ES, and `web`, the page's
canvas, through WebGL 2, as [`zui_webgl.Renderer`](../webgl/README.md)
draws the page. The window `init` is given in `setup.surface` is the one
a backend that needs a display starts on, as OpenGL starts on that
window's EGL display and WebGL 2 on that canvas, and each window has a
swapchain of its own on the one device: the first window's at `init`,
each later one's, on the same display, at `zuiAttachSurface`, and
`zuiDetachSurface` frees it, all within `max_surfaces` (8).

- A window's frame is drawn into its texture, then copied into its
  swapchain by the present pipeline; `readFrame` reads the frame before
  it was presented, and `swapchainOf` names the swapchain, for reading
  back what it shows.
- `presentsAlpha(surface)` says whether the window's swapchain was made
  to keep its alpha, as the surface asked (always on Win32); it does not
  see a backend that fell back to a configuration without alpha.
- A swapchain is resized, or made again in another output format, before
  a frame of another size or format is drawn, so the frame acknowledges
  the size the host gave. A present that returns `error.OutOfDate`
  resizes it and presents the frame again, counted in
  `presents_out_of_date`; `error.SurfaceLost` and `error.DeviceLost` are
  returned from `zuiSubmit`.
- An `.scrgb_fp16` window is presented at the monitor's SDR white, on
  Direct3D 12, and on Vulkan where the window offers extended linear
  sRGB, as Wayland on NVIDIA and anv and Win32 on NVIDIA do. On Win32 it
  is read from Windows' display configuration at most every half second.
  On Wayland it is the reference white of the surface's preferred image
  description over scRGB's 80 cd/m², at least 1, read through
  `wp_color_manager_v1` on an event queue of the renderer's own when the
  swapchain is made and again when the compositor says the preferred
  description changed; libwayland-client is loaded at run time, never
  linked. Where the compositor offers no color manager, or does not
  answer within a second, and on X11, it is 1. OpenGL presents `.sdr`
  windows alone, and Vulkan where the window offers no such format: an
  `.scrgb_fp16` one is `error.SurfaceUnsupported`, from
  `zuiAttachSurface` or `zuiSubmit`, the backend's `failureMessage()`
  saying why.
- A Win32 swapchain is premultiplied, so a system material the host lays
  behind the window shows where the frame is transparent. A Wayland or
  X11 window keeps its alpha when its surface says `transparent`, and is
  opaque otherwise.
- OpenGL's window and WebGL 2's canvas hold their rows from the bottom
  up, which the present pass is told, so the frame is shown upright.

```zig
try renderer.init(.{ .gpa = gpa, .io = io, .surface = main_window }, &text);
try renderer.zuiAttachSurface(inspector_window);
try renderer.zuiSubmit(inspector_window, inspector_frame);
renderer.zuiDetachSurface(inspector_window);
```

What building a scene left out is in `diagnostics` and
`frames_over_scene_capacity`, the backend's in `gpuDiagnostics()`, and
each frame's passes, draws and bytes uploaded in `last_frame`.

## With no backend starting

When `Gpu.start` returns `error.NoBackendStarted`, `init` starts the CPU
renderer (`renderers/cpu/`, `zui_cpu_renderer`) on the same `setup`
instead, and every frame is drawn by the CPU reference and written into
the same windows with the platform's own 2D call: GDI on Windows,
`wl_shm` on Wayland, MIT-SHM or `PutImage` on X11. It logs a warning
saying so, with why each backend failed, as `ReportText` writes the
report:

```text
warning(zui_gpu_renderer): drawing through the CPU renderer: no backend started: opengl failed with error.NoSuitableAdapter, opengl_es failed with error.NoSuitableAdapter
```

`drawing_through` says which is drawing, `.gpu_backend` or
`.cpu_renderer`, and `startReport()` still lists each attempt. Images
are `zui_gpu.Image`s either way, so `makeImage`, `updateImage` and
`destroyImage` go to whichever is drawing; materials are drawn as their
fallbacks, as the reference draws them, counted in `diagnostics`;
`readFrame` reads the last frame drawn, for any window; `swapchainOf` is
null. The CPU renderer's memory is reserved by `init` only when it is
taken, and the GPU path's only when a backend starts, so nothing is
allocated after `init` either way.

`ZUI_GPU_BACKENDS` in the environment names backends `init` does not
try, as a comma-separated list of `zui_gpu.Api` names in any case, or
`none` for every one, so a machine draws as one that lacks them; each is
reported `switched_off`, and a name that is no API is logged as a
warning and switches nothing off:

```sh
# in hosts/native/, on Linux
ZUI_GPU_BACKENDS=vulkan zig build tour                    # opengl started, after vulkan switched off by ZUI_GPU_BACKENDS
ZUI_GPU_BACKENDS=vulkan,opengl,opengl_es zig build tour   # drawing through the CPU renderer: no backend started: vulkan switched off by ZUI_GPU_BACKENDS, ...
ZUI_GPU_BACKENDS=none zig build tour                      # the same, on any target

# in hosts/native/, on Windows
ZUI_GPU_BACKENDS=direct3d12 zig build tour                # vulkan started, after direct3d12 switched off by ZUI_GPU_BACKENDS
```

## Limits

- OpenGL and OpenGL ES present no scRGB window, nor Vulkan to a window
  that offers no extended linear sRGB (see *Windows*).
- A window on another display than the one the backend started on is
  refused by OpenGL with `error.SurfaceUnsupported`.
- Through the CPU renderer, every window is drawn in SDR, an
  `.scrgb_fp16` one counted in `cpu_renderer.presentation`, and an
  `.scrgb_fp16` `offscreen` surface is refused
  (`error.OutputFormatNotReserved`); the CPU renderer's own limits
  apply.

## Development

From this directory:

- `zig build test`: its unit tests, on `Default` and on a recording
  backend, among them a recording backend made to fail before Direct3D
  12 starts; with Vulkan switched off by `ZUI_GPU_BACKENDS` on Linux,
  OpenGL starting, with Direct3D 12 switched off on Windows, Vulkan
  starting, and with every backend of `Default` switched off by name,
  the CPU renderer; and every scene of the test card drawn on each
  backend `Default` names here (Direct3D 12 and Vulkan on Windows;
  Vulkan, OpenGL and OpenGL ES on Linux) with an allocator that fails
  after `init`, compared with its approved image. Where a backend does
  not start, the tests that need it skip. A build naming only a
  recording backend made to fail draws every scene through the CPU
  renderer, each its approved image pixel for pixel, with an allocator
  that fails after `init`, its report naming the backend's error.
- `zig build conformance`, on each backend `Default` names here
  (Direct3D 12 and Vulkan on Windows; Vulkan, OpenGL and OpenGL ES on
  Linux), with its debug layer where it has one: the renderer suite
  offscreen, at a scale of 1 with backdrop blurs and a material of its
  own (`src/solid_material.zig`); zui's pattern material drawing its
  first color alone and aurora's waves between its two; and against the
  CPU reference at scales of 1, 1.25, 1.5 and 2, offscreen in `.sdr` and
  `.scrgb_fp16` and presented to a window never shown in each format the
  backend presents (a Win32 window; a Wayland surface with no role, or
  an X11 window never mapped with `ZUI_HOST_BACKEND=x11`), printing the
  largest difference at each; a second window attached, drawn and
  detached and the first resized with an allocator that fails after
  `init`; the swapchain read back after the present pass, upright, an
  scRGB one's at the SDR white the renderer reads for that window; an
  scRGB window refused where the backend presents none; and, on Direct3D
  12 and on Vulkan on Windows, a window resized behind the renderer's
  back, then destroyed. A window probed for scRGB on Vulkan is presented
  to once before it is detached: NVIDIA's Vulkan driver ends a process
  in which Direct3D 12's debug layer was turned on, with exit code 125,
  in `vkDestroyDevice`, when an scRGB swapchain was destroyed
  unpresented and none was presented after it. With
  `ZUI_GPU_BACKENDS=none` set for its `init`, every scene of the test
  card presented into a window through the CPU renderer, read back from
  what the compositor or X server reads, each its approved image pixel
  for pixel, with an allocator that fails after `init`. It reruns every
  time, since what it checks depends on the display the environment
  names. `ZUI_DIRECT3D12_ADAPTER=warp` runs it on WARP; on Linux, Mesa's
  llvmpipe is reached with
  `__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1`,
  and its lavapipe with
  `VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json`. The windows
  are opened through `libwayland-client.so.0` and `libX11.so.6`, loaded
  at run time, so it links nothing for them, and each wait for the
  display server is bounded at 5 s. Each effect is also drawn alone and
  compared with the reference (shadows, gradients, backdrop blurs, a
  material), and one frame of them in `.sdr` with itself in
  `.scrgb_fp16`.
- `zig build bench-blur`: times one backdrop blur over 2560 × 1440
  pixels at each radius, on each backend that starts, in ReleaseFast;
  `-- --repeats <n>` takes the fastest of n.
- `zig build check`, `zig build fmt`.

The solid material's DXBC is `src/solid_material.frag.hlsl` compiled by
the Windows SDK's fxc, and its SPIR-V
`src/solid_material.frag.vulkan.glsl` compiled by glslangValidator, as
`src/solid_material.zig` says; a test fails when the HLSL or the Vulkan
GLSL no longer matches the material's color function.
