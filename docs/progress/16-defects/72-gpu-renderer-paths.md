## 16-defects:72-gpu-renderer-paths — Paths reach the GPU renderer

The GPU renderer may never receive a path, though ARCHITECTURE.md §7
says the scene builder lowers each path to rectangles for every GPU
backend.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- `zui_commands` in `renderers/gpu/src/renderer.zig:86` is
  `.gradient, .shadow, .backdrop_blur, .transform, .material`, with no
  `.path`.
- `zui_debug` names a path's fallback as "nothing, until paths are
  lowered to rectangles" (`core/zui_debug/zui_debug.zig:628`).
- ARCHITECTURE.md §7's paths row ends "every GPU backend's
  `zui_draw.Device` leaves `paths` false, so the scene builder lowers
  each path to rectangles for it".

**Plan.** First confirm it: a test in `renderers/gpu/` on the recording
backend that declares a frame with a path and shows whether any
primitive reaches the backend. If none does, declare `.path` in the GPU
renderer's `zui_commands` so `zui_draw` lowers it
(`device.paths = false`), or, if leaving paths out is intended until
`17-draw:13-gpu-paths`, correct ARCHITECTURE.md §7 and `zui_debug`'s
wording instead.

**Done when.**

- [ ] a test shows what a path declared to the GPU renderer draws
- [ ] the GPU renderer and ARCHITECTURE.md §7 agree

**Waits for** nothing.

**Spec.** §13.6.4, §19.16.

**Status.** Done: confirmed first, a test failing on the old code: the
GPU renderer's `zui_commands` left out `path`, so the core lowered every
path to nothing. It now declares `path` and builds frames with paths
through `buildWithPaths` on a device without paths, so a path reaches
every backend as rectangles, a fill's pixel-row runs and a stroke's
dots, counted in `Diagnostics.lowered`, with no edge table reserved. A
test on the recording backend draws a 40 × 20 filled square as 20
rectangles in 1 draw, one path lowered; ARCHITECTURE.md §7 and
`zui_debug`'s wording agree.
