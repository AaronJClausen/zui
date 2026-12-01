# zui_gpu_gl

zui's GPU backend on OpenGL 3.3 core (SPEC.md §16.8): `OpenGl`, which
keeps the GPU contract of `zui_gpu` and draws the drawing stage's
pipelines, `zui_gpu.pipelines`, from their GLSL 3.30 code. It is what
Linux draws with until Vulkan passes, and what a machine falls back to
when Vulkan does not start.

```zig
const zui_gpu = @import("zui_gpu");
const zui_gpu_gl = @import("zui_gpu_gl");

var gpu: zui_gpu.Gpu(.{ zui_gpu_gl.OpenGl, zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &.{ zui_gpu.pipelines.primitives(.{}), zui_gpu.pipelines.present(.{}) } });
defer gpu.stop();
// gpu.report().startedApi() is .opengl wherever EGL found a device
```

## What it needs at run time

Nothing of OpenGL or EGL is linked: the module links libc alone, and
`zuiStart` opens the system's `libEGL.so.1` with `dlopen`, finds every
OpenGL entry point through `eglGetProcAddress`, and makes an OpenGL 3.3
core context with no window, current on the thread that started it:

1. on each EGL device in turn (`EGL_EXT_platform_device`), which puts a
   GPU's own driver ahead of Mesa's software one under glvnd;
2. else on Mesa's surfaceless platform
   (`EGL_MESA_platform_surfaceless`);
3. else on the default display.

The context is made current with no surface where the display offers
`EGL_KHR_surfaceless_context`, and on a 1 × 1 pbuffer where it does not.
A missing library or entry point, a display with no desktop OpenGL or no
3.3 core context, or uniform blocks it cannot bind at 256 bytes, is an
error from `zuiStart`, never a crash; `failureMessage()` says which,
with EGL's error. On a system with no EGL to open, as Windows and macOS,
`zuiStart` returns `error.DriverMissing`.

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
| `Capabilities` | `api` `.opengl`; `adapter` the driver's `GL_RENDERER`; every format sampled and drawn into; `read_back`; every corner shape; no `sharing` |
| surfaces | `offscreen`: a swapchain is a texture of its own, `rgba8_unorm` or `rgba16_float` as its output format says, read with `readSwapchain`; presenting it counts it |

## Limits

- No window surfaces yet: Wayland's and X11's swapchains, OpenGL ES 3,
  and a machine without EGL falling back to the CPU renderer are
  `18-gpu:04-opengl`'s next slice.
- No `zui_sharing`: content drawn elsewhere (SPEC.md §16.9) waits for
  stage 28.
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
| `zig build test` | the backend through `zui_gpu.expectGpuConforms` with the primitive pipeline of either color and an `offscreen` swapchain; `zui_gpu.Gpu` starting it; every pipeline of the drawing stage made, a broken one refused with its log; the present pass copying an SDR scene exactly and decoding into scRGB, a backdrop blur of one color leaving it, the sheen material drawing; and every scene of the test card built by `zui_draw`, drawn, read back and compared with its approved image within SPEC.md §16.2's tolerance for each kind that drew a pixel. Where EGL has no device, the tests that draw are skipped, saying why |
| `zig build check` | compiles the tests |
| `zig build fmt` | formats the package |

The tests draw with whichever driver glvnd chooses. To run them on
Mesa's llvmpipe instead:

```sh
__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 zig build test
```

Mesa warns that it may not force software rendering on each hardware
device it is asked for, and then makes the context on its software
device. On Linux the tests link through LLVM and LLD, since Zig's own
linker rejects the `.sframe` section of GCC 16's `crt1.o`.
