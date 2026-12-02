## 17-draw:02-scene-builder — The scene builder

`zui_draw` turns any frame's commands into primitives and batches, in
pure Zig, for every output that draws pixels.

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
- **F-28: `zui_app` fixes the renderer in ways a choice at run time
  cannot use.** `contextConfig` copies one renderer type's declarations
  into the context (`core/zui_app/zui_app.zig:32`). A renderer's `init`
  takes a surface and optionally the text, with no allocator, `Io` or
  preference (`:647`, `:1231`). `zui_render_thread` is a comptime
  constant (`:750`). Lowering is decided at comptime alone (SPEC.md
  §13.3). A host holds four windows in fixed slots, the owner's choice
  over a comptime parameter (`roadmap/decisions.md`).

It carries D-03 (*One drawing stage*) and D-04 (*Lowering at run time
too*), under *Made* in `roadmap/decisions.md`.

**Plan.** Start from `renderers/webgl/src/draw_list.zig`, which is
already free of any backend, and change what it emits from triangles to
primitives. It keeps the generated command union and its exhaustive
`switch`, so it is the one consumer of commands for pixels. Its memory
is fixed at `init`; a shape that does not fit is left out whole and
counted. It takes what the device cannot do as a value at run time,
lowers for it, and reports each lowering.

**Done when.**

- [x] `zui_draw` builds for `wasm32-freestanding` and every target the
  core does, and allocates nothing after `init`
- [x] every command the core can emit becomes primitives, checked on the
  test card and every screen of the tour
- [x] an overflow and a run-time lowering each appear in the frame's
  diagnostics by name
- [x] a benchmark scenario and instruction counts for building a frame's
  primitives are in CI, within the budgets
  `17-draw:01-primitives-in-spec` set

**Waits for** `17-draw:01-primitives-in-spec`.

**Spec.** §3.1, §13.3, §17.2; the primitives as
`17-draw:01-primitives-in-spec` writes them.

**Status.** Done: every budget is met in benchmarking mode, as
`16-defects:14-builder-glyph-path` measured. The Grounding's citations
hold at `d2450e6`: `renderers/webgl/src/draw_list.zig` imports no
backend, and `contextConfig` is at `core/zui_app/zui_app.zig:32`.

Slice 1, the package and the builder, is done: `draw/` and its module
`zui_draw`, re-exported by the root. `SceneBuilder(Ui.RenderCommand)`
reserves its primitives, tables, batches and glyph atlas at `init` and
builds every command through an exhaustive `switch` over all thirteen,
as §13.6.2's table says, with its guarantees, culling, limits and
batches of 8 texture slots; `zui_draw.Device` lowers corner shapes and
extended colors at run time, and backdrop blurs and materials are always
lowered, each counted by name in `zui_draw.Diagnostics`, beside each
capacity's commands left out, what the frame needed and the first id
left out. 28 tests of its own (each command, the guarantees, culling,
each overflow, batching, each lowering, unnamed bytes zero, no
allocation after `init`, and one hash of a frame's primitives the same
in Debug, ReleaseSafe and ReleaseFast and on 32-bit x86) and 3 of
frames: every scene of the test card and every screen of the tour, on
renderers that draw every optional command and none, are built with
nothing left out and every command consumed; each was one batch.

Slice 2, the benchmark, the counts and CI, is done: from `draw/`,
`zig build bench` and `zig build counts` build the core's box tree and
warm text wall, timing and counting only the builder's phase, and CI
runs both in a job of its own, comparing the counts with the base, and
`draw/` with the pure packages. Measured on the i9-10900K in its normal
mode (Turbo Boost on, `powersave`), not benchmarking mode, with other
work on the machine, so the times are indicative:

| Scenario | Primitives | Fastest build | Instructions per frame | Budget |
|---|---|---|---|---|
| 4,096 boxes, depth 8 | 1,280 rectangles, 1 batch | 16.0 µs, 12.5 ns each | 263,877, 206 each | < 25 µs: met here |
| 1,000 texts, warm caches | 34,497 glyphs, 1 batch | 1,857 µs, 53.8 ns each | 16,495,697, 478 each | < 150 µs: missed, 12× over |

A primitive is 64 bytes, 72 with `ExtendedColor`, and nothing is
allocated after `init`. The box tree's frame holds 1,280 rectangles of
the 1,536 backgrounds §20.2 counts, in a viewport tall enough for the
whole tree. The text wall's cost lands in `zui_glyphs`: about 10.4 M of
its 16.5 M instructions are the atlas's `addFrameGlyphs` and
`glyphQuads`, each of which lays every run out again (UTF-8 decoding, an
advance through the erased fonts, a hash of each glyph's atlas key), so
a warm glyph costs about 300 instructions before the builder writes it,
where the budget allows about 16. Meeting it needs each text's
positioned glyphs kept between frames, `16-defects:07-warm-glyphs`; the
builder's own share, about 180 instructions a glyph, is the next to cut
once it lands. What remains: the text wall's budget, and both times
measured in benchmarking mode.

`16-defects:07-warm-glyphs`, now done, keeps each text's glyphs between
frames: it cut the text wall from 16,602,013 instructions a frame to
9,387,360 and its median build in normal mode from 1,774.5 µs to 880.9
µs. What is left is the builder's own work a glyph, about 245
instructions, and the budget now waits on
`16-defects:14-builder-glyph-path`, whose Grounding breaks it down. Its
Plan, and the records each text keeps from the last frame, cut the text
wall to 1,090,940 instructions a frame; on the i9-10900K in benchmarking
mode its fastest build is 102.1 µs and the box tree's 12.6 µs, against
150 µs and 25 µs.
