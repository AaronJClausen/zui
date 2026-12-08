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
- [ ] `zui_app` makes and destroys a renderer's streams on the thread
  that submits, hands each placed layer to the renderer before the frame
  that shows it, and draws a stream's wake at the next display frame

**Waits for** `28-embed:01-embedding-in-spec`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`.

**Spec.** The content stream's section, §16.

**Status.** In progress. Slice A is done: streams in the core, the
drawing stage and the CPU renderer. The core has the vocabulary of
§16.9, `ui.stream` and its command, `ui.streamInput`,
`Limits.max_streams`, `zui.streamPlacementOf` and the renderer's rules
of §16.9.8; `zui_draw` draws a stream's texture entry and the hole of a
layer below, and lists each stream in `Diagnostics.streams`. The
reference draws a stream under a clip, a rounded corner and a transform
exactly as the same image, and on the CPU renderer a producer thread
that stalls leaves the element on its last frame. No scenario of core's
`zig build counts` changed; in `draw/`, building 4,096 boxes takes 1.47%
more instructions and 1,000 texts 0.51%.

Slice B is next: `contextConfig` copying `zui_stream_paths`, the rest of
`zui_app`'s part, `zuiNativeDevice`, `zuiNativeTexture` and the ring of
textures on every backend, ordered by `zui.StreamRing`, whose
`holdNewest` asks whether a frame's fence has passed, and the GPU
renderer's streams, whose `pixels_copied` can take its frames from
`zui_draw.PixelStreams`.
