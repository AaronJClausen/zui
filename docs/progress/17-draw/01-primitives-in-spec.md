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
