## 28-embed:04-compositor-layers — Layers the system composites

A stream can be a surface of its own, which the host places in the
window at its element's bounds, and the system's compositor combines.

**Grounding** (at `9647de6`). The Linux host makes a subsurface for its
title bar (`hosts/native/linux/host_title_bar.zig`); the Direct3D
backend is planned with the composition swapchain (ARCHITECTURE.md §6);
the Wayland host is rewritten on zui's own wire
(`21-windowing:04-wayland-wire`), and popups become surfaces of their
own (`21-windowing:02-popup-surfaces`).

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
`21-windowing:02-popup-surfaces`, `21-windowing:04-wayland-wire`,
`18-gpu:03-direct3d`.

**Spec.** The content stream's section, §16.3, §16.4.

**Status.** Not started.
