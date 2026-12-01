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
`17-draw:02-scene-builder`, `17-draw:03-cpu-reference` and
`17-draw:04-conformance-on-the-reference` are done.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `17-draw:01-primitives-in-spec` The primitives and their mathematics, in the spec | done |
| `17-draw:02-scene-builder` The scene builder | done: the text wall in 102 µs and the box tree in 12.6 µs, in benchmarking mode |
| `17-draw:03-cpu-reference` The CPU reference renderer | done |
| `17-draw:04-conformance-on-the-reference` Conformance against the reference | done |
| `17-draw:05-renderers-on-zui-draw` The renderers on the drawing stage | in progress: slices 1 to 4, raylib removed and the sokol and WebGL renderers on `zui_draw` (the tour on sokol from 165 draws and 978 KB a frame to 1.6 and 167 KB, on the page from 1.35 MB a frame to 79 KB), sokol run on Windows; Direct3D's pixels against the reference wait on `18-gpu:03-direct3d` |
| `17-draw:06-effects` Effects on the new pipeline | not started |
| `17-draw:07-vocabulary` A larger vocabulary | not started |
| `17-draw:08-stacking-contexts` Stacking contexts | done: counts within 2%; the box tree's declaration +2.6% and the documents view +3.0%, accepted by the owner |
| `17-draw:09-color-filter` A color filter over everything zui draws | not started |
| `17-draw:10-vector-research` Research: lines, curves, shapes and trails | not started |
| `17-draw:11-paths-in-spec` Paths and their mathematics, in the spec | not started |
| `17-draw:12-paths-in-the-reference` Paths in the scene builder and the CPU reference | not started |
| `17-draw:13-paths-on-the-gpu` Paths in every backend | not started |
| `17-draw:14-views-on-paths` The views drawn with paths | not started |

---

## 17-draw:01-primitives-in-spec — The primitives and their mathematics, in the spec

SPEC.md defines the primitive a GPU or the CPU executes, and the
coverage of every shape as a function of a point, so that "correct" has
a definition.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5; confirmed at `a3eed25`).

- **F-02: Geometry is tessellated on the CPU every frame.** Every shape
  goes through sokol_gl's immediate mode, at about 120 call sites. A
  rounded rectangle is an outline of 4 × (8 + 1) points filled as a fan,
  108 vertices; a border is 216; a blurred shadow about 1,400
  (`renderers/sokol/src/renderer.zig:95`, `:716`, `:798`, `:933`).
  Anti-aliasing is 4× multisampling alone
  (`renderers/sokol/src/egl.zig:118`). Nothing is kept between frames.
- **F-05: Effects are costly and blend two ways.** One backdrop blur is
  up to 516 blended draws over its region at full resolution, into two
  full-frame RGBA32F targets
  (`renderers/sokol/src/backdrop_blur.zig:21`, `:114-160`). A shadow is
  a caster and six rings of fading triangles, not a blur. An SDR target
  blends in sRGB encoding and an FP16 target in linear light
  (`renderers/sokol/src/destination.zig:128`, `:146`). Linux needs
  OpenGL 4.3 core (`renderers/sokol/src/egl.zig:157`).

**Plan.** One small record for each kind: a rectangle with its radii,
shape, border, fill and clip; a glyph; an image; a shadow. Coverage is
computed from the shape at each pixel, so edges are smooth without
multisampling and nothing is tessellated. Batches and layers say what is
drawn together and in what order. One blending model serves SDR and HDR.

**Done when.**

- [x] SPEC.md has the primitive format, the batch and layer rules, and
  each shape's coverage: round, continuous and chamfered corners,
  borders, shadows, gradients, images
- [x] the one blending model is stated, with what changes on screen from
  today
- [x] budgets for building a frame's primitives are set in SPEC.md §20.2

**To settle.** Blending in the target's encoding or in linear light;
default: one model that matches today's SDR appearance, measured against
the tour. Whether a clip is carried by each primitive or by its batch;
default: by the primitive, so a clip never ends a batch.

**Waits for** `15-charter:01-scope-in-spec`.

**Spec.** §3.1, §13.6, §20.2.

**Status.** Done, documents only, so nothing was measured. SPEC.md §13.6
defines the drawing stage: device pixels sampled at their centres and
binary32 arithmetic in a stated order (§13.6.1); one record of 64 bytes,
or 72 with `ExtendedColor`, for a rectangle, a glyph, an image and a
shadow, with the clip, transform and texture tables, what the builder
guarantees and what each command becomes (§13.6.2); batches (§13.6.3);
each shape's coverage as code, from the exact area of a pixel cut by a
straight edge, with its tolerance against 64 × 64 samples (§13.6.4); and
one blending model (§13.6.5). §20.2 gains four rows for building a
frame's primitives, proposed for the owner's approval: 1,536 rectangles
of the box tree in under 25 µs, 1,000 warm texts in under 150 µs, 64
bytes a primitive, and one batch for a frame with no image, material,
blur or custom command. The two points to settle: every target blends in
the sRGB encoding, extended past SDR white, with premultiplied alpha,
which keeps today's SDR appearance and makes an HDR frame differ only
above SDR white, at the cost of a shift in today's HDR blends that
§13.6.5 lists; and a clip is carried by each primitive as an index, so a
clip never ends a batch. A shadow keeps `zui.Shadow`'s meaning of
`blur`, an outward fade, as a smoothstep of the distance from its shape,
not a Gaussian. The Grounding's citations hold at `a3eed25`.
ARCHITECTURE.md §7's tessellation row now points at §13.6 and
`17-draw:02-scene-builder` to `17-draw:05-renderers-on-zui-draw`, and a
row is added for the shadow, gradient, image and HDR blending
differences.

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

## 17-draw:03-cpu-reference — The CPU reference renderer

A renderer in Zig that executes the primitives into pixels, exactly the
same on every machine.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-27: Conformance cannot hold quality across backends.** The
  renderer suite draws 320 × 192 at a scale of 1, allows a color to
  differ by 32 in 255, and checks text by its presence
  (`core/zui_testing/renderer_conformance.zig:9`, `:620`). The web's
  pixel check compares with sokol drawn by whatever rasterizer the
  machine has, with tolerances written for Mesa's llvmpipe
  (`roadmap/decisions.md`, "A reference drawn by llvmpipe"). The test
  card's pixel hashes are planned to accept any rasterizer they do not
  know (`11-polish:41-pixel-hashes`).

It carries D-15 (*Approved images*), under *Made* in
`roadmap/decisions.md`.

**Plan.** Evaluate `17-draw:01-primitives-in-spec`'s coverage directly,
in SDR and in half floats. It is the renderer for `offscreen` surfaces,
for tests, and later for a window when no GPU starts. It is written for
exactness first; its speed is measured and improved only where a target
depends on it.

**Done when.**

- [x] it passes the renderer conformance suite
- [x] its pixels are identical in every optimize mode and on x86-64,
  aarch64, 32-bit x86 and `wasm32`, checked in CI
- [x] the test card's scenes have committed pixel snapshots from it,
  compared exactly
- [x] its time for the tour's frames is recorded

**Waits for** `17-draw:02-scene-builder`.

**Spec.** §3.1, §16.2, §20.1; the coverage as
`17-draw:01-primitives-in-spec` writes it.

**Status.** Done. The Grounding's citations hold at `4e2fb0a`: the
suite's tolerance of 32 is at
`core/zui_testing/renderer_conformance.zig:9`, its viewport at `:17`,
and its check of text by presence at `:620`.

`zui_draw.reference` executes every kind of primitive into an SDR or a
half-float target as §13.6.4 and §13.6.5 write it, in binary32 in the
order written and never fused, with `pow` as `zui.Color` mixes with
(`std.math.pow`). `zui_draw.CpuRenderer` draws `offscreen` surfaces on
it, declaring gradients, shadows, transforms, every corner shape and
extended color, its images `reference.Image`s made with no GPU, and
passes `zui_testing.expectRendererConforms` from `zig build test`; a
test shows it allocates nothing after `init` drawing frames of either
color into either target. `zui_draw.png` writes and reads the snapshots,
the same bytes for the same pixels.

A scene of one of every kind is held to five hashes, two colors into two
formats at scales of 1 to 2, and every scene of the test card, drawn at
640 × 384, is compared pixel for pixel with
`apps/test_card/snapshots/<scene>.reference.png`, about 40 KB each,
which `zig build approve` from `draw/` writes again where pixels
changed. Both pass in Debug, ReleaseSafe and ReleaseFast natively, in
Debug and ReleaseFast on `x86-linux`, on `aarch64-linux` under qemu and
on `wasm32-wasi` in Node; quantizing with +0.4 in place of +0.5 fails
every scene and hash. CI runs them on 32-bit x86, an ARM64 runner and
`wasm32`, beside the pure packages' three modes on x86-64.

Its time for the tour's frames, `zig build bench-reference` from
`draw/`, building and executing each screen offered at 1440 × 900 and a
scale of 1 in ReleaseFast, the fastest of five, measured on the
i9-10900K in its normal mode (Turbo Boost on, `powersave`), not
benchmarking mode, with three other lanes' builds running (load average
15), so indicative: 90 ms (`voyage`, 1,183 primitives) to 289 ms
(`one_declaration`, 1,837), most screens 120 to 230 ms, `break_it` 181
ms for 4,709 primitives, and 3.4 s for all 20 screens. It is written for
exactness; no target depends on its speed yet.

## 17-draw:04-conformance-on-the-reference — Conformance against the reference

The renderer suite says how far a backend's pixels are from the
reference's, closely enough to hold quality.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-27: Conformance cannot hold quality across backends.** The
  renderer suite draws 320 × 192 at a scale of 1, allows a color to
  differ by 32 in 255, and checks text by its presence
  (`core/zui_testing/renderer_conformance.zig:9`, `:620`). The web's
  pixel check compares with sokol drawn by whatever rasterizer the
  machine has, with tolerances written for Mesa's llvmpipe
  (`roadmap/decisions.md`, "A reference drawn by llvmpipe"). The test
  card's pixel hashes are planned to accept any rasterizer they do not
  know (`11-polish:41-pixel-hashes`).

**Plan.** A backend draws the suite's scenes and the reference draws
them too; the suite compares them at several scales, fractional ones
included, with text compared as drawn and not by its presence. The
tolerance is small and stated for each kind of primitive. The web's
pixel check takes the reference in place of sokol on the machine's
rasterizer.

**Done when.**

- [x] the suite compares with the reference at scales of 1, 1.25, 1.5
  and 2
- [x] a mutation of each primitive's drawing fails it
- [x] `test-draw` compares with the reference, and the llvmpipe
  allowance is gone
- [x] `11-polish:41-pixel-hashes` is rewritten on it or retired

**Waits for** `17-draw:03-cpu-reference`.

**Spec.** §16.2, §19.4, §20.1.

**Status.** Done. The Grounding held at `b04c6c0`: the suite's tolerance
of 32 at `core/zui_testing/renderer_conformance.zig:9`, text by presence
at `:620`, and `hosts/web/web/check_draw.mjs:30` and `:36`'s 2 and 5
levels, now gone.

A harness may declare `reference`, which draws as the CPU reference does
and says which kinds of primitive drew each pixel;
`zui_draw.ConformanceReference` is one, on `reference.markKinds`. With
it, `zui_testing.expectRendererConforms` draws every scene at
`reference_scales`, 1, 1.25, 1.5 and 2, with a scene of shapes only a
reference checks, and compares every pixel the reference drew, text as
drawn, within `zui_testing.reference_tolerances`: 1 level for a
rectangle's interior, 4 for an edge or a border, 2 for a gradient, a
glyph, an image or a shadow (SPEC.md §16.2). Without one the suite is
unchanged, and the sokol, raylib, WebGL and terminal harnesses pass it
as before. `CpuRenderer` passes at all four scales into an SDR and a
half-float target. Each `reference.Mutation` fails it naming its kind: a
corner a quarter rounder (a rectangle's edge, 1,476 pixels beyond), a
border half as wide (the border, 464), a gradient backwards (2,048), a
glyph a pixel aside (88), an image transparent past its edges (932), a
shadow faded linearly (1,042), a color premultiplied twice (2,124, at an
image's edge, in SDR and half floats).

`test-draw` draws with the CPU reference in place of sokol, needs no
display, and fails, temporarily until `17-draw:05`, only on a
rectangle's interior and on a full draw list or glyph atlas; every other
kind is reported. Its tour stream is at a scale of 1, where the WebGL
drawing's largest difference from the reference, over the 16 frames, is:

| Kind (tolerance) | 1 sample, with text | 4 samples, no text |
|---|---|---|
| a rectangle's interior (1) | 2, within the kinds beneath | 1 |
| a rectangle's edge (4) | 145 (9,032 pixels beyond) | 65 (5,361) |
| a border (4) | 190 (8,957) | 139 (6,334) |
| a gradient (2) | 134 (64) | 102 (138) |
| a glyph (2) | 43 (14,017) | not drawn |
| a shadow (2) | 43 (599) | 39 (542) |

The bridge screen, frame 156, filled the WebGL draw list's 1,024
batches, one per clip change for 1,180 clips, before this item and
after; a clip that scissors as the current batch does now continues it,
and the frame takes 20 batches (`2a36d0f`). `11-polish:41-pixel-hashes`
is rewritten on the tolerances, and waits for `17-draw:05`. What remains
of comparing every backend with the reference is in ARCHITECTURE.md §7.

## 17-draw:05-renderers-on-zui-draw — The renderers on the drawing stage

Every pixel on every target comes through `zui_draw`; the copies,
sokol_gl and raylib are gone.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-02: Geometry is tessellated on the CPU every frame.** Every shape
  goes through sokol_gl's immediate mode, at about 120 call sites. A
  rounded rectangle is an outline of 4 × (8 + 1) points filled as a fan,
  108 vertices; a border is 216; a blurred shadow about 1,400
  (`renderers/sokol/src/renderer.zig:95`, `:716`, `:798`, `:933`).
  Anti-aliasing is 4× multisampling alone
  (`renderers/sokol/src/egl.zig:118`). Nothing is kept between frames.
- **F-03: The drawing code exists three times.**
  `renderers/webgl/src/draw_list.zig:496-895` copies
  `renderers/sokol/src/renderer.zig:588-988`: the outline tracer, the
  subpixel grid, the clip and transform stacks, the gradient, the shadow
  and the border. The blur's taps are copied too
  (`renderers/webgl/src/backdrop_blur.zig:6` and
  `renderers/sokol/src/backdrop_blur.zig:345`).
  `renderers/raylib/src/root.zig:699` has a third tracer. The WebGL copy
  is bent to match sokol_gl: tap weights split for 8-bit vertex colors,
  gradients in bands.

It carries D-14 (*The raylib adapter*), under *Made* in
`roadmap/decisions.md`.

**Plan.** A bridge, not the destination. The sokol renderer draws the
primitives through sokol_gfx alone, and the page's drawer draws the same
primitives through WebGL 2. The raylib renderer and its adapter host are
removed with their package, CI legs and documents. Every target keeps
running.

**Done when.**

- [x] no file calls sokol_gl, and `renderers/raylib/` is gone
- [ ] one outline, one gradient, one shadow and one set of blur taps
  exist in the repository
- [ ] the tour and the test card run on Windows, Wayland, X11 and the
  web, and pass `17-draw:04-conformance-on-the-reference`'s suite
- [x] bytes uploaded and draw calls for the tour's frames are measured
  before and after

**Waits for** `17-draw:04-conformance-on-the-reference`.

**Spec.** §3.2, §16.2.

**Status.** In progress: slices 1 to 4, raylib removed, the sokol
renderer and the page's drawer on `zui_draw`'s primitives, and the sokol
renderer run on Windows. Direct3D's pixels against the reference wait on
`18-gpu:03-direct3d`. The outline tracers and the taps' copies are gone;
each shape's coverage is the CPU reference's and a GLSL port of it in
each renderer, until `18-gpu:02-shaders` writes the one shader set.

Slice 1 removed `renderers/raylib/` with its adapter host, its
conformance harness, its `tour`, `test-card` and `review` targets, its
CI legs (`raylib-linux`, `raylib-idle` and its share of the Windows and
macOS job) and its documents. What only raylib ran moved to the native
host: `hosts/native/examples/review.zig`, the `review` step, runs the
appearance review on the sokol renderer with the same flags, its
workbench images uploaded as sokol_gfx images and its `--images` drawn
by the CPU reference from each permutation's examined frame
(`App.paintEachPermutation`), so the review's window no longer needs to
be the stage's size; its `--frames 30` run is in `hosts/native/`'s
`smoke`. The workbench there restyles within 16 ms of a save in Debug
and 5 ms in ReleaseFast. The check of the Tracy client linked moved to
`renderers/sokol/`'s Linux job. Not moved: `--screenshot` on Linux (the
native host captures its window on Windows alone), and the tour's
`--measure-startup`, which read raylib's first present and is the
profiler's to do (`26-profile:08-startup-and-close`).

Slice 2 draws the sokol renderer through `zui_draw` and sokol_gfx alone;
nothing in `renderers/` or `hosts/` calls sokol_gl. Each frame is built
into a scene by a `zui_draw.SceneBuilder` over a `zui_draw.SceneMemory`
reserved at `init`, and its primitives are uploaded as they are, 64 or
72 bytes each, and drawn as instanced quads, one draw per batch, by one
primitive shader (`renderers/sokol/src/primitives.glsl`, with
`include/primitive.glsl`), whose fragment stage is the CPU reference's
coverage, gradient, shadow and sampling line for line. Clips and
transforms are two float tables the vertex stage reads; the glyph atlas
is `zui_draw.GlyphAtlas`, RG8. A material's batch is drawn by the
material shader over the same shape, and a backdrop blur, at its batch,
by two passes of `zui_draw.BlurTaps`, the taps' one copy, before the
blurred pixels are drawn inside its shape beneath its tint
(`zui_draw.Device.backdrop_blurs`, the owner's decision of 2026-11-30 in
`roadmap/decisions.md`). `zig build conformance` in `renderers/sokol/`
passes the suite as before and, compared with the CPU reference within
`zui_testing.reference_tolerances` at scales of 1, 1.25, 1.5 and 2, into
`.sdr` images with one and four samples (without the blur or the
material, which the reference draws as their tint and fallback).
`hosts/native/`'s `conformance`, `smoke`, the tour's
`--frames 300 --cycle 30` and the test card's `--frames 6` pass on
Wayland and on X11. Windows is compiled by `zig build check` alone.

The tour, `--frames 300 --cycle 30` in Debug on Wayland at 1440 × 900,
counted by sokol_gfx's frame statistics (draws, and uniform bytes) and
the renderer's writes (buffers and images), `Renderer.last_frame`:

| | draws, in all | most in a frame | bytes uploaded, in all | most in a frame |
|---|---|---|---|---|
| before, sokol_gl | 49,544 (165 a frame) | 946 | 293.4 MB (978 KB a frame) | 8.4 MB |
| after, `zui_draw` | 480 (1.6 a frame) | 7 | 50.1 MB (167 KB a frame) | 2.2 MB, the frame the atlas is uploaded |

Slice 3 draws the page through `zui_draw`:
`renderers/webgl/src/draw_list.zig` and `backdrop_blur.zig` are gone.
`zui_webgl.RendererOn(Page)` builds each frame into a scene over a
`zui_draw.SceneMemory` reserved at `init`, with `Device.backdrop_blurs`
the page's answer whether its canvas can blur, and hands the page a
`DrawnFrame` that points at the scene's primitives, clips, transforms
and batches, each batch's material, and each blur's region and
`zui_draw.BlurTaps`. `web/frame_drawer.mjs` uploads the primitives once
a frame, its clips and transforms into a float texture, and draws them
as instanced quads, the fragment stage a GLSL ES 3.00 port of the CPU
reference's coverage, gradient, shadow and glyph sampling; a blur's
batch draws its tint over the blurred backdrop inside its shape, a
material's batch its pattern. `test-draw` now fails any pixel beyond its
kind's tolerance: over the tour's 13 frames the largest difference is 1
level, at a rectangle's interior, a border or a glyph, with one sample
or four, where it was 105 to 190 at edges and borders before.
`test-demo`, `test-input`, `test-host` and `test-site` pass. Headless
Chromium draws with SwiftShader: one program for every kind drew a tour
frame in about 300 ms there, so each batch is drawn in runs of one
variant of the program, by kind, corners, border and transform, each run
one instanced draw, which takes about 75 ms, against 35 ms for the
triangles before; on a GPU one program and one draw a batch would do.
That was too slow for CI's runner: the host drew Telemetry on its timer
faster than SwiftShader finished the frames, which queued until the
worker's animation frames stopped, and `test-site` saw no frame for 10
s. So each vertex now reads its primitive from an integer texture, six
to a primitive and no instancing, a pixel inside a shape skips its
edges' and corners' coverage, and a turn on a timer waits for the GPU to
finish the last frame (`FrameDrawer.isBehind`): a Telemetry frame fell
from about 89 ms to 47 ms, against 41 ms for the triangles (median of
nine, Debug, 20 threads). Counted by the drawer, `FrameDrawer.drawn`,
over `test-draw`'s 13 frames of the tour at 1440 × 900 (the glyph
atlas's 2 MB uploads aside; times the fastest of five, in Debug, as
indications only):

| | bytes uploaded a frame, mean | most | draw calls a frame, mean | most |
|---|---|---|---|---|
| before, one sample, text | 1,348,738 | 5,670,252 | 28.9 | 143 |
| after, one sample, text | 78,959 | 144,976 | 91.9 | 183 |
| before, four samples, no text | 1,013,938 | 5,334,560 | 9.0 | 18 |
| after, four samples, no text | 15,372 | 81,040 | 44.5 | 119 |

Slice 4 ran the sokol renderer on Windows 11. `zig build test` and
`zig build conformance` in `renderers/sokol/` pass: the suite and the
comparison with the CPU reference at scales of 1, 1.25, 1.5 and 2, with
one sample and four, through the sokol renderer on OpenGL (WGL), since
sokol_gfx cannot read a frame back from Direct3D 11; Direct3D's pixels
against the reference wait on `18-gpu:03-direct3d`. On Direct3D 11,
`hosts/native/`'s `conformance` passes 61 of 61, the tour's
`--frames 300 --cycle 30` in Debug and in ReleaseSafe and its
`--visit-every-screen 30` (420 frames), the test card's `--frames 6` in
both modes and the review's `--frames 30` end with 0 layer overflows, 0
glyph atlas overflows and their diagnostics ok. `smoke`'s theme check
crashed reading the text scale, a fault of the host's fixed by
`16-defects:02` (`Host.setFieldsToDefaults`). The tour reports no draws
or bytes uploaded, so none were counted on Windows. Three warnings every
window logged are gone: the device asked for feature level 11_0 alone,
and asks for 11_1 before 11_0; Direct3D's compiler warned of a division
by zero in `edgeCoverage`, whose divisions by `b` run only when `b` is
at least 1/4096, so dividing by `max(b, 1/4096)` changes no coverage;
and, that warning gone, of an uninitialized result in `deviceEdge`,
which now calls `edgeCoverage` once, last, with the same arguments as
before. The shaders were regenerated.

## 17-draw:06-effects — Effects on the new pipeline

Blur, shadow, gradient and materials cost what they should and look the
same in SDR and HDR.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-05: Effects are costly and blend two ways.** One backdrop blur is
  up to 516 blended draws over its region at full resolution, into two
  full-frame RGBA32F targets
  (`renderers/sokol/src/backdrop_blur.zig:21`, `:114-160`). A shadow is
  a caster and six rings of fading triangles, not a blur. An SDR target
  blends in sRGB encoding and an FP16 target in linear light
  (`renderers/sokol/src/destination.zig:128`, `:146`). Linux needs
  OpenGL 4.3 core (`renderers/sokol/src/egl.zig:157`).

**Plan.** A shadow is evaluated in closed form, not drawn as rings. A
backdrop blur works on a reduced copy of what lies beneath it, in a few
passes. A gradient is evaluated at each pixel. A material is a shader
the application supplies through the GPU contract, with the same clip
and coverage as any shape.

**Done when.**

- [ ] each effect matches the reference within
  `17-draw:04-conformance-on-the-reference`'s tolerance on every backend
- [ ] a blur's cost no longer grows with the square of its radius, shown
  by measurement
- [ ] one frame looks the same on an SDR and an HDR target, but for its
  brightness above SDR white

**Waits for** `17-draw:05-renderers-on-zui-draw`, `18-gpu:01-contract`;
and `18-gpu:03-direct3d` and `18-gpu:04-opengl`, added when the queue
was audited on 2026-11-29, so that the material hook and each effect are
written once, on backends of the GPU contract that stay, and not first
on the sokol bridge.

**Spec.** §13.1, §16.2; the material hook is to be written by
`18-gpu:01-contract`.

**Status.** Not started.

## 17-draw:07-vocabulary — A larger vocabulary

The commands can express what the components' approved designs draw.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-06: The draw vocabulary is narrow.** A clip is a rectangle; a
  gradient is linear with two stops; a border has one color; an image
  has no source rectangle; there is no opacity for a group, which is why
  overlays enter by sliding and not fading (ARCHITECTURE.md §7); there
  are no paths, so every icon is a font glyph
  (`core/src/commands.zig:61-133`). A clip inside a rotation scissors to
  its bounding box (`renderers/sokol/src/renderer.zig:419`). The web
  renderer does not draw images at all
  (`renderers/webgl/src/draw_list.zig:261`).

**Plan.** Each addition is an optional command or field with its
lowering, so no renderer breaks: opacity and blending for a group; clips
with rounded corners and under rotation; gradients with more stops and
radial ones; a source rectangle and a fit for images; and an icon drawn
from the paths of `17-draw:10-vector-research` to
`17-draw:13-paths-on-the-gpu`, so an icon need not be a font glyph.

**Done when.**

- [ ] each addition is in SPEC.md §13 with its lowering, and drawn by
  the reference and every backend
- [ ] an overlay fades in, and the rows of ARCHITECTURE.md §7 that wait
  on opacity are closed
- [ ] an icon is drawn from a path with no icon font loaded

**Waits for** `17-draw:06-effects`, `18-gpu:08-retire-sokol`,
`17-draw:08-stacking-contexts`, `17-draw:13-paths-on-the-gpu`.

**Spec.** §13.1, §13.3.

**Status.** Not started.

## 17-draw:08-stacking-contexts — Stacking contexts

A floating element's layer counts within the subtree that encloses it,
so a part inside an overlay paints above the overlay without arithmetic,
a context's commands stay together for group opacity, and an overlay
that must paint above everything says so.

**Grounding** (at `d552051`).

- **The layer is the frame's.** SPEC.md §8.4: a floating element with
  `z = 1` inside one at 101 paints beneath it. Emission records each run
  of commands outside layer 0 (`core/src/emission.zig:422`) and
  `sortLayers` (`:456`) moves them as a stable sort by `z` alone would
  (`:303`).
- **The widgets count layers by hand.** `overlayLayer`, `enterOverlay`,
  `leaveOverlay` and `inEnclosingLayer`
  (`core/zui_widgets/zui_widgets.zig:6871-6924`) keep the enclosing
  overlay's layer in the context's state, and 38 lines of `zui_widgets`,
  `zui_widgets_data` and `zui_widgets_views` name them. An application's
  floating element inside a dialog that does not call `inEnclosingLayer`
  paints beneath the dialog, and nothing reports it.
- **Moving a run away from its ancestors costs three rules.** A floating
  element on another layer begins every transform around it again
  (SPEC.md §10.1; `core/src/emission.zig:685`, and `:615` for an exit
  ghost); `.clip = .target` pushes its clip again in its layer (§8.4);
  and the focus ring is kept aside and drawn after the rest of its layer
  with its clip and transforms begun again (§13.2;
  `core/src/emission.zig:34`, `:173`, `:1007`).
- **Hit testing follows the layer.** `topmostAt` takes the highest `z`,
  then the last painted (`core/src/interaction.zig:264-272`).
- **Group opacity needs a subtree drawn together.**
  `17-draw:07-vocabulary` composites a group offscreen; a floating
  descendant on a higher layer of the frame is drawn outside it.

**Plan.**

- **Contexts.** The root, every floating element, an element declaring
  `.isolate = true` and an element with group opacity start a stacking
  context. Within a context, its own content paints at 0 in declaration
  order, and the contexts it encloses paint by their `z`, stably, a
  negative one beneath its content. A context's commands are contiguous
  in `Frame.commands()`.
- **The escape.** `.stack = .frame` on a floating element puts it in the
  root's context, ordered by its `z` there, for a scrim, a dialog, a
  toast or a tooltip. It still starts a context of its own, so what
  floats inside it counts from it.
- **Order and hits.** Paint order is the walk of contexts, each sorted
  by `z` then declaration; the hit test takes the region painted last,
  so the two cannot disagree. The fast path stays: a frame whose
  floating elements all sit at `z = 0` sorts nothing, and a context
  whose layered runs already come in order moves nothing. Past the limit
  on layered runs a frame is sorted whole, as now, and counted.
- **What it removes.** The widgets' layer helpers, each part's
  `inEnclosingLayer`, and an overlay's layer counted from the one it is
  declared inside; transforms and `.clip = .target` are begun again only
  across the ancestors between a floating element and its context, or
  the whole tree for `.stack = .frame`. The focus ring is drawn at the
  end of its context.
- **Who reads layers.** `checkCommands` (SPEC.md §19.4) checks that each
  context's commands are contiguous instead of that layers never
  decrease; `zui_agent`'s outline (§19.14.3) names an element's context
  and its `z` in it in place of "layer".
- **Measured.** `zig build bench-compare -- d552051` on the box tree,
  the text wall and a scene of nested overlays added to
  `core/bench/bench.zig`, and `zig build counts`, within CI's 2%.

**Done when.**

- [x] the decision is under *Made* and its §22 question is gone
- [x] SPEC.md §8.4, §10.1, §11.1, §13.2, §13.6.3, §19.2 and §19.14.3
  state contexts, `.isolate`, `.stack = .frame` and the order
- [x] a floating element with `z = 1` inside a dialog paints and is hit
  above the dialog with no layer arithmetic, and one with
  `.stack = .frame` inside an isolated card paints above the card's
  siblings, each tested in `core/src/tests/layers.zig`
- [x] no widget computes a layer from another overlay's, and the four
  helpers are gone
- [x] the tour's screenshots and the test card's approved images are
  unchanged but for the dialog's `z`, and the tour's cycle prints
  `diagnostics ok: true`
- [x] the counts grow by no more than 2%, and `bench-compare` shows no
  slowdown: the counts are within 2%; `bench-compare` called two
  slowdowns, which the owner accepted on 2026-12-01

**Waits for** nothing. The owner chose contexts with the escape on
2026-11-29 ("Stacking contexts" under *Made* in `roadmap/decisions.md`).

**Spec.** §8.4, §10.1, §11.1, §13.2, §13.6.3, §19.2, §19.4, §19.14.3.

**Status.** Done.
`setarch -R zig build bench-compare -- b4a64c3 f0f2190 --core 3 --require-quiet`
on 2026-12-01, in benchmarking mode set by `zui-profile setup` (3,699 to
3,700 MHz over every run), over 100 rounds against the noise bands a
calibration of the same setup then measured (a commit against itself
within 0.5%, so every band at its 2% floor), called two scenarios
slower: the box tree's declaration +2.6% (+2.3% to +2.8%), 57.6 µs to
59.0 µs, still within its 69 µs budget, and the documents view's
`endFrame` +3.0% (+2.7% to +3.2%), 5.3 µs to 5.4 µs. Every other time
was within 2%, among them the box tree's `endFrame` +0.9%, warm text
+0.9% and `init` −2.2%; the nested overlays are new at `f0f2190`, 17.2
µs to declare and 40.0 µs to lay out and emit. The owner accepted both
slowdowns on 2026-12-01 rather than profile them first. The owner moved
it ahead of `17-draw:05-renderers-on-zui-draw`. The root, every floating
element and an element declaring `.isolate = true` start a stacking
context; group opacity does not exist yet, and SPEC.md §8.4 says it will
start one when `17-draw:07-vocabulary` brings it. Emission keeps a stack
of open contexts and, for each floating element its context moves (a `z`
other than 0, or `.stack = .frame` inside another context), a block of
its commands and regions; a context sorts its blocks around its own
commands when it ends, an escaping block moving past them toward the
root's, and the root sorts at the end of the frame. A command's `z` is
that of its outermost context but the root's, so `z` still never
decreases and the whole-frame sort past 64 blocks orders the root's
context exactly (`Diagnostics.sorted_whole_frame`); a context inside it
that cannot keep its blocks reports `Diagnostics.unordered_contexts`.
Each hit region keeps where its commands are painted, moved with them,
and `topmostAt` takes the one painted last. `ElementFlags` grew to 32
bits for `isolate`, since keeping `captures_pointer` as a flag kept the
walk's hit-region test one mask, which the counts needed. In
`zui_widgets`, a dialog, a toast, the command palette and a tooltip
declare `.stack = .frame`, dialogs moving from layer 50 to 102 and
toasts from 60 to 104, above the popups' 100 and 101, so a dialog opened
in a popover or declared inside an isolated card covers everything, and
a dialog's scrim and panel share a `z`, so one opened in another covers
it; menus, popovers, dropdowns and the slider's bubble nest in the
context they open in. The owner chose on 2026-11-30 that dialogs take
the frame, and the test card's approved dialog snapshots were approved
again, their scrim and panel moving from `z` 50 and 51 to 102 with no
other change. `zui_testing.checkCommands(frame)` checks each context's
commands contiguous from the element tree. `zig build counts` against
`b4a64c3`, with the new scene "1000 cells, nested overlays" at 443,594
instructions per `endFrame`: the 4096 interactive boxes +1.52%, 4000
children of one parent +1.13%, the 1000 message lookups +1.54% (11
instructions a frame), the box tree +0.21%, the documents view +0.43%,
the tooltip scenes +0.04% and 0.00%, every text scene and depth 64
lower, by up to 1.62%; every row within 2%. The tour's and the test
card's tests pass unchanged, and `zig build smoke` in `hosts/native/`
and `renderers/terminal/` prints `diagnostics ok: true`. `17-draw:09`
and `17-draw:10` build on the rule.

## 17-draw:09-color-filter — A color filter over everything zui draws

A user who chose a color adjustment can have it applied to every pixel
zui puts on screen, whatever drew it, or to all but what the application
marks as a scene, as well as or instead of to the theme's colors.

**Grounding** (at `31c1edc`).

- **The adjustment reaches the theme alone.**
  `Preferences.color_adjustment` moves the status roles' hues and
  lightness, and "images and custom drawing are not recolored" (SPEC.md
  §18.3, `SPEC.md:3605`; `core/zui_design/zui_design.zig:354-358`). A
  chart's series take `Tokens.categories`, which a color adjustment
  leaves as they are.
- **The matrices zui has simulate, they do not correct.**
  `machado_matrices` (`core/zui_design/color_adjustment.zig:31`) show a
  color as a dichromat sees it, for the audit. Applied to the screen
  they would remove differences, not restore them; a filter that helps
  moves what is lost into what is seen (daltonization), which is again
  one 3×3 matrix in linear light per adjustment and strength.
- **No pass touches every pixel of an SDR frame.** Every target blends
  in the sRGB encoding (§13.6.5), so a matrix in linear light cannot be
  applied to each primitive and give the same result; only the
  `scrgb_fp16` target has a present pass over the composited frame
  (SPEC.md:2097). The terminal's cells and the page's drawer
  (`renderers/webgl/web/frame_drawer.mjs`) have none.
- **Some pixels never pass through zui:** a layer the system composites
  (`28-embed:01-embedding-in-spec`), the OS's cursor and its own window
  decorations.

**Plan.**

- **The choice, three switches.** The theme's adaptation becomes a
  choice of its own beside the adjustment, `Preferences` keeping
  `color_adjustment` and gaining `adjust_theme_colors: bool = true`; the
  filter is
  `zui.ColorFilter { adjustment, strength: f32 = 1, scope: enum { off, everything, all_but_exempt } }`,
  the adjustment moving into the core's vocabulary (`zui.design`) so the
  frame can carry it and `zui_design` re-exporting it. The application
  sets it each frame, and the frame carries it, so the wire, the web
  host and an agent's picture see what the user sees.
- **What a scene declares.** An element declaring
  `.color_filter = .exempt`, such as a game's 3D view, a video or a
  photograph being edited, is left as drawn under `all_but_exempt`. Its
  shape and clip are emitted as an exempt region, and the pass blends
  filtered and unfiltered by that region's coverage, so its edge is as
  smooth as any shape's.
- **One pass, at the end.** `zui_draw` adds the pass after the frame is
  composited: decode, the matrix, encode, per pixel, in the reference
  and in each backend, the SDR target gaining a pass only while a filter
  is on. The terminal applies the matrix to each cell's colors; the page
  draws the same pass in WebGL 2.
- **Strength.** The matrices are interpolated by severity, 0 to 1, since
  most color vision differences are partial.
- **What it cannot reach is reported,** once, in `Diagnostics`: a
  system-composited layer, which `28-embed` marks as such.
- **Pictures for checks.** Read-back, `zui_testing`'s comparisons and
  the approved images take the frame before the filter, so a test does
  not depend on a user's choice.
- **The tour.** Settings gains, under "Color adjustments", "Theme
  colors" (a switch), "Whole display" (Off, Everything, Everything but
  scenes) and "Strength"; one of its pages marks an element exempt, so
  the third choice shows.
- **Measured.** The pass's GPU time at 4K on this machine; `counts` and
  `bench-compare` with the filter off, which must show no change.

**To settle.** The daltonization: planned, the error between a color and
its simulation at the chosen severity moved onto the channels left
(Fidaner, Lin and Ozguven), chosen by measuring how far apart the status
roles and the eight categories are under simulation after the filter,
against Viénot, Brettel and Mollon's LMS projection and others the
research finds. What `monochrome` filters, since no matrix gives color
to someone who sees none: planned, nothing beyond the theme's
adaptation, its `Whole display` choices disabled. Whether a floating
descendant of an exempt element is exempt too, which
`17-draw:08-stacking-contexts` decides with the rest of a context. When
`20-input:05-system-settings` reports a filter the OS applies itself
(Windows has one), a System choice follows it, so the two never stack.

**Done when.**

- [ ] SPEC.md §13.6 states the pass, its matrices with their sources,
  the exempt region and what is reported; §18.3 the three switches
- [ ] the reference filters each of the test card's scenes for every
  adjustment, with the same pixels on every machine and in every
  optimize mode, and every backend matches it at the renderer suite's
  four scales
- [ ] an exempt element's pixels are unchanged, and its edge blends by
  its coverage, in a test of `core/src/tests/` and of the suite
- [ ] with the filter off, no pass runs and the counts are unchanged
- [ ] the tour offers the three switches, each changed by keyboard in
  its test; the terminal's dump shows filtered cells

**Waits for** `11-polish:63-color-adjustments-and-high-contrast`,
`17-draw:05-renderers-on-zui-draw`, `19-present:01-contract`,
`18-gpu:03-direct3d`, `18-gpu:04-opengl`, `18-gpu:05-webgl2`.

**Spec.** §13.6, §17.2, §18.3.

**Status.** Not started.

## 17-draw:10-vector-research — Research: lines, curves, shapes and trails

Before zui draws a line, the research says how it should: which
techniques, which primitives, what API, what memory and what it costs,
each answered with prototypes measured on this machine, and whether
shapes anchored between elements are worth having.

**Grounding** (at `31c1edc`).

- **The commands draw no line or curve.** "The views draw theirs in
  boxes: a line of values as a column of boxes every 2 units, at most
  240 to a line, and a curve as boxes along short segments of it"
  (SPEC.md §19.2.2, `SPEC.md:4299`). `sparkline`, `chart`, `timeline`
  and `nodeGraph` do so
  (`core/zui_widgets_views/zui_widgets_views.zig:1213`,
  `most_line_columns` at `:1754`, `most_curve_segments` of 64 at
  `:1773`), which shows as stairs on a slope.
- **Paths are one bullet of `17-draw:07-vocabulary`'s Plan,** "filled
  and stroked paths, which the text rasterizer also fills", with no
  primitive, API or budget behind it.
- **What zui has to build on.** A primitive is one record of 64 bytes
  (§13.6.2), its coverage the exact area of a pixel cut by straight
  edges (§13.6.4). `zui_truetype`'s rasterizer flattens quadratic
  outlines and accumulates their area per cell on the CPU
  (`text/truetype/src/raster.zig:28`, `:55`, `:112`).
- **Edges between elements are placed by hand.** `nodeGraph` runs each
  edge from a port's rim, which it computes from the layout itself
  (`core/zui_widgets_views/tests.zig:662`).

**Plan.** A report, `VECTOR-RESEARCH-<date>-<commit>.md` at the
repository's root as the platform audit is, answering each question with
what was read, what was prototyped and what was measured. Prototypes are
throwaway, on `zui_draw`'s reference and on whatever GPU path exists
when the research is done.

1. **Techniques.** Expanding strokes and filling into triangles on the
   CPU (Lyon, tiny-skia); analytic coverage per segment, as zui's
   rectangles have, for lines, polylines and trails; curves evaluated in
   a shader (Loop and Blinn; Slug's bands); stencil, then cover; signed
   distances; and compute rasterizers in tiles (Vello, Pathfinder), with
   what each needs of a backend in `18-gpu`, and what each costs at 1,
   1.25, 1.5 and 2 times scale.
2. **Primitives.** Lines and polylines, quadratic, cubic and rational
   quadratic curves (exact circles, ellipses and arcs), polygons, and
   what reduces to them: Catmull-Rom, Hermite and B-splines, and NURBS,
   split into rational pieces at their knots, and whether NURBS earn
   their place. Strokes: width, joins, caps, dashes, a gradient along
   the stroke, and trails, whose width, color and alpha vary per point.
   Fills: even-odd and non-zero.
3. **Data and memory.** Points and segment kinds in columns, pools fixed
   at `init` from `Config`, a path that does not fit left out whole and
   counted (§17.2); what is kept between frames, such as an icon's
   flattened outline by its hash; how a chart of more points than pixels
   is reduced (per-column min and max, largest-triangle-three- buckets),
   and by whom; the precision of `f32` at a chart's extremes.
4. **The API.** How an application declares a path: inside an element's
   box, in its units, so layout, clipping, transforms and the stacking
   contexts hold; a builder, slices of points, or both; hit testing on a
   stroke, so an edge can be clicked; semantics and what an agent's
   outline says of a path; its size on the wire; its lowering for a
   renderer that draws none, and the terminal's cells (braille dots).
5. **Shapes between elements.** A shape anchored to elements rather than
   to coordinates: an anchor as an element, a point on its box or border
   (a side and a fraction along it, a corner, the centre) and an offset,
   snapping to points the element declares, routed straight,
   orthogonally or as a curve, for node graphs, diagrams, callouts and a
   tutorial's arrows. The questions: anchors resolved by the core at
   emission, once layout is known, or a module on the public API reading
   the last frame's rectangles, a frame late while anything moves; what
   happens across scrolling, clips, transforms, floating elements and
   stacking contexts, and which context paints it; whether `nodeGraph`
   is simpler on it. The research may conclude it is not worth building,
   and says why.
6. **The scenes measured,** added to `core/bench/bench.zig`: a chart of
   16 series of 2,000 points, a wall of 200 sparklines, 500 node-graph
   edges, 300 icons, a trail of 1,000 points, and 100 shapes between
   elements; each for building the primitives, their bytes, the memory
   fixed at `init`, and GPU time.

**Done when.**

- [ ] the report answers the six questions with its measurements, and
  recommends a technique, a set of primitives, an API and budgets
- [ ] `17-draw:11-paths-in-spec` to `17-draw:14-views-on-paths` are
  rewritten from it, items added or retired as it finds, and what needs
  the owner's choice is under *Open* in `roadmap/decisions.md` and in
  SPEC.md §22

**Waits for** `17-draw:05-renderers-on-zui-draw`.

**Spec.** §13.6, §17.2, §19.2.2, §20.2.

**Status.** Not started.

## 17-draw:11-paths-in-spec — Paths and their mathematics, in the spec

SPEC.md defines what `17-draw:10-vector-research` recommends: the
commands and primitives for paths, their coverage, their API, their
limits and their budgets.

**Grounding.** `17-draw:10-vector-research`'s report.

**Plan.** As `17-draw:01-primitives-in-spec` did for rectangles: the
path commands and what each lowers to (§13.1, §13.3); the primitives and
the coverage of each as code, with its tolerance (§13.6.2, §13.6.4); the
API in the declaration; `Config`'s limits and what happens past them;
budgets proposed for the owner in §20.2.

**Done when.**

- [ ] SPEC.md states each, and the owner has approved the budgets
- [ ] every new public API is exercised in `core/tests/instantiate.zig`,
  and each configuration mistake's message pinned by a compile-error
  case, as stubs where the code is not yet written

**Waits for** `17-draw:10-vector-research`.

**Spec.** §13.1, §13.3, §13.6, §17.2, §20.2.

**Status.** Not started.

## 17-draw:12-paths-in-the-reference — Paths in the scene builder and the CPU reference

The scene builder turns path commands into primitives, and the reference
draws them, the same pixels on every machine and in every optimize mode.

**Grounding.** `17-draw:11-paths-in-spec`.

**Plan.** The core's commands and declaration, the builder's lowering,
and the reference's coverage, reusing `zui_truetype`'s accumulation
where the research found it fits; the research's scenes in
`core/bench/bench.zig`, within their budgets.

**Done when.**

- [ ] the test card gains a scene of paths, approved from the reference
- [ ] the research's scenes meet their §20.2 budgets in benchmarking
  mode, and allocate nothing after `init`
- [ ] a path past a limit is left out whole and counted

**Waits for** `17-draw:11-paths-in-spec`.

**Spec.** §13.6, §20.2.

**Status.** Not started.

## 17-draw:13-paths-on-the-gpu — Paths in every backend

Every GPU backend draws paths, matching the reference.

**Grounding.** `17-draw:12-paths-in-the-reference`.

**Plan.** The shaders and pipelines the research chose, in every
language `18-gpu:02-shaders` writes, for Direct3D, OpenGL and WebGL 2; a
backend added later (`18-gpu:06-vulkan`, `18-gpu:07-webgpu`,
`14-macos:05-metal`) passes the same suite, so draws them too.

**Done when.**

- [ ] each backend passes the renderer suite's scene of paths against
  the reference at its four scales
- [ ] the research's GPU times are met on this machine

**Waits for** `17-draw:12-paths-in-the-reference`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`, `18-gpu:05-webgl2`.

**Spec.** §13.6, §16.8.

**Status.** Not started.

## 17-draw:14-views-on-paths — The views drawn with paths

`zui_widgets_views` draws its lines and curves as paths, not boxes.

**Grounding.** SPEC.md §19.2.2's boxes (`SPEC.md:4299`);
`core/zui_widgets_views/zui_widgets_views.zig:1213`, `:1754`, `:1773`.

**Plan.** `sparkline`, `chart`, `timeline` and `nodeGraph` declare
paths; a chart's series reduced as the research says; the terminal's
lowering of a line. If the research recommends shapes between elements,
`nodeGraph`'s edges take them, and that work is an item of its own.

**Done when.**

- [ ] no view draws a line or curve in boxes, and §19.2.2 says so
- [ ] the tour's Telemetry and Dashboard are compared before and after
  in screenshots, commands per frame and `bench-compare`, and `counts`
  grows by no more than CI's 2% or falls
- [ ] the terminal's dump of every screen cuts nothing short

**Waits for** `17-draw:13-paths-on-the-gpu`.

**Spec.** §19.2.2.

**Status.** Not started.
