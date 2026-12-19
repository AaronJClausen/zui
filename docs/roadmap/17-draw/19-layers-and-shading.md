## 17-draw:19-layers-and-shading — Offscreen layers and application shading

An application draws what a web page draws with WebGL and CSS effects
(glows, frosted glass, film grain, additive light, a soft shadow) on the
GPU, in zui's own drawing, rather than per pixel on the CPU in a content
stream.

**How to take it.** This item settles open decision 7 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Its first slice needs no decision: read what is cited here, measure what
the options below ask to be measured, and write the options into this
file, each with its cost, what it replaces and what it rules out. Then
stop and put them to the owner. Nothing below the first slice starts
until the owner chooses; the choice is then recorded under *Made*, the
open decision and its SPEC.md §22 entry removed, and the plan below
rewritten to what was chosen.

**Grounding** (at `7223f470`, the capability test of 2026-12-16, an
agent's rebuild in zui of a web page's animated sign-in with two WebGL
backdrops, frosted-glass pills and a glass card
(`zui-effect-capability-test`, a sibling of this repository; its
`notes/zui-friction.md` has each finding's detail and
`notes/zui-proposals.md` the agent's proposals)).

- **What it cost to go without.** The page's backdrop is a WebGL
  compositor of fragment shaders (glow, vignette, card glass, chromatic
  aberration, grain and dither), a quarter-resolution two-pass Gaussian
  for the glass, Canvas2D strokes with gradients along them and
  `lighter` compositing, and 1,000 to 16,000 additive beam quads with
  per-vertex data. The agent rebuilt all of it as about 2,900 lines of
  Zig drawing into a `.cpu` stream, with two futex thread pools of 20
  threads: about 12 to 17 ms a frame at 1280×800 and 39 to 45 ms at
  2560×1600 on 20 cores in ReleaseFast, 8.4 cores busy while running,
  where the browser takes under 1 ms on the GPU. Film grain the page
  draws above every element (`z-index: 40`) could only go beneath the
  UI, in the stream.
- **Materials exist, narrowly.** SPEC.md §16.8 (from `SPEC.md:5375`): an
  application's `MaterialDescription` (`gpu/src/gpu.zig:93`) given to
  `zui_gpu_renderer.Renderer(.{ .materials = … })`
  (`renderers/gpu/src/renderer.zig:30`) wraps a GLSL
  `zuiMaterialColor(point, size, fallback)`, reads 8 `f32` parameters,
  draws one rectangle as a batch of its own (§13.6.3) and samples no
  texture. Its `Shaders` holds a source per backend language, HLSL,
  SPIR-V, MSL, WGSL, GLSL and GLSL ES (`gpu/src/contract.zig:161`), so
  an application writes or compiles each; whether Direct3D 12 draws one
  in a window is unproven (`16-defects:78-direct3d-materials`). The CPU
  reference draws a material's fallback color. `Default` carries only
  the pattern material (`renderers/gpu/src/root.zig:40`), and no guide
  names materials, so the agent concluded zui has no application shaders
  (`34-consumers:09-guides-gaps`).
- **The pieces planned separately are one mechanism.**
  `17-draw:06-effects` plans a backdrop blur over a reduced copy of what
  lies beneath, a shadow in closed form and materials on the GPU
  contract; `17-draw:07-vocabulary` plans group opacity and blending;
  `17-draw:08-stacking-contexts` (done) keeps a context's commands
  together for exactly that. A backdrop blur is already a batch boundary
  (*Made*: *Backdrop blur as a scene boundary*). Each is a subtree, or
  what lies beneath one, drawn into a texture at some scale, filtered
  and composited: CSS's `filter`, `backdrop-filter`, `opacity` and
  `mix-blend-mode` share that model.
- **Shadows mean something else than CSS's.** `Shadow.blur` is a
  `1 - smoothstep` fade outside a solid shape (`castShadow` in
  `draw/src/scene_builder.zig`, `shadow` in `draw/src/reference.zig`,
  the GPU shader the same), while CSS's blur is a Gaussian of sigma
  blur/2 centered on the edge; the agent fitted the difference by least
  squares (`blur 48, spread -17, alpha 0.38` for CSS's `0 12 32` on a
  34-unit pill). A zui shadow also paints under a translucent element,
  where CSS clips an outer shadow to outside the border box.
  `BackdropBlur.radius`, by contrast, is a Gaussian sigma
  (`BlurTaps.gaussian`). SPEC.md §9.1 (`SPEC.md:2143`) documents neither
  meaning.
- **Shader sources today** are zui's own, every language committed and
  checked against the reference (`18-gpu:02-shaders`,
  `zig build shaders` and `shaders-check` in `gpu/`, needing
  `glslangValidator` and `spirv-val`); naga is installed on this machine
  (`~/.cargo/bin`). zui links nothing but the system's (SPEC.md §16.8),
  so a compiler at run time is out; one at build time is a tool the
  application's build would need.

**The options to settle** (open decision 7).

1. **One layer mechanism** (planned): an element may be drawn into a
   texture of its own at a scale it names (¼, ½, 1), filtered (a
   Gaussian of a sigma), and composited with an opacity and a blend
   mode; a backdrop blur is the same over what lies beneath. Group
   opacity, backdrop blur, a blurred depth layer and frosted glass are
   then cases of it, and `17-draw:06-effects` and
   `17-draw:07-vocabulary` are re-planned on it. The other option keeps
   them separate features as planned. Measure: what one layer costs on
   the GPU renderer at 1280×800 and 2560×1600, at ¼ and 1, on OpenGL and
   Vulkan here.
2. **Materials that read textures:** a material may sample the layer
   beneath it, or a layer its element names, and may draw above its
   element's children rather than in place of its background, so grain
   covers text. Or materials stay color-only.
3. **The shading language.** (a) One portable source, WGSL or a GLSL
   subset, compiled at build time by a tool zui pins (naga), the
   application's build running it; (b) a source for each backend
   language, as now, written by the application; (c) a small expression
   language in Zig, compiled by zui at comptime into each language and
   also evaluated by the CPU reference. Settle with (4).
4. **The CPU reference and a material:** the reference draws the
   fallback color, as now, and approved images show no material; or a
   material carries a Zig function the reference evaluates per pixel, so
   the reference, the CPU renderer and the terminal agree with the GPU.
5. **Blend modes:** which (add or `plus-lighter`, screen, multiply,
   overlay), and whether on layers only (planned) or on every primitive,
   which ends batches.
6. **Meshes:** none now (planned), the beams being a material or a
   `.gpu` stream (`31-compute`); or `ui.mesh(vertices, indices, …)` with
   a fixed vertex format, user data and a material.
7. **Shadows:** `Shadow.blur` becomes CSS's (a Gaussian of sigma blur/2,
   in closed form with `erf`, as `17-draw:06-effects` already plans a
   closed form) and an outer shadow is clipped to outside its element
   (planned), every approved image with a shadow approved again; or
   today's falloff stays and is documented, with a `Shadow.gaussian`
   beside it.

**Plan.** Slice 1, the options above with their measurements, then the
owner's choice. After it: SPEC.md §9.1, §13.6 and §16.8 written to the
choice; `17-draw:06-effects` and `17-draw:07-vocabulary` re-planned on
it, or merged into items this file then names; the implementation filed
as items in `17-draw` and `18-gpu`, in dependency order, each with its
measurement; `34-consumers:09-guides-gaps` told what the guides say.

**Done when.**

- [ ] open decision 7 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was chosen, and its §22 entry is gone
- [ ] the items that build it are in the queue, and this file names them
- [ ] those items' *Done when* includes the capability test's two
  backdrops, the glass card and the grain drawn by zui on the GPU, with
  no `.cpu` stream, at under 2 ms of GPU time at 2560×1600 here

**Waits for** nothing; its implementation waits for
`17-draw:05-renderers-on-draw`, as `17-draw:06-effects` does.

**Spec.** §9.1, §13.6, §16.8, §22.

**Status.** Not started; next, slice 1.
