## 18-gpu:03-direct3d — Direct3D

Windows draws through zui's own backend.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-01: One call owns the device, the swapchain, presentation and the
  drawing.** The renderer contract is `zuiSubmit(surface, frame)` and
  `zui_surfaces` (SPEC.md §16.2). `renderers/sokol/src/renderer.zig` is
  one struct that makes the device, keeps a swapchain per window,
  tessellates, draws text and presents. An image handle is a sokol id,
  so an application calls sokol_gfx to make one
  (`renderers/sokol/src/root.zig:22`, confirmed at `29389bd`).
- **F-04: Overflow and failure in the renderer are silent.** Present and
  resize results are discarded
  (`renderers/sokol/src/composition.zig:75`, `:105`, confirmed at
  `29389bd`). There is no path for a lost device. (The audit's sokol_gl
  limits and glyph atlas `catch null` are gone since the renderer draws
  through `zui_draw`, `17-draw:05-renderers-on-draw`.)

**Plan.** Port `renderers/sokol/src/composition.c` into Zig as the
backend's swapchain: composition with alpha for system materials, and
scRGB for HDR. Handle a failed resize and a removed device as the
contract says. For content streams (SPEC.md §16.8, §16.9.7), declare
`.within_device` and `.across_processes`: fences as `ID3D12Fence` shared
by handle, textures by `CreateSharedHandle`, a direct queue of the
producer's own from `zuiNativeDevice`, the adapter's LUID in
`Capabilities.adapter`, and a swapchain for composition on a child
surface's visual. For sharing the GPU (SPEC.md §16.10), build it from
the start to make its device or take the program's through
`StartOptions.adopt`, keeping every object it makes in tables it can
free without touching the device, and to wait only on its own fences: no
wait for the queue to empty outside `zuiStop`, and a swapchain resized
after its own frames' fences alone. Its queue's priority and the memory
it reserves are `StartOptions`' (§16.10.3). Declaring `zui_tenancy` and
its calls is `31-compute:02-adopt-a-device`'s, and later items'.

**Done when.**

- [x] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite, in SDR and in scRGB

**Waits for** `18-gpu:02-shaders`,
`17-draw:04-conformance-on-the-reference`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Done: CI run 47958531169 passed the `gpu-direct3d` job and
the `renderers/gpu/` job, the renderer suite on WARP among their steps.
It started on `18-gpu:02-shaders`' slice 3, the HLSL compiled to DXBC,
while that item is still in progress (its remainder, a macOS CI run and
removing sokol-shdc, comes after Direct3D), as the owner decided on
2026-12-02. Slice 1 is done: the package `gpu/direct3d/`, the module
`zui_gpu_direct3d`, whose `Direct3D12` loads `d3d12.dll` and `dxgi.dll`
at run time and links only kernel32, picks a hardware adapter by
`StartOptions.power` at feature level 11_0 and WARP where none starts
(`ZUI_DIRECT3D12_ADAPTER=warp` forces it), reserves every object at
`zuiStart` in tables `zuiStop` frees, waits only on its own fence, and
draws offscreen; a window's swapchain is refused, saying why. Its tests
pass with the debug layer on and reporting no error, on an NVIDIA
GeForce RTX 2060 SUPER and on WARP: `zui_gpu.expectGpuConforms` with the
primitive pipeline of either color, every pipeline of the drawing stage
made from its DXBC, the present, blur and sheen checks, and every scene
of the test card within SPEC.md §16.2's tolerance (largest difference 2
levels, on a glyph's or a rectangle's interior pixel, on both adapters).
CI runs them on WARP in the `gpu-direct3d` job on `windows-latest`.
Slice 2 is done: a `win32` window's swapchain, `composition.c` ported
without its multisampled target, depth buffer and SDR white: a
flip-model swapchain of two buffers made on the backend's queue for
composition, shown through a DirectComposition device made with no
rendering device (`DCompositionCreateDevice2`), premultiplied where the
description is transparent and opaque otherwise, `rgba8_unorm` for `sdr`
and `rgba16_float` with scRGB's color space for `scrgb_fp16`;
`dcomp.dll` and `user32.dll` are opened at run time with the first, so
the module still links only kernel32. A present is `error.OutOfDate`
once the window's client size differs from its size when the swapchain
was made or last resized, `error.SurfaceLost` once the window is gone,
and `DeviceLost` on a removed device; a resize waits for its own
buffers' last executes and presents alone, and one DXGI refuses keeps
the old size. Its `conformance` step draws into a Win32 window that is
never shown, with the debug layer on and reporting no error, on the RTX
2060 SUPER and on WARP: `zui_gpu.expectGpuConforms` on the window, a
transparent swapchain's alpha kept through a resize, an scRGB swapchain
holding the present pass's half floats, `OutOfDate` and `SurfaceLost`,
and every scene of the test card within SPEC.md §16.2's tolerance. Each
scene's largest difference is the same offscreen and in the window, on
both adapters: 2 levels, on a glyph's pixel at (53, 6) in `rest`,
`hovered`, `pressed`, `focused` and `scrolled`, and on a rectangle's
interior pixel at (80, 7) in `dialog`. The `gpu-direct3d` job runs the
step on WARP. The renderer suite of
`17-draw:04-conformance-on-the-reference` now runs through the GPU
renderer of `18-gpu:09-gpu-renderer` on Direct3D 12, on the RTX 2060
SUPER and on WARP, offscreen and presented to a Win32 window never
shown, in SDR and in scRGB, within the CPU reference's tolerances at
scales of 1, 1.25, 1.5 and 2 (largest differences 2 levels in SDR, at
most 1.33 in scRGB), so its *Done when* is met; CI runs it on WARP in
the `renderers/gpu/` job. The tour and the test card on the Windows host
with no sokol moved to that item, and `composition.c`'s removal to
`18-gpu:08-retire-sokol`. `gpu/direct3d/src/card_drawing.zig` still
copies `gpu/gl/`'s; the two give way to the renderer's tests on each
backend, and are not merged before it.
