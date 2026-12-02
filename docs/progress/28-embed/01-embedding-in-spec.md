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
