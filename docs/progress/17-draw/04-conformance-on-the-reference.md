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
