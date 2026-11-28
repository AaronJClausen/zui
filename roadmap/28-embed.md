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

**Status.** Not started.

## Items

| Item | Status |
|---|---|
| `28-embed:01-embedding-in-spec` Content drawn elsewhere, in the spec | not started |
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

- [ ] SPEC.md states the stream, the element, the placement report, the
  producer's side and the order of the paths, with each contract mistake
  a compile error
- [ ] the GPU and present contracts provide what each path needs

**To settle.** Whether a stream is a kind of `ImageHandle` or an element
content of its own; default: an element content of its own, so a
renderer that has no streams is checked to have none.

**Waits for** `18-gpu:01-contract`, `19-present:01-contract`.

**Spec.** §4, §10, §13, §16; the content stream's section is to be
written by this item.

**Status.** Not started.

## 28-embed:02-shared-textures — Textures shared on one device

A producer on zui's GPU device, on any thread, draws into a stream's
textures, and zui shows the newest without waiting.

**Grounding** (at `9647de6`). As `28-embed:01-embedding-in-spec`'s.

**Plan.** `zui_gpu`'s ring of textures and fences for a stream, on every
backend: the producer acquires a texture, draws, and releases it with a
fence; the renderer samples the newest whose fence has passed, never one
the producer holds. A CPU producer writes pixels into the ring, which
the backend uploads. The conformance suite checks the ring's order on
the recording backend and on each real one.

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
A small library the producer links makes and passes the handles over a
socket or pipe of the application's, and the stream reports a producer
that went away. Where the adapters differ, the stream falls back to
pixels in shared memory, reported.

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
zui's surface as the stream asks; an element over a layer below punches
a hole by clearing its pixels to transparent. Where the host cannot make
one, the element takes the next path, reported.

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
