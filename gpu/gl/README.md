# zui_gpu_gl

zui's GPU backends on OpenGL 3.3 core and OpenGL ES 3.0 (SPEC.md §16.8):
`OpenGl` and `OpenGlEs`, one implementation on two APIs, which keep the
GPU contract of `zui_gpu` and draw the drawing stage's pipelines,
`zui_gpu.pipelines`, from their GLSL 3.30 or GLSL ES 3.00 code, into
textures and into Wayland and X11 windows. They are what Linux draws
with until Vulkan passes, and what a machine falls back to when Vulkan
does not start.

```zig
const zui_gpu = @import("zui_gpu");
const zui_gpu_gl = @import("zui_gpu_gl");

var gpu: zui_gpu.Gpu(.{ zui_gpu_gl.OpenGl, zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &.{ zui_gpu.pipelines.primitives(.{}), zui_gpu.pipelines.present(.{}) } });
defer gpu.stop();
// gpu.report().startedApi() is .opengl wherever EGL found a device
```

A build that names both starts desktop OpenGL, and OpenGL ES where that
does not start; one that names `OpenGlEs` alone starts only ES:

```zig
var gpu: zui_gpu.Gpu(.{ zui_gpu_gl.OpenGl, zui_gpu_gl.OpenGlEs }) = .{};
```

To present to a window, name it as `StartOptions.surface`, so the
context is made on the window's own display:

```zig
const window: zui.Surface = .{
    .window = .main,
    .pixel_size = size,
    .scale = scale,
    .path = .{ .native_window = .{ .wayland = .{ .display = wl_display, .surface = wl_surface } } },
};
try gpu.start(gpa, .{ .start = .{ .surface = window }, .pipelines = &drawing_pipelines });
```

## What it needs at run time

Nothing of OpenGL, EGL or Wayland is linked: the module links libc
alone, and `zuiStart` opens the system's `libEGL.so.1` with `dlopen`,
finds every OpenGL entry point through `eglGetProcAddress`, and makes an
OpenGL 3.3 core context (`OpenGl`) or an OpenGL ES 3.0 one (`OpenGlEs`,
`EGL_OPENGL_ES_API` and a configuration of `EGL_OPENGL_ES3_BIT`),
current on the thread that started it. Both load only the entry points
the two APIs share. When `StartOptions.surface` is a `.wayland` or
`.x11` window, the context is made on that window's display
(`EGL_KHR_platform_wayland` or `EGL_KHR_platform_x11`, with
`eglGetPlatformDisplayEXT`), without a configuration where
`EGL_KHR_no_config_context` allows, so it draws into windows with alpha
and without; that display not making one is an error from `zuiStart`,
with no fall back to another display. Otherwise the context has no
window:

1. on each EGL device in turn (`EGL_EXT_platform_device`), which puts a
   GPU's own driver ahead of Mesa's software one under glvnd;
2. else on Mesa's surfaceless platform
   (`EGL_MESA_platform_surfaceless`);
3. else on the default display.

`libwayland-egl.so.1` is opened when a Wayland window's swapchain is
first made, and kept until the backend stops.

The context is made current with no surface where the display offers
`EGL_KHR_surfaceless_context`, and on a 1 × 1 pbuffer where it does not.
A missing library or entry point, a display with no context of the API,
or uniform blocks it cannot bind at 256 bytes, is an error from
`zuiStart`, never a crash; `failureMessage()` says which, with EGL's
error. On a system with no EGL to open, as Windows and macOS, `zuiStart`
returns `error.DriverMissing`.

## What it draws

Every texture is its own texture object, with a framebuffer when it is
drawn into or read back; a pass binds its target's and clears it or
keeps it; a draw binds its pipeline's program, the textures of its slots
to the units of the same number, its uniform ranges to the uniform
blocks of the same binding and its instances to the one vertex array,
whose attributes `zui_gpu.pipelines.instanceAttributes` gives, and draws
an instanced triangle strip. Each pipeline is compiled and linked when
it is made, never while drawing, its samplers and blocks bound by
`zui_gpu.pipelines.opengl_names`; a stage that does not compile is
`error.PipelineRejected`, its log in `failureMessage()`.
`zuiReadTexture` is `glReadPixels`. An execute ends with a fence, and
the next past `Capacities.frames_in_flight` waits for the oldest, at
most 5 s before the device is taken as lost; so does a lost context, or
memory running out where a call has no other way to say so.

| | |
|---|---|
| `Capabilities` | `api` `.opengl` or `.opengl_es`; `adapter` the driver's `GL_RENDERER`; every format sampled; on OpenGL every format drawn into and `scrgb_fp16` output; on OpenGL ES `rgba8_unorm` and `rg8_unorm` drawn into, `rgba16_float` and `scrgb_fp16` output with `GL_EXT_color_buffer_float` or `GL_EXT_color_buffer_half_float`, and `rgba32_float` with `GL_EXT_color_buffer_float` and `GL_EXT_float_blend`; `read_back`; every corner shape; `sharing` `.within_device` when `StartOptions.sharing` asks |
| surfaces | `offscreen`: a swapchain is a texture of its own, `rgba8_unorm` or `rgba16_float` as its output format says, read with `readSwapchain`; presenting it counts it. `wayland` and `x11`: a swapchain is the window's EGL surface, made with `eglCreatePlatformWindowSurfaceEXT` in an 8-bit RGB configuration without multisampling, with alpha first for a `transparent` window and last otherwise (on X11 the first whose visual the window takes); a pass targeting it draws into its default framebuffer, whose rows count up from the bottom, so a draw's `DrawUniforms.rows_count_up` is 1 and its scissor is flipped by the backend; `readSwapchain` reads its back buffer, rows from the top, before it is presented; presenting swaps its buffers (`eglSwapBuffers`), a Wayland window's without waiting, paced by its host, an X11 window's with vsync. Resizing sizes a Wayland window's buffers (`wl_egl_window_resize`); an X11 window's follow the window |

## Limits

- A window's swapchain is refused with `error.SurfaceUnsupported`, and
  `failureMessage()` saying why, when the backend did not start on that
  window's display (name the window as `StartOptions.surface`), and when
  its format is `scrgb_fp16`: windows are SDR only.
- On OpenGL ES, a 32-bit float texture is sampled from the nearest texel
  where the driver offers no `GL_OES_texture_float_linear`, which the
  shaders' texel fetches read alike. `rg8_unorm` and `rgba16_float`
  textures are read back in the pair `GL_IMPLEMENTATION_COLOR_READ_*`
  names where it is theirs, and otherwise as RGBA a piece of a row at a
  time, narrowed into their bytes.
- A machine without EGL falling back to the CPU renderer is
  `18-gpu:04-opengl`'s next slice.
- With `StartOptions.sharing`, a content stream's producer draws from
  its own thread in an EGL context of the backend's share group, and
  makes a sync object for each frame. A producer in another process
  (SPEC.md §16.9) waits for `28-embed:03-across-processes`.
- `StartOptions.power` is not read: the first EGL device that makes a
  context is kept. `StartOptions.validation` asks for a debug context,
  and nothing reads its messages yet.
- Writes reach the driver when they are made, which keeps them for the
  executes after them, so no staging memory is reserved;
  `Capacities.staging_bytes` still bounds them.

## Development

Run from `gpu/gl/`:

| Command | What it does |
|---|---|
| `zig build test` | on OpenGL 3.3 and again on OpenGL ES 3.0: the backend through `zui_gpu.expectGpuConforms` with the primitive pipeline of either color and an `offscreen` swapchain; `zui_gpu.Gpu` starting it; a window's swapchain refused, with its reason, on a backend started for no window, and a surface it cannot draw to refused; every pipeline of the drawing stage made, a broken one refused with its log; the present pass copying an SDR scene exactly and decoding into scRGB, a backdrop blur of one color leaving it, the sheen material drawing; and every scene of the test card built by `zui_draw`, drawn, read back and compared with its approved image within SPEC.md §16.2's tolerance for each kind that drew a pixel. Also `zui_gpu.Gpu` naming `OpenGlEs` alone starting `.opengl_es`, and naming both starting `.opengl`. Where EGL has no device, the tests that draw are skipped, saying why, as are ES's where the display makes no ES context and a test drawing into a half-float texture where ES cannot |
| `zig build conformance` | on each API, on a Wayland surface no one sees, or an unmapped X11 window with `ZUI_HOST_BACKEND=x11`, opened through `libwayland-client.so.0` or `libX11.so.6` loaded at run time: the backend started for the window, through `zui_gpu.expectGpuConforms` with the window's swapchain; every scene of the test card drawn into the window, read back before each present and compared with its approved image as `test` does, each scene's distance printed; and a transparent window's swapchain drawing and presenting, an scRGB one refused. Without the display server it says so and its tests are skipped. It needs only libc and the loader, as `test` does |
| `zig build check` | compiles the tests and the conformance harness |
| `zig build fmt` | formats the package |

The tests draw with whichever driver glvnd chooses. To run them on
Mesa's llvmpipe instead:

```sh
__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 zig build test
ZUI_HOST_BACKEND=x11 zig build conformance    # under Xwayland, too
```

Mesa warns that it may not force software rendering on each hardware
device it is asked for, and then makes the context on its software
device. On Linux the tests are built against the glibc Zig carries,
since Zig's own linker rejects the `.sframe` section of GCC 16's
`crt1.o`.
