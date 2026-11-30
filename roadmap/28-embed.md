# 28-embed: Content drawn elsewhere

Stage 28 of SPEC.md §21, added after the platform plan at the owner's
request of 2026-11-27: an element whose pixels another thread, process
or GPU queue draws, placed by zui's layout and composited without either
side waiting for the other, such as a game's minimap drawn on its own
schedule over the game's own frame. All three ways of compositing it are
supported, chosen by what the platform offers: a texture shared on one
GPU device, GPU memory shared between processes, and a layer the
system's compositor combines.

**Done when:** a sample draws a minimap from a producer on another
thread and from another process, in an element of a zui layout over a
game's frame, each through every path its platform has; the UI's frame
time is unchanged while the producer stalls or runs at another rate; and
which path each element took is reported in `Diagnostics`.

**Status.** In progress: the spec is written
(`28-embed:01-embedding-in-spec`, SPEC.md §16.9); no path is built.

## Items

| Item | Status |
|---|---|
| `28-embed:01-embedding-in-spec` Content drawn elsewhere, in the spec | done |
| `28-embed:02-shared-textures` Textures shared on one device | not started |
| `28-embed:03-across-processes` GPU memory shared between processes | not started |
| `28-embed:04-compositor-layers` Layers the system composites | not started |
| `28-embed:05-minimap-sample` The minimap sample | not started |

The three paths, and what each costs:

- **A texture on the same device.** The producer draws into a ring of
  textures it owns and marks each finished one with a fence; the
  renderer samples the newest finished texture when it draws, and the
  one before when none is newer. One copy-free sample in zui's frame;
  clips, rounded corners, transforms and effects apply as to an image.
  Needs the producer on zui's GPU device.
- **GPU memory shared between processes.** The same ring, its textures
  and fences exported by the producer's process and imported by zui's:
  DXGI shared handles on Direct3D, external memory and semaphores
  (dma-buf and sync files on Linux) on Vulkan and OpenGL, IOSurface on
  Metal. Composited as the first path. Needs both processes on one
  adapter.
- **A layer the system composites.** The producer presents to a surface
  of its own, which the host places in the window as a Wayland
  subsurface, a DirectComposition visual, a sublayer of a
  `CAMetalLayer`'s, or an element over the canvas in a browser. Neither
  side waits for the other and the producer keeps its own rate, and a
  layer can go to a hardware plane. It lies wholly above or below zui's
  surface, so zui's clips, corners and effects do not apply to it; the
  host keeps its position in step with the layout's.

---

## 28-embed:01-embedding-in-spec — Content drawn elsewhere, in the spec

SPEC.md states the element, the producer's side, the three paths and how
one is chosen.

**Grounding** (at `9647de6`). `Config.CustomData` gives an element a
payload its renderer draws itself, "e.g. a 3D viewport's camera"
(SPEC.md §4), as a `custom` command that is a batch boundary handing the
command to the renderer (SPEC.md §13.6's table, `:1842`); it runs inside
the renderer's frame, so what it draws is drawn when zui draws. An
`image` carries the renderer's `ImageHandle`, fixed when the frame is
declared (SPEC.md §13.1). The GPU contract (`18-gpu:01-contract`) and
the present contract (`19-present:01-contract`) are not yet written; the
Linux host already draws a title bar in a Wayland subsurface
(`hosts/native/linux/title_bar.zig`).

**Plan.** A content stream, made by the application with the renderer
and named by an id; an element that shows a stream, declared as an image
is, whose newest finished frame the renderer takes when it draws, so
declaring never waits on the producer. Each frame reports every stream's
placement in pixels, its clip and its scale, which a producer reads to
draw at the right size, one frame late at worst, and with which the host
places a layer. Input on the element is the application's, in the
element's coordinates, to pass on. The paths, in the order a renderer
tries them for an element: a layer when the element needs no clip,
corner or effect that a layer cannot keep and the host can make one, and
the stream asks for one; then a shared texture; then shared memory
between processes; and for a producer on the CPU, pixels copied into a
texture. The path taken, and why, is in `Diagnostics`. Write what the
GPU contract and the present contract must provide, and add it to their
items if they are not yet done.

**Done when.**

- [x] SPEC.md states the stream, the element, the placement report, the
  producer's side and the order of the paths, with each contract mistake
  a compile error
- [x] the GPU and present contracts provide what each path needs

**To settle.** Whether a stream is a kind of `ImageHandle` or an element
content of its own; default: an element content of its own, so a
renderer that has no streams is checked to have none.

**Waits for** `18-gpu:01-contract`, `19-present:01-contract`.

**Spec.** §4, §10, §13, §16; the content stream's section, §16.9,
written by this item.

**Status.** Done. SPEC.md §16.9 states content streams: a stream made
with the renderer and named by a `StreamId`, its texture path chosen
then by the producer's kind and the device (§16.9.1); `ui.stream`, an
element content of its own with a `stream` base command that exists only
when `Config.stream_paths`, copied from the renderer's
`zui_stream_paths`, names a path (§16.9.2); `StreamPlacement`, each
frame's placement of each stream in the window's pixels with its clip,
scale, pixel size, path and why it is not a layer, in
`HostRequests.streams`, which the core decides from
`Environment.stream_layers` and the element (§16.9.3); the producer's
side, a ring it acquires from and finishes into, which never waits and
returns null when every frame is held, for a producer on the GPU, on the
CPU and in another process (§16.9.4); `ui.streamInput`, input in the
element's coordinates for the application to pass on (§16.9.5); the
paths in order, `layer`, `texture_on_device`,
`texture_across_processes`, `pixels_copied`, with the path taken and why
in each placement, `zuiStreamReport` and `zui_draw.Diagnostics.streams`
(§16.9.6); what the renderer, GPU and present contracts provide for each
(§16.9.7); and the compile-error message of each mistake (§16.9.8). §4,
§5.1, §7.2, §7.3, §10.1, §11.1, §13.1, §13.6.2, §13.6.3, §13.6.5, §16.2,
§16.3, §16.4 and §16.8 follow, and §22 gains whether a stream's new
frame needs a whole frame declared. The *To settle* took its default,
recorded under *Made* in `roadmap/decisions.md`. What the GPU and
present items not done must build for it is in the Plans of
`18-gpu:02-shaders` to `18-gpu:07-webgpu`, `19-present:02-the-app-loop`,
`19-present:04-loss-and-resize` and `19-present:05-damage`. Markdown
only; no code changed.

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
record, so they wait for `20-input:02-core-and-modules-adopt`, which
adopts the record's new shape, and are filled by
`28-embed:04-compositor-layers`, the first item that needs a host to
read them.

**Done when.**

- [ ] on every backend, a producer that stalls for a second leaves the
  UI's frame times unchanged, and the element shows its last frame
- [ ] the reference renderer and each backend draw a stream with a clip,
  a rounded corner and a transform as they draw an image

**Waits for** `28-embed:01-embedding-in-spec`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`.

**Spec.** The content stream's section, §16.

**Status.** Not started.

## 28-embed:03-across-processes — GPU memory shared between processes

A producer in another process draws into a stream's textures, shared by
handle, and zui shows them as it shows a stream of its own.

**Grounding** (at `9647de6`). As `28-embed:01-embedding-in-spec`'s. The
wire carries frames between native processes (D-13 under *Made* in
`roadmap/decisions.md`), not pixels.

**Plan.** The ring's textures and fences exported and imported by
handle: DXGI shared NT handles and shared fences on Direct3D 12;
`VK_KHR_external_memory` and `VK_KHR_external_semaphore` with dma-buf
and sync files on Linux, and the same through `EXT_memory_object` and
`EXT_semaphore` on OpenGL; IOSurface for Metal, when macOS is taken up.
A small library the producer links opens the handles of
`zuiExportStream` that the application passes over a socket or pipe of
its own, and the stream reports a producer that went away.
`Capabilities.adapter` is compared before anything is imported. Where
the adapters differ, the stream falls back to pixels in shared memory,
reported.

**Done when.**

- [ ] a producer process draws into an element on Windows and on Linux,
  and killing it leaves the element on its last frame and reports the
  loss
- [ ] two processes on different adapters fall back and say so

**Waits for** `28-embed:02-shared-textures`, `18-gpu:06-vulkan`.

**Spec.** The content stream's section, §16.

**Status.** Not started.

## 28-embed:04-compositor-layers — Layers the system composites

A stream can be a surface of its own, which the host places in the
window at its element's bounds, and the system's compositor combines.

**Grounding** (at `9647de6`). The Linux host makes a subsurface for its
title bar (`hosts/native/linux/title_bar.zig`); the Direct3D backend is
planned with the composition swapchain (ARCHITECTURE.md §6); the Wayland
host is rewritten on zui's own wire
(`21-windowing:04-wayland-on-its-own-wire`), and popups become surfaces
of their own (`21-windowing:02-popup-surfaces`).

**Plan.** The present contract's surface for a layer, a child of a
window's: a Wayland subsurface with a viewport, placed and committed in
the parent's commit so that it moves with the layout's frame; a
DirectComposition visual in the window's tree; in a browser, an element
over the canvas, a second canvas, a video or an offscreen canvas from a
worker. The producer presents to it on its own schedule. Above or below
zui's surface as the stream asks; for a layer below, the stream's
element is drawn as a hole that clears zui's pixels to transparent, and
what zui draws over the element still shows. Where the host cannot make
one, the element takes the next path, reported. As SPEC.md §16.3, §16.4,
§16.9.3 and §16.9.7 state it: the core's placements in
`HostRequests.streams`, each deciding whether its stream is a layer and
why not, `zui_capabilities.stream_layers`, `Environment.stream_layers`,
the host's and the renderer's `zuiStreamSurface`, `ChildPlacement.clip`,
a layer's placement carried in the commit `zuiPresenting` prepares, and
on Wayland a subsurface desynchronized for the producer's commits and
synchronized for a frame that moves it, under one lock held only for a
commit.

**Done when.**

- [ ] on Wayland, Windows and the web, a layer follows its element
  through a scroll and a resize without lagging a frame behind
- [ ] a layer below zui's surface shows through a cleared element, and
  one above covers it
- [ ] an element the layer cannot keep the clip of takes a shared
  texture instead, and says why

**Waits for** `28-embed:01-embedding-in-spec`,
`21-windowing:02-popup-surfaces`,
`21-windowing:04-wayland-on-its-own-wire`, `18-gpu:03-direct3d`.

**Spec.** The content stream's section, §16.3, §16.4.

**Status.** Not started.

## 28-embed:05-minimap-sample — The minimap sample

A sample shows the three paths at work, and measures that a slow
producer costs the UI nothing.

**Grounding** (at `9647de6`). Samples are `examples/samples/<name>/`, on
the public APIs alone (`11-polish:10-samples`).

**Plan.** `examples/samples/minimap/`: a game's frame drawn by the
application, a minimap drawn by a producer on its own thread at a lower
rate, then by another process, then as a layer, chosen at run time, in
an element of a layout with a HUD beside it. A mode stalls the producer
to show the UI unaffected, measured with `26-profile`'s collector where
it exists.

**Done when.**

- [ ] the sample runs each path its platform has on Windows, Linux and
  the web, and reports which it took
- [ ] with the producer stalled, the UI's frame times are within the
  noise of those with no producer

**Waits for** `28-embed:03-across-processes`,
`28-embed:04-compositor-layers`, `11-polish:10-samples`.

**Spec.** The content stream's section.

**Status.** Not started.
