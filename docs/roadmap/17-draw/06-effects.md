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

**Waits for** `17-draw:05-renderers-on-draw`, `18-gpu:01-contract`; and
`18-gpu:03-direct3d` and `18-gpu:04-opengl`, added when the queue was
audited on 2026-11-29, so that the material hook and each effect are
written once, on backends of the GPU contract that stay, and not first
on the sokol bridge.

**Spec.** §13.1, §16.2; the material hook is to be written by
`18-gpu:01-contract`.

**Status.** Not started.
