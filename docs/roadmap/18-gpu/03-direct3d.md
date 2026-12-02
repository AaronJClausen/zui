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
  (`renderers/sokol/src/root.zig:21`).
- **F-04: Overflow and failure in the renderer are silent.** sokol_gl is
  set up for 524,288 vertices and 16,384 commands
  (`renderers/sokol/src/renderer.zig:136`) and nothing reads its error,
  so the rest of a frame past either is not drawn. The glyph atlas is
  `create(...) catch null` (`:139`), so text disappears if it fails.
  Present and resize results are discarded
  (`renderers/sokol/src/composition.zig:75`, `:105`). There is no path
  for a lost device.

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

- [ ] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite, in SDR and in scRGB
- [ ] the tour and the test card run on the Windows host with no sokol
  in the build
- [ ] `composition.c` is gone, and the repository's only C is what
  `12-font-system:02-own-face` removes

**Waits for** `18-gpu:02-shaders`,
`17-draw:04-conformance-on-the-reference`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.
