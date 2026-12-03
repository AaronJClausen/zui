## 18-gpu:09-gpu-renderer — The GPU renderer

A renderer that draws every frame through `zui_draw` and zui's own
backends, the first that starts on the machine, and presents into the
host's windows.

**Grounding** (at `29389bd`, confirmed again at `5c7f63b`).

- **No renderer drives a backend.** `renderers/` holds `sokol/`,
  `terminal/` and `webgl/` alone. SPEC.md §16.8 says the GPU renderer
  drives a set of backends through `zui_gpu.Gpu` (SPEC.md:4673), and
  that with none started the renderer turns to the CPU reference, saying
  why (SPEC.md:4855), but it names `17-draw:05-renderers-on-draw` as the
  item that builds it, whose **Plan** is a bridge, the sokol renderer
  and the page on `zui_draw`, and no more
  (`docs/roadmap/17-draw/05-renderers-on-draw.md:30`). CLAUDE.md's
  *Where things go* gives the GPU renderer and the CPU renderer to that
  item too (`CLAUDE.md:103`), and ARCHITECTURE.md places the backends
  under it (`ARCHITECTURE.md:264`) while saying no renderer drives any
  (`ARCHITECTURE.md:411`). The group's **Done when** asks for a renderer
  built with two backends that starts the second when the first fails
  (`docs/roadmap/18-gpu/README.md:11`), and `18-gpu:03-direct3d` for the
  tour and the test card on the Windows host with no sokol in the build
  (`docs/roadmap/18-gpu/03-direct3d.md:43`); no item builds what either
  needs.
- **A set of backends is already chosen at run time.**
  `zui_gpu.Gpu(backends)` compiles only the backends named, starts each
  in turn with the drawing stage's pipelines and the application's
  materials, keeps the first that starts and returns
  `error.NoBackendStarted` with a report of every attempt when none does
  (`gpu/src/gpu.zig:166`, `:190`, `:209`). It hands out the handles,
  makes an application's images from pixels (`zui_gpu.Image`,
  `gpu/src/gpu.zig:16`, `:376`) and gives each material's pipeline or
  null where the device did not make it (`:303`). `gpu/gl/`'s tests
  start a `Gpu` naming OpenGL and OpenGL ES and see which starts
  (`gpu/gl/src/tests.zig:46`); the recording backend can be made to fail
  at start (`gpu/src/recording.zig:17`).
- **A scene is drawn through the contract only in tests.**
  `gpu/direct3d/src/card_drawing.zig` and its copy in `gpu/gl/` build
  each scene of the test card with a `zui_draw.SceneBuilder` over a
  `SceneMemory` (`card_drawing.zig:119`, `:124`), write the glyph atlas,
  the clip and transform tables and the primitives (`:131`-`:134`), make
  each image's texture for the frame and destroy it after
  (`:135`-`:146`), fill one draw per batch with the primitive pipeline
  (`:148`-`:171`), execute one pass (`:177`) and read back or present
  (`:182`-`:188`). It draws no backdrop blur and no material: the scene
  is built with `.materials = false` (`:125`), and the blur's and the
  present's pipelines (`gpu/src/pipelines.zig:74`, `:98`, `:292`) are
  checked by each backend's tests alone.
- **Today's renderer does the same through sokol_gfx.**
  `zui_sokol.Renderer` declares `win32`, `wayland`, `x11`, `embedded`
  and `offscreen` surfaces (`renderers/sokol/src/renderer.zig:69`),
  builds each frame with `zui_draw` over a `SceneMemory` reserved at
  `init` (`:97`, `:298`-`:304`), draws a backdrop blur in two passes
  into an offscreen target (`:314`-`:334`), keeps a swapchain for each
  attached window (`:188`, `:207`) and presents. Its image handle is a
  sokol id (`renderers/sokol/src/root.zig:22`). The native host's tour
  and test card name it (`hosts/native/examples/tour.zig:25`,
  `hosts/native/examples/test_card.zig:22`), and every target of
  `hosts/native/` takes `zui_sokol` through `sokolDeclaring`
  (`hosts/native/build.zig:502`).
- **The backends' windows.** OpenGL and OpenGL ES present to Wayland and
  X11 windows (`gpu/gl/src/open_gl.zig:64`), and Direct3D 12 to Win32
  windows through DirectComposition
  (`gpu/direct3d/src/direct3d12.zig:53`), `18-gpu:03-direct3d`'s window
  swapchain being in since `f62beca`. A backend that must make its
  device on the window's display is started for it through
  `StartOptions.surface` (`gpu/src/contract.zig:44`), which a renderer
  fills from `RendererSetup.surface`, the window `zui_app` hands it
  (`core/zui_app/zui_app.zig:754`).
- **The CPU renderer draws offscreen alone.** `zui_draw.CpuRenderer`
  declares `offscreen` surfaces only (`draw/src/cpu_renderer.zig:54`),
  so no window can be drawn without a GPU.

**Plan.** The package `renderers/gpu/`, the module `zui_gpu_renderer`,
naming `core/`, `draw/`, `gpu/`, `gpu/direct3d/`, `gpu/gl/` and
`text/glyphs/` by path, and no third-party library, so it fetches
nothing. `zui_gpu_renderer.Renderer(.{ .backends = .{ … } })` keeps the
renderer contract (SPEC.md §16.2) on a `zui_gpu.Gpu` of the backends
named, and `zui_gpu_renderer.Default` names this target's: Direct3D 12
on Windows; OpenGL, then OpenGL ES, on Linux; Vulkan ahead of each when
`18-gpu:06-vulkan` passes, WebGL 2 on the web with `18-gpu:05-webgl2`
and Metal on macOS with `14-macos:05-metal`, each added by its item.

- **Start.** `init(self, setup, text)` reserves a `zui_draw.SceneMemory`
  and every table at once, starts the `Gpu` with the drawing stage's
  pipelines (`zui_gpu.pipelines`: the primitives in either color, the
  blur's two passes, the present), the application's materials,
  `setup.surface` as `StartOptions.surface`, and `setup.preferences`'
  power and validation, and logs `gpu.report()`, which backend started
  and why each before it did not. Nothing is allocated after it.
- **Surfaces.** `zui_surfaces` is the union of its backends' native
  windows and `offscreen`, on the `native_window` and `target` paths.
  The first window is made a swapchain at `init`, each later one at
  `zuiAttachSurface`, freed at `zuiDetachSurface`; a surface whose pixel
  size differs from its swapchain's is resized before it is drawn, so
  the frame acknowledges the size the host gave (SPEC.md §16.4). A
  `.scrgb_fp16` surface's scene is drawn into a half-float texture and
  copied by the present pipeline at the monitor's SDR white.
- **A frame.** `zuiSubmit` builds the scene, writes its primitives, the
  clip and transform tables and the batches' uniforms once each, the
  glyph atlas only when it changed, executes one pass a batch run
  between backdrop blurs, and presents. A backdrop blur is drawn as the
  sokol renderer draws it, with `zui_draw.BlurTaps` and
  `Device.backdrop_blurs`, now through the blur's pipelines; a
  material's batch by its pipeline, or its fallback, counted, where the
  device did not make it.
- **Images and materials are zui's.** `ImageHandle` is `zui_gpu.Image`
  and `MaterialHandle` `zui_gpu.Material` (SPEC.md §16.8); the renderer
  offers `makeImage`, `updateImage` and `destroyImage`, and a scene's
  image is its texture, made once by the application, not each frame as
  the card's tests make it.
- **Limits and loss.** `zui_draw.Diagnostics`, `zui_gpu.Diagnostics` and
  the frames that left something out are the renderer's, read as the
  sokol renderer's are. A lost device is returned from `zuiSubmit` as
  the contract says; recovering it is `19-present:04-loss-and-resize`'s.
- **None started.** When `Gpu.start` returns `error.NoBackendStarted`,
  the renderer draws through the CPU renderer of
  `17-draw:17-cpu-renderer` and says so, with the report; until that
  item is done, `init` returns the error.

What `card_drawing.zig` does in both backends' tests is what the
renderer does, so the two copies give way to a test of the renderer on
each backend, and the renderer suite's harness draws through it.

Slices, Windows first, as the owner asks:

1. The package, offscreen: `Renderer` on `offscreen` surfaces, with
   images, materials, the glyph atlas and backdrop blurs, passing
   `zui_testing.expectRendererConforms` against the CPU reference at
   scales of 1, 1.25, 1.5 and 2 on Direct3D 12 (a GPU and WARP) and on
   OpenGL and OpenGL ES; a build naming a recording backend made to fail
   before Direct3D 12 starts Direct3D 12 and reports why the first did
   not.
2. Windows' windows, once `18-gpu:03-direct3d`'s window swapchain is in:
   `win32` surfaces, attach and detach, resize, scRGB; the native host's
   `tour` and `test-card` steps name it on Windows, and its
   `conformance` runs through it there.
3. Linux's windows: `wayland` and `x11` through OpenGL and OpenGL ES,
   and the same two steps there.
4. Every other target of `hosts/native/` (`review`, the profile viewer,
   the examples) moved, so `18-gpu:08-retire-sokol` only removes.
5. The fallback to the CPU renderer, with `17-draw:17-cpu-renderer`.

**Done when.**

- [x] `zui_testing.expectRendererConforms` passes through the renderer
  on Direct3D 12 (a GPU and WARP), OpenGL and OpenGL ES, compared with
  the CPU reference within `zui_testing.reference_tolerances` at scales
  of 1, 1.25, 1.5 and 2, backdrop blurs and materials included
- [x] a build naming two backends starts the second when the first
  fails, and its report names the first's error
- [x] the tour (`--frames 300 --cycle 30` and `--visit-every-screen 30`)
  and the test card (`--frames 6`) run on the Windows host in Debug and
  ReleaseSafe with no `zui_sokol` in their module graph, ending with no
  overflow and their diagnostics ok
- [x] the same on Wayland and X11 through OpenGL
- [x] the tour's draws and bytes uploaded a frame are counted, as
  `17-draw:05-renderers-on-draw` counted the sokol renderer's
- [x] no allocation after `init`, checked by a test that draws every
  scene of the test card with an allocator that fails after it
- [x] with no backend starting, the CPU renderer draws and the renderer
  says why each backend failed
- [x] no target of `hosts/native/` names `zui_sokol`

**Waits for** `18-gpu:03-direct3d` (its window swapchain, for slice 2;
slice 1 needs only what is done: `18-gpu:01-contract`,
`17-draw:04-conformance-on-the-reference`,
`19-present:02-the-app-loop`), `18-gpu:04-opengl` (done for slice 3),
`17-draw:17-cpu-renderer` (slice 5).

**Spec.** §3.2, §16.2, §16.4, §16.8.

**Status.** Slices 1 to 5 done, every *Done when* met; the fallback's
run on the Windows host waits on Windows, under
`17-draw:17-cpu-renderer`. `renderers/gpu/`, the module
`zui_gpu_renderer`, draws `offscreen` surfaces in `.sdr` and
`.scrgb_fp16` (a half-float texture) through `zui_gpu.Gpu`, with images
(`makeImage`, `updateImage`, `destroyImage`), materials by their
pipeline when the frame's colors and output are
`Options.material_target`'s and as counted fallbacks otherwise, the
glyph atlas written only when it changed, and backdrop blurs through the
blur's two pipelines. Its tests start Direct3D 12 after a recording
backend made to fail, the report reading
`direct3d12 started, after recording failed with error.DriverMissing`,
and draw every scene of the test card within the approved images'
tolerance with an allocator that fails after `init`, none failing.

Slice 2 presents to Win32 windows. `zui_surfaces` is `offscreen` and the
native windows a backend named presents to, `win32` alone so far. The
window `init` is given gets its swapchain there, each later one at
`zuiAttachSurface`, freed at `zuiDetachSurface`, in the table of
`max_surfaces` reserved at `init`. Every frame is drawn into the
surface's texture and copied into the swapchain by the present pipeline
in a pass of its own, an `.scrgb_fp16` window's at the monitor's SDR
white, read from Windows' display configuration at most every half
second. A swapchain is resized, or made again for another format, before
a frame of another size is drawn, so the frame acknowledges the size the
host gave; a present that returns `error.OutOfDate` resizes the
swapchain, executes the frame's passes again and presents once more,
counted in `presents_out_of_date`; `SurfaceLost` and `DeviceLost` are
returned. A Win32 swapchain is always premultiplied, as the host lays
its system material behind the window without saying so. `readOffscreen`
became `readFrame`, which reads any surface's last frame, and
`swapchainOf` names a window's swapchain. Its `conformance` step, with
the debug layer and no validation error, on an NVIDIA GeForce RTX 2060
SUPER and on WARP (`ZUI_DIRECT3D12_ADAPTER=warp`): the renderer suite at
a scale of 1 with backdrop blurs and materials drawn and none lowered;
against the CPU reference at scales of 1, 1.25, 1.5 and 2, offscreen and
presented to a Win32 window never shown, resized to each frame, in
`.sdr` and `.scrgb_fp16`, the largest differences the same in both, in
levels: 2, 2, 2, 2 in `.sdr` on either adapter, and 0.39, 1.33, 0.39,
0.39 in `.scrgb_fp16` on the GPU and 0.39 at every scale on WARP; a
second window, in scRGB, attached, drawn and detached and the first
resized, with an allocator that fails after `init` and none failing; the
swapchain read back after two presents, holding the frame the present
pass copied, an scRGB one's white at 3.5 times scRGB's 1.0 on this
monitor; and a window resized behind the renderer's back answered by one
more present, and one destroyed returning `error.SurfaceLost`.

The native host's `tour` and `test-card` draw through it on Windows:
`hosts/native/examples/window_renderer.zig` picks the renderer, the GPU
renderer on Windows and the sokol renderer on Linux, and
`windowRenderer` in `hosts/native/build.zig` adds its package, so the
two executables' compile lines for Windows name `zui_gpu_renderer` and
no `zui_sokol` (`zig build tour test-card --verbose`). On Windows 11
with the RTX 2060 SUPER, the tour's `--frames 300 --cycle 30` and
`--visit-every-screen 30` (420 frames) and the test card's `--frames 6`
end in Debug and in ReleaseSafe with 0 layer overflows, 0 glyph atlas
overflows and their diagnostics ok, and `smoke` passes. The host's
`conformance` draws through no renderer, so it is unchanged. The Harbour
map draws its materials as their fallbacks, as `zui_gpu.Material` offers
no patterns. The tour, `--frames 300 --cycle 30` in Debug at 1440 × 900,
counted from `Renderer.last_frame`, which counts the present's draw:

| | draws, in all | most in a frame | bytes uploaded, in all | most in a frame |
|---|---|---|---|---|
| the GPU renderer, Direct3D 12 | 720 (2.4 a frame) | 6 | 51.5 MB (172 KB a frame) | 2.2 MB, the frame the atlas is uploaded |

To compile the test card on the renderer, `zui_design.hashCommands` now
hashes a non-exhaustive enum, such as `zui_gpu.Texture` in an image
handle, by its integer.

Slice 3 presents to Wayland and X11 windows through OpenGL and OpenGL
ES. `zui_surfaces` gains `wayland` and `x11` where a backend named
presents to them; the window `init` is given is `StartOptions.surface`,
so OpenGL starts on that window's EGL display. A Wayland or X11 window
keeps its alpha only when its surface says `transparent`; Win32's stays
premultiplied always. OpenGL's window holds its rows from the bottom up,
so the present pass's `DrawUniforms.rows_count_up` is set for a window
on OpenGL, OpenGL ES or WebGL 2: without it every window's frame was
presented upside down, which the presented-frame test caught. OpenGL
presents `.sdr` windows alone, so an `.scrgb_fp16` window is refused
with the backend's `error.SurfaceUnsupported` and its reason, from
`zuiAttachSurface` or `zuiSubmit`, and the window is drawn again once
asked in `.sdr`; the Linux host offers `.sdr` alone, so `zui_app` never
asks for one.

The renderer's tests now run on each backend `Default` names on the
target. `zig build test` draws every scene of the test card through the
renderer on OpenGL and OpenGL ES with an allocator that fails after
`init`, each within its approved image's tolerance. `conformance`
(`src/conformance.zig`, its windows opened by
`src/conformance_windows.zig` through `libwayland-client.so.0` and
`libX11.so.6` at run time, every wait bounded at 5 s, the Wayland and
X11 parts a copy of `gpu/gl/src/conformance.zig`'s, with a second window
on one connection and an X11 resize added) reruns every time, and runs
the renderer suite offscreen with backdrop blurs and materials, none
lowered; against the CPU reference at scales of 1, 1.25, 1.5 and 2,
offscreen in `.sdr` and `.scrgb_fp16` and presented to a Wayland surface
with no role, or with `ZUI_HOST_BACKEND=x11` an X11 window never mapped,
resized to each frame; a second window attached, drawn and detached and
the first resized, with an allocator that fails after `init`; the
present pass's copy read back from the window's back buffer before its
present, upright and equal to the frame; and an scRGB window refused.
The largest differences, in levels, at scales of 1, 1.25, 1.5 and 2, the
same through OpenGL and OpenGL ES and on Wayland and X11:

| | offscreen `.sdr` | offscreen `.scrgb_fp16` | a window, `.sdr` |
|---|---|---|---|
| NVIDIA GeForce RTX 2060 SUPER, its driver | 2, 2, 2, 2 | 0.39, 1.33, 0.39, 0.39 | 2, 2, 2, 2 |
| Mesa's llvmpipe (LLVM 23.1.3) | 2, 2, 2, 2 | 0.63, 0.39, 0.39, 0.66 | 2, 2, 2, 2 |

The native host's `tour` and `test-card` draw through it on Linux too:
`WindowRenderer` is the GPU renderer on every OS, and `windowRenderer`
no longer declares sokol for them, so their Linux compile lines name
`zui_gpu_renderer` and no `zui_sokol`. On Hyprland and on Xwayland
(`ZUI_HOST_BACKEND=x11`), with the RTX 2060 SUPER in Debug and
ReleaseSafe and with llvmpipe in ReleaseSafe, OpenGL starting each time,
the tour's `--frames 300 --cycle 30` and `--visit-every-screen 30` (420
frames) and the test card's `--frames 6` end with 0 layer overflows, 0
glyph atlas overflows and their diagnostics ok, and `smoke` passes. The
tour, `--frames 300 --cycle 30`, its window at the size Hyprland's
tiling gave it:

| | draws, in all | most in a frame | bytes uploaded, in all | most in a frame |
|---|---|---|---|---|
| the GPU renderer, OpenGL, Wayland | 720 (2.4 a frame) | 6 | 46.0 MB (153 KB a frame) | 2.2 MB, the frame the atlas is uploaded |
| the GPU renderer, OpenGL, X11 | 720 (2.4 a frame) | 6 | 46.1 MB (154 KB a frame) | 2.2 MB |

The tour's content follows its clock, so its counts vary between runs:
the first two Debug runs here, one on Wayland and one on X11, drew no
frame with a backdrop blur, 600 draws and 19.8 MB in all, and three
later Debug and ReleaseSafe runs 720.

`init` returns `error.NoBackendStarted` with the report until slice 5.
`card_drawing.zig` stays in `gpu/direct3d/` and `gpu/gl/`, whose own
tests still draw through it.

Slice 4 moves every other target of `hosts/native/` to the GPU renderer
through `examples/window_renderer.zig`: the review, the profile viewer,
`theme`, `services`, `title-bar`, `many-windows`, `material`, and on
Windows `remote`, `hdr` and `accessible`, the four that kept a renderer
of their own (`services`, `title-bar`, `many-windows`, `accessible`) now
using `WindowRenderer`. `terminate-check`, `capture`, `scrgb_capture`
and `check_watchdog` never drew through sokol. `windowRenderer` in
`build.zig` is the one place a target takes its renderer,
`sokolDeclaring` and the `zui_sokol` entry of `build.zig.zon` are gone,
and `zig build check` builds for the host, `x86_64-windows` and
`aarch64-macos`. Only the unused `examples/sokol_renderer.zig` still
names `zui_sokol`, which `18-gpu:08-retire-sokol` deletes. What the
targets used of sokol had an equivalent: the review's workbench makes
its images with the renderer's `makeImage` (the new image shown before
the old is destroyed, a failure leaving the slot as it was) where it
made sokol_gfx images and a sampler, and `material`'s check calls
`Renderer.presentsAlpha`, new, which says whether a window's swapchain
was made to keep its alpha, as its surface asked (and always on Win32);
the backend's own answer that its display has an alpha configuration is
not reachable through the contract, so the check sees only what was
asked, recorded in ARCHITECTURE.md §7. The conformance suite asserts it
for a second window before attach, attached and detached.

On Hyprland (Wayland) and on Xwayland (`ZUI_HOST_BACKEND=x11`), the RTX
2060 SUPER's OpenGL, Debug: `smoke` passes on both (theme restyled in
4.6 ms; the tour's 420 frames and the test card's 6 with 0 layer
overflows, 0 glyph atlas overflows and diagnostics ok; the test card's
script; the review's 30 frames; the profile viewer's 7 screens of 10
frames, 0 allocations after opening); `services`, `title-bar`,
`many-windows` and `material` with `--check` pass on both,
`material --frames 30` on Wayland, and the review's workbench
(`--workbench Button --design`, `--frames 60`) passes on both,
`--measure-restyle 10` on Wayland at a median of 14.4 ms and 15.0 ms at
most from save to the frame that showed it (the review's 50 ms bar).
`zig build test` and `conformance` in `hosts/native/` (Wayland, and X11)
and `renderers/gpu/`'s `check`, `test` and `conformance` on both display
servers pass. `hdr`, `accessible` and `remote` run on Windows alone and
were compiled for `x86_64-windows`, not run.

Slice 5 is the fallback. `renderers/gpu/` names `renderers/cpu/` by path
and imports `zui_cpu_renderer`. When `Gpu.start` returns
`error.NoBackendStarted`, `init` starts `Renderer.CpuRenderer`
(`zui_cpu_renderer.RendererWith` the renderer's scene capacities and
`max_images` slots) on the same `setup`, and logs a warning naming the
CPU renderer and the report:
`drawing through the CPU renderer: no backend started: opengl failed with error.NoSuitableAdapter, opengl_es failed with error.NoSuitableAdapter`.
`drawing_through` (`.nothing`, `.gpu_backend`, `.cpu_renderer`) says
which draws. `zuiSubmit`, `zuiAttachSurface`, `zuiDetachSurface`,
`makeImage`, `updateImage`, `destroyImage`, `presentsAlpha`,
`glyphOverflows` and `readFrame` go to it, its `diagnostics` becoming
the renderer's; materials and backdrop blurs are drawn as the reference
draws them, as fallbacks and tints, counted. The GPU path's scene memory
and tables are now reserved after a backend starts, and the CPU
renderer's only when it is taken, so neither is held for nothing.
`ZUI_GPU_BACKENDS=none` (`src/backend_switch.zig`, read through `getenv`
where libc is linked and `GetEnvironmentVariableW` on Windows) keeps
`init` from trying any backend, saying
`every GPU backend switched off by ZUI_GPU_BACKENDS=none`, on every OS.
`zui_cpu_renderer` gained `presentsAlpha` and `glyphOverflows` for it.
`backend_under_test.initOrSkip` treats a test's backend falling back as
not started.

`zig build test` (13 and 4 tests) now checks that a renderer whose two
recording backends fail draws through the CPU renderer, its report
`no backend started: recording failed with error.DriverMissing, opengl failed with error.FeatureMissing`,
and that a build naming only a recording backend made to fail draws
every scene of the test card offscreen through it, each identical to its
approved image pixel for pixel, with an allocator that fails after
`init` and none failing. `conformance` (10 tests) adds the same with
`ZUI_GPU_BACKENDS=none` set for `init`, presented into a Wayland surface
with no role and, with `ZUI_HOST_BACKEND=x11`, an X11 window never
mapped, each scene read back from the memory the compositor or X server
reads identical to its approved image, all six presented.

With `ZUI_GPU_BACKENDS=none`, on Hyprland and on Xwayland, in Debug and
ReleaseSafe, the native host's tour (`--frames 300 --cycle 30`, and
`--visit-every-screen 30`, 420 frames) and test card (`--frames 6`) log
`drawing through the CPU renderer`, end with 0 layer overflows, 0 glyph
atlas overflows and their diagnostics ok, and log
`the CPU renderer drew 300 frames` (420, 6) when they stop. With EGL
given no vendor
(`__EGL_VENDOR_LIBRARY_FILENAMES=/nonexistent/vendor.json`), the test
card on Wayland and on X11 starts the CPU renderer by itself, OpenGL and
OpenGL ES failing with `error.NoSuitableAdapter`, and ends the same. The
tour's window, tiled by Hyprland to 3440 × 1440, is drawn at about 0.39
s a frame in Debug and 0.1 s in ReleaseSafe on the i9-10900K (other
builds running). Twice in Debug on Wayland the tour ended early, at 40
and 266 frames, its window closed with no error logged, which no rerun
repeated (three more Debug runs drew 300, 300 and 420); the window is
shown on the owner's desktop, and a click on its title bar's close
button would end it so. `check` passes for Linux, `x86_64-windows` and
`aarch64-macos`, in `renderers/gpu/` and `hosts/native/`; the Windows
host's run with every backend made to fail waits on Windows.
