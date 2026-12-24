## 18-gpu:14-application-shaders — An application's shaders, in Slang

An application writes an effect once, in Slang, and it is drawn and
checked on every target.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`)). A material takes up to six sources
today and the CPU reference draws its fallback color. Tried on
2026-12-24:

- **On the CPU.** slangc refuses a fragment stage for C++, but writes a
  plain function, which `zig c++` compiles for glibc, musl and Windows
  once Slang's own prelude header replaces the one it inlines. Reaching
  the terminal, `wasm32-freestanding` and its speed were not tried.
- **How far results part.** Four effects over 1280×800, on glibc and
  musl with and without fused multiply-add, the RTX 2060 SUPER on OpenGL
  and Vulkan, the UHD 630 on Vulkan and SwiftShader. A glow and vignette
  (`exp`, `pow`), waves (`sin`) and grain from an integer hash differ by
  at most 1 level of 255, in at most 0.5% of pixels. Grain from
  `fract(sin(x) * 43758.5453)` differs in 82% to 90% of pixels on a GPU
  by up to its whole strength, though its mean, spread and neighbors
  agree. On the CPU the cause is mostly fused multiply-add, not the
  library.
- **The `sin` trick is not slower** than the integer hash: both 0.004 ms
  a 1920×1080 pass on the RTX 2060 SUPER, and roughly 0.01 against 0.16
  ms on the UHD 630. So it is allowed.

**Plan.**

- A material is a Slang function. Its author's build runs slangc, and
  naga for WebGL 2 and OpenGL, and the output may be committed, so that
  building the application needs neither. Where naga fails, a
  hand-written GLSL ES source takes its place.
- The CPU version is generated from the same source and required, and
  the reference, the CPU renderer and the review draw it. If generation
  proves unfit, a hand-written Zig function is required instead, and its
  absence is a compile error.
- **The tolerance is 2 levels a channel,** one for the effect and one
  for the blend. zui keeps no mathematics of its own for it.
- **Noise is marked,** as in `zuiNoise(value, strength)`. A test draws
  the scene with each marked value at its mean, held to 2 levels at
  every pixel; then with the noise, compared with the same GPU's picture
  without it: no pixel further than the strength and the tolerance, the
  mean unmoved, the spread within 5% of the reference's, and neighbors
  unrelated. The quiet program exists only in tests.
- **A fragile effect is found:** the CPU version is drawn with and
  without fused multiply-add, and one that parts by more than 2 levels
  unmarked is reported, naming the mark.
- Noise that displaces or cuts, such as a dissolve, is not covered by
  its strength: the guide sends it to an integer hash, or the eye.

**Done when.**

- [ ] a glow, a vignette and grain by the `sin` trick, each written
  once, pass on every backend here against the generated reference
- [ ] grain left out, twice as strong, tinted or striped each fails the
  noise check, and unmarked grain is reported
- [ ] an application builds from committed output with no shader tool
  installed
- [ ] the guides say what to install, what to mark and what a hard edge
  or a hash costs in sameness

**Waits for** `18-gpu:13-slang-shaders`.

**Spec.** §13.6, §16.8.

**Status.** Not started.
