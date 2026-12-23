## 17-draw:06-effects — Effects on the new pipeline

Blur, shadow, gradient and materials cost what they should and look the
same in SDR and HDR.

**Grounding** (at `d785de22`; the audit's finding F-05 was of the sokol
renderer, which `18-gpu:08-retire-sokol` removed).

- **A shadow, a gradient and a material are already per pixel.** Each
  backend evaluates a shadow in closed form and a gradient in OKLab at
  each pixel, from the formulas of the CPU reference
  (`draw/src/reference.zig`, `gpu/src/shaders/`), and a material is the
  application's shader with a rectangle's clip and coverage
  (`pipelines.material`).
- **A blur's cost grew with its radius, to a cap.** It was two passes
  over its region at full size, a Gaussian along rows and then columns,
  at most 129 taps each, so linear in the radius, not its square; wider
  than 42.7 pixels it was drawn at 42.7. Over 2560 × 1440 pixels a blur
  of 42 took 8.5 ms.
- **The reference drew a backdrop blur only when asked.** `CpuRenderer`
  drew its tint, so the renderer suite compared no blur.
- **Blending is the same in SDR and HDR.** Every frame blends in sRGB's
  encoding, in an `rgba8_unorm` or `rgba16_float` scene, and only the
  present pass decodes to linear scRGB. No test compared the two.

**Plan.** A shadow is evaluated in closed form, not drawn as rings. A
backdrop blur works on a reduced copy of what lies beneath it, in a few
passes. A gradient is evaluated at each pixel. A material is a shader
the application supplies through the GPU contract, with the same clip
and coverage as any shape.

**Done when.**

- [x] each effect matches the reference within
  `17-draw:04-conformance-on-the-reference`'s tolerance on every backend
- [x] a blur's cost no longer grows with the square of its radius, shown
  by measurement
- [x] one frame looks the same on an SDR and an HDR target, but for its
  brightness above SDR white

**Waits for** `17-draw:05-renderers-on-draw`, `18-gpu:01-contract`; and
`18-gpu:03-direct3d` and `18-gpu:04-opengl`, added when the queue was
audited on 2026-11-29, so that the material hook and each effect are
written once, on backends of the GPU contract that stay, and not first
on the sokol bridge.

**Spec.** §13.1, §16.2; the material hook is to be written by
`18-gpu:01-contract`.

**Status.** Done: checked on Direct3D 12 and Vulkan (an NVIDIA RTX 2060
SUPER, Windows 11), on Vulkan, OpenGL and OpenGL ES on Linux with the
same card, and, by the renderer suite and `test-draw`, on WebGL 2.

- **Each effect matches the reference.** `effects match the reference`
  in `renderers/gpu/src/effects_conformance.zig` draws, in `.sdr` and
  `.scrgb_fp16` at scales of 1, 1.25 and 2, shadows and glows at five
  blurs in every corner shape, one row transformed; gradients at eight
  angles in either color type; backdrop blurs of radii 3 to 90, past the
  target's edges, rotated and over each other; and a material in a
  rounded shape under a clip, against a rectangle of its color. Each is
  within the tolerance of the kinds that drew each pixel. `CpuRenderer`
  now draws a backdrop blur, so the renderer suite compares one too: at
  most 2 levels apart in `.sdr` and 1.4 in `.scrgb_fp16`.

- **A blur's cost no longer grows with its radius.** From a radius of 8
  pixels what lies beneath is reduced, blurred and enlarged
  (`zui_draw.BackdropReduction`), up to 64 times, so the widest radius
  is 512 pixels, not 42.7. Narrower blurs are drawn as before. The
  reference reduces the same way, within 1.5 levels of the full-size
  Gaussian. The time of one blur over 2560 × 1440 pixels, the fastest of
  15 before and of 30 after, with other work running on the machine
  (`cd renderers/gpu && zig build bench-blur -- --repeats 30`, to be run
  again on an idle one):

  | Radius | Direct3D 12 before | after | Vulkan before | after |
  |---|---|---|---|---|
  | 4 | 1.14 ms | 1.18 ms | 1.10 ms | 1.10 ms |
  | 8 | 1.88 ms | 0.62 ms | 1.84 ms | 0.55 ms |
  | 16 | 3.41 ms | 0.44 ms | 3.34 ms | 0.37 ms |
  | 42 | 8.51 ms | 0.49 ms | 8.42 ms | 0.42 ms |
  | 80 | 8.72 ms (as 42.7) | 0.73 ms | 8.56 ms (as 42.7) | 0.57 ms |

- **One frame is the same in SDR and HDR.**
  `effects are the same in SDR and HDR` draws translucent fills, a
  gradient, a shadow and two blurs into both and compares them up to SDR
  white: at most 1.91 levels apart, an SDR target rounding after each
  layer.

- **WebGL 2** passes `test-gpu` and `test-draw` in `hosts/web/`, run in
  headless Chrome: every pipeline compiles, and the renderer suite,
  which draws a backdrop blur, and the tour's frames match the
  reference. `effects_conformance.zig` itself runs only on the native
  backends.

- **On Linux,** on 2026-12-23, `zig build conformance` passes in
  `renderers/gpu/`, `gpu/gl/` and `gpu/vulkan/`, in Wayland and in X11
  windows: OpenGL and OpenGL ES are within 2 levels of the reference in
  `.sdr` and 1.4 in `.scrgb_fp16`, and one frame differs by at most 1.91
  between the two. `shaders-check-wgsl` passes there, and CI's Mac
  compiles the MSL. One blur over 2560 × 1440 pixels, the fastest of 30,
  with other work running:

  | Radius | Vulkan | OpenGL | OpenGL ES |
  |---|---|---|---|
  | 4 | 1.07 ms | 1.15 ms | 1.16 ms |
  | 8 | 0.53 ms | 0.60 ms | 0.60 ms |
  | 16 | 0.36 ms | 0.42 ms | 0.42 ms |
  | 42 | 0.42 ms | 0.48 ms | 0.48 ms |
  | 80 | 0.57 ms | 0.65 ms | 0.64 ms |
