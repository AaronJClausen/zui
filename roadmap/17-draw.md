# 17-draw: Drawing

Stage 17 of SPEC.md §21, in waves 1, 2 and 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.5): `zui_draw`: the
primitives and each shape's coverage in the spec, the scene builder, the
CPU reference, conformance against the reference, every renderer on the
stage; effects on it; a larger vocabulary: group opacity, rounded and
rotated clips, more gradients, image source rectangles, paths. One place
turns a frame's commands into what an output executes, and a CPU
renderer says what the right pixels are. Nothing here needs a platform.

**Done when:** every pixel on every target comes through `zui_draw`; the
reference's pixels are identical on every machine and optimize mode; the
renderer suite compares with it at scales of 1, 1.25, 1.5 and 2; no file
calls sokol_gl, and raylib is gone.

**Status.** In progress: `17-draw:01-primitives-in-spec`,
`17-draw:03-cpu-reference` and `17-draw:04-conformance-on-the-reference`
are done, and `17-draw:02-scene-builder` has its package and builder.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `17-draw:01-primitives-in-spec` The primitives and their mathematics, in the spec | done |
| `17-draw:02-scene-builder` The scene builder | in progress: the text wall's budget waits on `16-defects:14-builder-glyph-path` |
| `17-draw:03-cpu-reference` The CPU reference renderer | done |
| `17-draw:04-conformance-on-the-reference` Conformance against the reference | done; `test-draw` holds WebGL to interiors alone until `17-draw:05` |
| `17-draw:05-renderers-on-zui-draw` The renderers on the drawing stage | not started |
| `17-draw:06-effects` Effects on the new pipeline | not started |
| `17-draw:07-vocabulary` A larger vocabulary | not started |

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

- [ ] `zui_draw` builds for `wasm32-freestanding` and every target the
  core does, and allocates nothing after `init`
- [ ] every command the core can emit becomes primitives, checked on the
  test card and every screen of the tour
- [ ] an overflow and a run-time lowering each appear in the frame's
  diagnostics by name
- [ ] a benchmark scenario and instruction counts for building a frame's
  primitives are in CI, within the budgets
  `17-draw:01-primitives-in-spec` set

**Waits for** `17-draw:01-primitives-in-spec`.

**Spec.** §3.1, §13.3, §17.2; the primitives as
`17-draw:01-primitives-in-spec` writes them.

**Status.** In progress: everything is built, and one budget is missed
by code this item did not write. The Grounding's citations hold at
`d2450e6`: `renderers/webgl/src/draw_list.zig` imports no backend, and
`contextConfig` is at `core/zui_app/zui_app.zig:32`.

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
wall to 1,240,203 instructions a frame and its median build in normal
mode to 143 µs; the budget waits on a measurement in benchmarking mode.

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

- [ ] no file calls sokol_gl, and `renderers/raylib/` is gone
- [ ] one outline, one gradient, one shadow and one set of blur taps
  exist in the repository
- [ ] the tour and the test card run on Windows, Wayland, X11 and the
  web, and pass `17-draw:04-conformance-on-the-reference`'s suite
- [ ] bytes uploaded and draw calls for the tour's frames are measured
  before and after

**Waits for** `17-draw:04-conformance-on-the-reference`.

**Spec.** §3.2, §16.2.

**Status.** Not started.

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

**Waits for** `17-draw:05-renderers-on-zui-draw`, `18-gpu:01-contract`.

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
radial ones; a source rectangle and a fit for images; filled and stroked
paths, which the text rasterizer also fills, so an icon need not be a
font glyph.

**Done when.**

- [ ] each addition is in SPEC.md §13 with its lowering, and drawn by
  the reference and every backend
- [ ] an overlay fades in, and the rows of ARCHITECTURE.md §7 that wait
  on opacity are closed
- [ ] an icon is drawn from a path with no icon font loaded

**Waits for** `17-draw:06-effects`, `18-gpu:08-retire-sokol`.

**Spec.** §13.1, §13.3.

**Status.** Not started.
