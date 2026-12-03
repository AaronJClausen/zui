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

- [ ] `zui_testing.expectRendererConforms` passes through the renderer
  on Direct3D 12 (a GPU and WARP), OpenGL and OpenGL ES, compared with
  the CPU reference within `zui_testing.reference_tolerances` at scales
  of 1, 1.25, 1.5 and 2, backdrop blurs and materials included
- [ ] a build naming two backends starts the second when the first
  fails, and its report names the first's error
- [ ] the tour (`--frames 300 --cycle 30` and `--visit-every-screen 30`)
  and the test card (`--frames 6`) run on the Windows host in Debug and
  ReleaseSafe with no `zui_sokol` in their module graph, ending with no
  overflow and their diagnostics ok
- [ ] the same on Wayland and X11 through OpenGL
- [ ] the tour's draws and bytes uploaded a frame are counted, as
  `17-draw:05-renderers-on-draw` counted the sokol renderer's
- [ ] no allocation after `init`, checked by a test that draws every
  scene of the test card with an allocator that fails after it
- [ ] with no backend starting, the CPU renderer draws and the renderer
  says why each backend failed
- [ ] no target of `hosts/native/` names `zui_sokol`

**Waits for** `18-gpu:03-direct3d` (its window swapchain, for slice 2;
slice 1 needs only what is done: `18-gpu:01-contract`,
`17-draw:04-conformance-on-the-reference`,
`19-present:02-the-app-loop`), `18-gpu:04-opengl` (done for slice 3),
`17-draw:17-cpu-renderer` (slice 5).

**Spec.** §3.2, §16.2, §16.4, §16.8.

**Status.** In progress: slice 1 done. `renderers/gpu/`, the module
`zui_gpu_renderer`, draws `offscreen` surfaces in `.sdr` and
`.scrgb_fp16` (a half-float texture) through `zui_gpu.Gpu`, with images
(`makeImage`, `updateImage`, `destroyImage`), materials by their
pipeline when the frame's colors and output are
`Options.material_target`'s and as counted fallbacks otherwise, the
glyph atlas written only when it changed, and backdrop blurs through the
blur's two pipelines; every surface's state sits in a table of
`max_surfaces` reserved at `init`, so windows are an addition. Its
`conformance` step passes the renderer suite on Direct3D 12 with the
debug layer and no validation error: at a scale of 1 with backdrop blurs
and materials drawn and none lowered, and against the CPU reference at
scales of 1, 1.25, 1.5 and 2, in `.sdr` and `.scrgb_fp16`. The largest
difference from the reference, in levels, at the four scales: on an
NVIDIA GeForce RTX 2060 SUPER, 2, 2, 2, 2 in `.sdr` and 0.39, 1.33,
0.39, 0.39 in `.scrgb_fp16`; on WARP (`ZUI_DIRECT3D12_ADAPTER=warp`), 2,
2, 2, 2 and 0.39, 0.39, 0.39, 0.39. Its tests start Direct3D 12 after a
recording backend made to fail, the report reading
`direct3d12 started, after recording failed with error.DriverMissing`,
and draw every scene of the test card within the approved images'
tolerance with an allocator that fails after `init`, none failing.
`init` returns `error.NoBackendStarted` with the report until slice 5.
Waiting on Linux: the same suite through OpenGL and OpenGL ES, which
`Default` names there and `check` compiles for x86-64 Linux but which
has not run. `card_drawing.zig` stays in `gpu/direct3d/` and `gpu/gl/`
until the renderer's tests replace it on each backend. Next, slice 2,
Windows' windows.
