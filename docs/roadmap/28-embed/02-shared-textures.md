## 28-embed:02-shared-textures — Textures shared on one device

A producer on zui's GPU device, on any thread, draws into a stream's
textures, and zui shows the newest without waiting.

**Grounding** (at `9647de6`). As `28-embed:01-embedding-in-spec`'s.

**Plan.** `zui_gpu`'s ring of textures and fences for a stream, on every
backend: the producer acquires a texture, draws, and releases it with a
fence; the renderer samples the newest whose fence has passed, never one
the producer holds. A CPU producer writes pixels into the ring, which
the backend uploads. The conformance suite checks the ring's order on
the recording backend and on each real one. It also builds what SPEC.md
§16.9 puts in the core and the drawing stage, since this is the first
path to show a stream: `Config.stream_paths`, `Limits.max_streams`,
`ui.stream` and its `stream` command, `ui.streamInput`, the renderer
contract's stream calls in `checkRenderer` with the compile-error cases
of §16.9.8, the renderer publishing each stream's placement to its
producer from the frame's `stream` command, the scene builder's image of
a stream's texture entry and its hole with `replace` blending on the CPU
reference, `zui_draw.Diagnostics.streams`, and, on the GPU contract,
`zuiNativeDevice`, `zuiNativeTexture` and a `TextureRing` that never
lends a texture a frame in flight samples. The placements in
`HostRequests.streams` and `Environment.stream_layers` change the
record, so they wait for `20-input:02-core-modules-adopt`, which adopts
the record's new shape, and are filled by
`28-embed:04-compositor-layers`, the first item that needs a host to
read them. The content-stream part of the application loop (moved from
`19-present:02-the-app-loop`, which is done and stays satisfied in
*Waits for*) is built here: a renderer's streams are made and destroyed
on the thread that submits, through the session when that is a render
thread; each layer `zuiApply` placed or removed is handed from the
host's `zuiStreamSurface` to the renderer's before the frame that shows
it is submitted; and a wake from a stream's finished frame draws at the
next display frame, not at once.

**Done when.**

- [ ] on every backend, a producer that stalls for a second leaves the
  UI's frame times unchanged, and the element shows its last frame
- [ ] the reference renderer and each backend draw a stream with a clip,
  a rounded corner and a transform as they draw an image
- [x] `zui_app` makes and destroys a renderer's streams on the thread
  that submits, hands each placed layer to the renderer before the frame
  that shows it, and draws a stream's wake at the next display frame

**Waits for** `28-embed:01-embedding-in-spec`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`.

**Spec.** The content stream's section, §16.

**Status.** Built, waiting on CI. Slice A is done: streams in the core,
the drawing stage and the CPU renderer. The core has the vocabulary of
§16.9, `ui.stream` and its command, `ui.streamInput`,
`Limits.max_streams`, `zui.streamPlacementOf` and the renderer's rules
of §16.9.8; `zui_draw` draws a stream's texture entry and the hole of a
layer below, and lists each stream in `Diagnostics.streams`. The
reference draws a stream under a clip, a rounded corner and a transform
exactly as the same image, and on the CPU renderer a producer thread
that stalls leaves the element on its last frame. No scenario of core's
`zig build counts` changed; in `draw/`, building 4,096 boxes takes 1.47%
more instructions and 1,000 texts 0.51%.

Slice B is built: streams on the GPU and in the application loop. The
recording backend, OpenGL, OpenGL ES, Vulkan and Direct3D 12 share
textures with a producer on another thread; the GPU renderer shows them
and pixels copied from the processor; and `zui_app` makes and destroys
streams on the thread that submits, hands over layers and draws a
stream's wake at the next display frame. On OpenGL, OpenGL ES and Vulkan
a stream under a clip, a rounded corner and a transform is drawn as the
same image, within `zui_testing.reference_tolerances`, and there and on
the recording backend a producer that stalls for a second leaves the
frame times unchanged and the element on its last frame.

The first two boxes wait for Direct3D 12, whose tests are written but
run only on Windows: in CI's WARP jobs, check `gpu/direct3d`'s producer
suite and `renderers/gpu`'s stream tests.

**What a stream's new frame costs an idle window,** for *A frame for a
stream's new frame alone* in `docs/roadmap/decisions.md`: processor
time, medians of 300 frames of the test card's first scene, in
ReleaseFast on an RTX 2060 SUPER, outside benchmarking mode, so
indications only. The GPU's own time was not measured.

| | Declaring and laying out | `zuiSubmit` | Besides, copying a 512 × 512 frame of pixels |
|---|---|---|---|
| Vulkan | 26 µs | 49 µs | 59 µs |
| OpenGL | 27 µs | 89 µs | 78 µs |

Drawing the last scene again would save only the first column, under
0.1% of a processor at 30 frames a second, so the planned option is
taken: a whole frame.

**Choices the owner may want to change.** Four were taken by the run's
orchestrator while the owner was away: `Start(App).streams` with its
bounded wait for a render thread; `zui_gpu.NativeDevice`, a union of
each API's objects as integers, made only when `StartOptions.sharing`
asks; what a GPU producer leaves in its texture, with the half-texel
limit (SPEC.md §16.9.4); and `zui.StreamLayers` with
`HostCapabilities.stream_layers` here, ahead of `28-embed:04`. Building
them added `zuiNativeFence` and `zuiProducerFinished` to the GPU
contract, for OpenGL's sync object a frame; `TextureUse.drawn_into`;
`zui_gpu_renderer.Options.streams`, whose default shows `.cpu` producers
alone, `on_device` and `layers_below` asking for the rest; and
`zui_app`'s `.stream_path` notice. When the device is made again, a
stream on it is closed and must be made again.
