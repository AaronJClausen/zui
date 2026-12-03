## 18-gpu:04-opengl — OpenGL and OpenGL ES

The floor: a backend that runs wherever a GPU does.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-05: Effects are costly and blend two ways.** One backdrop blur is
  up to 516 blended draws over its region at full resolution, into two
  full-frame RGBA32F targets
  (`renderers/sokol/src/backdrop_blur.zig:21`, `:114-160`). A shadow is
  a caster and six rings of fading triangles, not a blur. An SDR target
  blends in sRGB encoding and an FP16 target in linear light
  (`renderers/sokol/src/destination.zig:128`, `:146`). Linux needs
  OpenGL 4.3 core (`renderers/sokol/src/egl.zig:157`).
- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:24` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:117`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

**Plan.** OpenGL 3.3 and OpenGL ES 3, through EGL loaded at run time. It
is what Linux uses until Vulkan passes, and what a machine falls back to
when Vulkan does not start. For content streams (SPEC.md §16.8,
§16.9.7), `.within_device` through an EGL context in the backend's share
group for the producer's thread and sync objects for its fences, and
`.across_processes` where `EXT_memory_object_fd` and `EXT_semaphore_fd`
are offered, with `GL_DEVICE_UUID_EXT` as `Capabilities.adapter`; an EGL
window surface on a subsurface's `wl_surface` for a layer.

**Done when.**

- [x] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite on Wayland and X11
- [x] it starts on OpenGL 3.3 and on OpenGL ES 3, each checked
- [x] a machine without EGL starts the CPU renderer and says so

**Waits for** `18-gpu:02-shaders`,
`17-draw:04-conformance-on-the-reference`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Every *Done when* met: slices 1 to 3 are done, and the
fallback with `18-gpu:09-gpu-renderer`'s slice 5; content streams wait
for stage 28. The Grounding holds at `ccdb9be`, and again at `021fa51`,
its lines moved: OpenGL 4.3 is asked for at
`renderers/sokol/src/egl.zig:158`, the host's Linux libraries are linked
at `hosts/native/build.zig:26` and the renderer's EGL, wayland-egl and
X11 at `renderers/sokol/build.zig:142`.

`gpu/gl/` is a package of its own, the module `zui_gpu_gl`, whose
`OpenGl` keeps the GPU contract on OpenGL 3.3 core and links libc alone:
`zuiStart` opens `libEGL.so.1`, finds every OpenGL entry point through
`eglGetProcAddress` and makes a context with no window, on each EGL
device in turn (`EGL_EXT_platform_device`), else Mesa's surfaceless
platform, else the default display, with no surface where
`EGL_KHR_surfaceless_context` allows it and a 1 × 1 pbuffer where not. A
missing library, entry point, display or 3.3 core context is an error
from `zuiStart` with EGL's reason in `failureMessage()`; where there is
no EGL to open, as on Windows and macOS, it is `error.DriverMissing`.
Textures are texture objects with a framebuffer when drawn into or read
back, uniforms are uniform blocks bound by range, instances one vertex
array, each pipeline compiled from its `glsl` code when it is made and
bound by `pipelines.opengl_names`, a compile or link log in
`failureMessage()`; an execute ends with a fence, the next past
`frames_in_flight` waits for the oldest. An `offscreen` surface's
swapchain is a texture; it declares no `zui_sharing`. The test binaries
need only `libc.so.6` and the loader, and link through LLVM and LLD on
Linux, as `renderers/sokol/` does, since Zig's linker rejects GCC 16's
`crt1.o`.

Its `test` runs 13 tests, in Debug and ReleaseSafe, on the RTX 2060
SUPER's driver and on Mesa's llvmpipe (`__EGL_VENDOR_LIBRARY_FILENAMES`
naming Mesa's vendor file and `LIBGL_ALWAYS_SOFTWARE=1`), both on the
EGL device platform: `expectGpuConforms` with the primitive pipeline of
either color and an `offscreen` swapchain; `zui_gpu.Gpu` starting it
before the recording backend with a material; a debug context; every
pipeline of `zui_gpu.pipelines` made, and a broken stage refused with
its log; the present pass copying an SDR scene exactly and decoding
white into scRGB at the SDR white given; a backdrop blur of one color
leaving it within a level inside its rectangle and nothing outside; the
sheen material drawing; and every scene of the test card, built by
`zui_draw` as the CPU reference builds it, drawn, read back and compared
with its approved image within `zui_testing.reference_tolerances` for
the kinds the reference marks at each pixel, each pixel it marks none at
the background exactly. On both drivers every scene's largest difference
is 2 levels and no pixel is beyond its tolerance or off the background:
at a glyph, (53, 6), in `rest`, `hovered`, `pressed`, `focused` and
`scrolled`, and at (80, 7) in `dialog`, where the reference marks a
rectangle's interior beneath a kind of larger tolerance. llvmpipe's
rounding of each blend's products separately costs no scene a level more
than NVIDIA's. Without the glyph atlas uploaded the comparison fails,
13,764 pixels beyond in `rest`. The tests take about a second on each
driver once compiled; where EGL has no device they are skipped, saying
why. CI runs the package in a job of its own with Mesa's EGL installed,
so its tests draw on llvmpipe there.

Slice 2 adds window swapchains. `OpenGl.zui_surfaces` is `offscreen`,
`wayland` and `x11`. When `StartOptions.surface` names a Wayland or X11
window, `zuiStart` makes the context on that window's own display
(`eglGetPlatformDisplayEXT` with `EGL_PLATFORM_WAYLAND_KHR` or
`EGL_PLATFORM_X11_KHR`), without a configuration where
`EGL_KHR_no_config_context` allows, and does not fall back to another
display; with no window named it starts as slice 1 did. A window's
swapchain is its EGL surface, made with
`eglCreatePlatformWindowSurfaceEXT` in the first 8-bit RGB configuration
without multisampling that the window takes, those with alpha first for
a transparent window and last otherwise; on Wayland through
`libwayland-egl.so.1`, opened with `dlopen` when the first Wayland
swapchain is made. A pass targeting it makes the surface current and
draws into its default framebuffer, `glDrawBuffer(GL_BACK)` set each
time since a context first made current with no surface draws into no
buffer; the scissor is flipped for its rows counting up, as
`DrawUniforms.rows_count_up` does in the shaders. `readSwapchain` reads
its back buffer rows from the top; `zuiPresent` swaps, a Wayland
surface's at interval 0, paced by its host, an X11 window's at 1;
resizing calls `wl_egl_window_resize` on Wayland. A window on a display
other than the one started on, or a format other than `sdr`, is
`error.SurfaceUnsupported` with the reason in `failureMessage()`; a
failed swap is `SurfaceLost` or `DeviceLost`. `expectGpuConforms` now
starts the backend for the surface it is given, as
`StartOptions.surface` (`gpu/src/conformance.zig`), since a backend
whose device must be made on the window's display could not otherwise
present to it; the recording backend's 30 tests in `gpu/` still pass.

`test` runs 14 tests, in Debug and ReleaseSafe, with no display: the new
one refuses a Wayland and an X11 window on a backend started for none,
saying to name the window as `StartOptions.surface`, and a `web`
surface. The new `conformance` step (`gpu/gl/src/conformance.zig`) opens
a Wayland surface with no role, or with `ZUI_HOST_BACKEND=x11` an
unmapped X11 window, through `libwayland-client.so.0` or `libX11.so.6`
opened at run time, every wait for the compositor bounded at 5 s, so its
binary still needs only `libc.so.6` and the loader. It runs
`expectGpuConforms` on the window's swapchain, draws every scene of the
test card into the window with the same drawing code as `test`'s
(`gpu/gl/src/card_drawing.zig`), reads each back before presenting it
and compares it with its approved image, and checks a transparent window
drawing and presenting and an scRGB one refused. On Wayland (Hyprland)
and on X11 (Xwayland), on the RTX 2060 SUPER's driver and on Mesa's
llvmpipe, all four runs measure the same as offscreen: every scene's
largest difference is 2 levels, at a glyph, (53, 6), in `rest`,
`hovered`, `pressed`, `focused` and `scrolled`, and at a rectangle's
interior, (80, 7), in `dialog`, with no pixel beyond its tolerance and
none off the background. Without the display server its tests are
skipped, saying so. CI compiles the harness through `check` but has no
display to run it on.

Slice 3 adds OpenGL ES 3.0. One implementation, generic over the API at
comptime, is two backends: `OpenGl` (`zui_api = .opengl`) and `OpenGlEs`
(`.opengl_es`), so a build names either or both, and `zui_gpu.Gpu`
starts the first that starts. `OpenGlEs` binds `EGL_OPENGL_ES_API`,
chooses a configuration of `EGL_OPENGL_ES3_BIT` and asks for a 3.0
context, on the same displays in the same order as `OpenGl`; a display
that makes none is `error.FeatureMissing` from `zuiStart`, its message
naming OpenGL ES 3.0 with EGL's error. Its pipelines are compiled from
their `glsl_es` code, every one of `zui_gpu.pipelines` unchanged. The
entry points loaded are those both APIs have: `glDrawBuffer`, which ES
lacks, gave way to `glDrawBuffers`, naming `GL_BACK_LEFT` on desktop
OpenGL, which refuses `GL_BACK` there, and `GL_BACK` on ES; and
`glGetStringi` was added to read ES's extensions. ES 3.0 draws into
`rgba8_unorm` and `rg8_unorm` alone, so `Capabilities` adds
`rgba16_float` where the driver offers `GL_EXT_color_buffer_float` or
`GL_EXT_color_buffer_half_float`, `rgba32_float` with
`GL_EXT_color_buffer_float` and `GL_EXT_float_blend`, and `scrgb_fp16`
output only with a half-float target; a 32-bit float texture is sampled
from the nearest texel without `GL_OES_texture_float_linear`, which the
shaders' texel fetches read alike. ES reads a framebuffer as RGBA in
unsigned bytes, or in floats where it holds floats, and in one pair its
driver chooses; `rg8_unorm` and `rgba16_float` are read in that pair
where it is theirs, else as RGBA a piece of a row at a time through 4
KiB on the stack, narrowed into their bytes. Both drivers here choose
their pair, so the narrowing path is not taken; forced on, all 25 tests
pass with it on both.

`test` runs 25 tests where it ran 14, in Debug and ReleaseSafe, on the
RTX 2060 SUPER's driver and on Mesa's llvmpipe, none skipped: each of
the 9 tests of `gpu/gl/src/tests.zig` that start a backend runs on each
API (`Suite(OpenGl)` and `Suite(OpenGlEs)`), as does the test card's
(`CardOn(Backend)`); and a new one starts a `zui_gpu.Gpu` naming
`OpenGlEs` alone, which reports `.opengl_es`, and one naming
`OpenGl, OpenGlEs`, which starts `.opengl`. A test of ES is skipped,
saying why, where the display makes no ES context, and one drawing into
a half-float texture where ES cannot. `conformance` runs its 3 tests on
each API, 6 where it ran 3. On both drivers, offscreen and in a window
on Wayland (Hyprland) and on X11 (Xwayland), OpenGL ES measures as
OpenGL 3.3 does: every scene's largest difference is 2 levels, at a
glyph, (53, 6), in `rest`, `hovered`, `pressed`, `focused` and
`scrolled`, and at a rectangle's interior, (80, 7), in `dialog`, with no
pixel beyond its tolerance and none off the background. `check` passes
for Linux, x86-64 Windows and aarch64 macOS.

A machine without EGL starts the CPU renderer and says so, through
`18-gpu:09-gpu-renderer`'s fallback: with EGL given no vendor
(`__EGL_VENDOR_LIBRARY_FILENAMES=/nonexistent/vendor.json`), on Hyprland
and on Xwayland, the native host's test card logs
`drawing through the CPU renderer: no backend started: opengl failed with error.NoSuitableAdapter, opengl_es failed with error.NoSuitableAdapter`
and draws its 6 frames with 0 overflows and its diagnostics ok; the tour
and the test card do the same in Debug and ReleaseSafe with
`ZUI_GPU_BACKENDS=none`. Next, with stage 28, content streams.

**Changes.** Content streams, in the Plan, were not built here:
`28-embed:02-shared-textures` asks each backend to draw a stream, OpenGL
and OpenGL ES among them, and builds them there.
