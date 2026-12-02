## 18-gpu:01-contract — The GPU contract

`zui_gpu`: what a backend provides, checked at comptime, with nothing a
general-purpose graphics library would add.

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
  now reserved with `try` (`:135`), since `16-defects:05-glyph-atlas`,
  where at `dbdf313` it was `create(...) catch null`. Present and resize
  results are discarded (`renderers/sokol/src/composition.zig:75`,
  `:105`). There is no path for a lost device.
- **F-28: `zui_app` fixes the renderer in ways a choice at run time
  cannot use.** `contextConfig` copies one renderer type's declarations
  into the context (`core/zui_app/zui_app.zig:32`). A renderer's `init`
  takes a surface and optionally the text, with no allocator, `Io` or
  preference (`:647`, `:1232`). `zui_render_thread` is a comptime
  constant (`:750`). Lowering is decided at comptime alone (SPEC.md
  §13.3). A host holds four windows in fixed slots, the owner's choice
  over a comptime parameter (`roadmap/decisions.md`).
- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`roadmap/14-macos.md`), and Metal with it. None of this was audited,
  since there is no code.

It carries D-03 (*One drawing stage*), D-04 (*Lowering at run time too*)
and D-17 (*macOS and Metal*), under *Made* in `roadmap/decisions.md`.

**Plan.** A device; a swapchain for each surface; buffers; textures that
update in part and can be drawn into; a fixed list of pipelines made at
`init`; passes; scissor; read-back, which conformance needs; a report of
what this device can do; a signal that the device was lost. A renderer
names a set of backends at comptime, only those compile, and the first
that starts at run time is used. Images and materials become zui's
handles. The contract is written with Metal's and WebGPU's models beside
Direct3D's and Vulkan's, so none has to be bent to fit later. It leaves
room for the content streams of `28-embed:01-embedding-in-spec`: a ring
of textures another thread draws into, fences that say when each is
finished, and textures and fences exported to and imported from another
process by handle.

**Done when.**

- [ ] the contract is in SPEC.md §16, with `zui.checkGpu`, exact
  messages and a compile-error case for each
- [ ] a recording backend passes a conformance suite for the contract,
  with no GPU
- [ ] a renderer built with two backends starts the second when the
  first fails, shown by a test
- [ ] an application makes an image and a material without naming any
  backend's types
- [ ] the contract can express a texture drawn on another thread or in
  another process and a fence for it, as `28-embed:01-embedding-in-spec`
  needs, though no backend implements them yet

**To settle.** Direct3D 11 or 12 as the Windows backend; default: 12,
with today's Direct3D 11 code as the bridge until it passes.

**Waits for** `17-draw:02-scene-builder`.

**Spec.** §3.1, §13.6.2, §16.8.

**Status.** Done. SPEC.md §16.8 states the contract;
`zui.checkGpu(Backend, zui_gpu)` checks it, the vocabulary passed in
since the core cannot import `gpu/`, with twelve compile-error cases in
core pinning its messages. The package `gpu/` holds `zui_gpu`: the
vocabulary, `Gpu(backends)`, which keeps the first backend that starts
and reports each attempt's API and outcome, hands out handles from
tables reserved at start, refuses and counts what is past a capacity and
remembers a lost device; `Image` and `Material` as zui's handles;
`TextureRing`, `Shareable` and `SharedHandle` for content drawn
elsewhere; the conformance suite `expectGpuConforms`; and `Recording`, a
backend with no GPU that passes it. 16 tests pass in Debug, ReleaseSafe,
ReleaseFast and on x86-linux, and `check` compiles them for
`wasm32-freestanding` and `x86_64-windows`. *To settle* is settled on
its default: Direct3D 12 is the Windows backend, the sokol renderer's
Direct3D 11 its bridge. The scene builder now makes a material a batch
of its own on a device with `zui_draw.Device.materials`, as §13.6.2
says, naming its command in `Batch.material_command`, and lowers it on
the CPU reference, whose hashes and approved images are unchanged. What
remains for others: for F-28, `19-present:01-contract` and
`19-present:02-the-app-loop` give `zui_app` a renderer whose `init`
takes an allocator and its backends' options, whose render thread is
known only once a backend starts (each backend's `zui_render_thread`),
and whose `zui_draw.Device` comes from `Capabilities`, in place of
`contextConfig` copying one renderer type's declarations and
`zui_render_thread` being a comptime constant.
