# 17-draw: Drawing

Stage 17 of SPEC.md §21, in waves 1, 2 and 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.5): `zui_draw`: the
primitives and each shape's coverage in the spec, the scene builder, the
CPU reference, conformance against the reference, every renderer on the
stage; effects on it; a larger vocabulary: group opacity, rounded and
rotated clips, more gradients, image source rectangles; a color filter
over everything drawn; and paths, lines, curves, shapes and trails, from
research into how to draw them. One place turns a frame's commands into
what an output executes, and a CPU renderer says what the right pixels
are. Nothing here needs a platform.

**Done when:** every pixel on every target comes through `zui_draw`; the
reference's pixels are identical on every machine and optimize mode; the
renderer suite compares with it at scales of 1, 1.25, 1.5 and 2; no file
calls sokol_gl, and raylib is gone.

**Status.** In progress: `17-draw:01-primitives-in-spec`,
`17-draw:02-scene-builder`, `17-draw:03-cpu-reference`,
`17-draw:04-conformance-on-the-reference`, `17-draw:10-vector-research`
and `17-draw:11-paths-in-spec` are done.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `17-draw:05-renderers-on-draw` The renderers on the drawing stage | in progress: slices 1 to 4, raylib removed and the sokol and WebGL renderers on `zui_draw` (the tour on sokol from 165 draws and 978 KB a frame to 1.6 and 167 KB, on the page from 1.35 MB a frame to 79 KB), sokol run on Windows; Direct3D's pixels against the reference wait on `18-gpu:03-direct3d` |
| `17-draw:06-effects` Effects on the new pipeline | not started |
| `17-draw:07-vocabulary` A larger vocabulary | not started |
| `17-draw:09-color-filter` A color filter over everything zui draws | not started |
| `17-draw:12-reference-paths` Paths in the scene builder and the CPU reference | waiting on `17-draw:18-path-builder-speed`: slices 1 to 4, the core's `path` command, `ui.path`, `ui.beginPath`, the frame's columns, its flattening, `zui.paths`, the lowering to rectangles and the hit test along a stroke, the scene builder's segments, bands and edge table, drawn by the reference, `zui_curves`, and the path rows of `bench-vector`, built in 7 to 107 times their provisional budgets in benchmarking mode; the test card's scene with or after `17-draw:13-gpu-paths` |
| `17-draw:18-path-builder-speed` Paths built within their budgets | in progress: a fill flattened once into the edge table; no OKLab mix at a trail's own colors; `Flattening.next` without its queue; a leaner stroke walk; an open subpath's segments read from its points and written in runs, its curves' points found eight at a time; a fill's pieces banded once; measured before that: the chart within its budget, the sparklines 5.4, the node graph 1.07, the trail 1.4 and the shapes 1.5 times theirs; the banding took the sparklines from 6.00 M instructions to 4.76 M, and its median build from 808 µs to 561 µs (3.7 times its budget); next the rest of the sparklines' fills and the strokes |
| `17-draw:13-gpu-paths` Paths in every backend | not started |
| `17-draw:14-views-on-paths` The views drawn with paths | not started |
| `17-draw:15-outline-icons` Icons from outlines | not started |
| `17-draw:16-anchored-shapes` Shapes between elements | not started |
| `17-draw:17-cpu-renderer` The CPU renderer | in progress: GDI on Windows, `wl_shm` on Wayland and XCB on X11, every scene of the test card identical to its approved image in a window; the GPU renderer falls back to it, the tour and test card running on it on Wayland and X11; waiting on Windows: the same runs there with every GPU backend made to fail |
