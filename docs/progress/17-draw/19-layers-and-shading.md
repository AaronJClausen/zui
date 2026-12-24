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

**Grounding** (checked at `ff005686`; from the capability test of
2026-12-16, an agent's rebuild in zui of a web page's animated sign-in
with two WebGL backdrops, frosted-glass pills and a glass card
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
- **Materials exist, narrowly.** SPEC.md §16.8 (from `SPEC.md:5546`): an
  application's `MaterialDescription` (`gpu/src/gpu.zig:93`) given to
  `zui_gpu_renderer.Renderer(.{ .materials = … })`
  (`renderers/gpu/src/renderer.zig:31`) wraps a GLSL
  `zuiMaterialColor(point, size, fallback)`, reads 8 `f32` parameters,
  draws one rectangle as a batch of its own (§13.6.6) and samples no
  texture. Its `Shaders` holds a source per backend language, HLSL,
  SPIR-V, MSL, WGSL, GLSL and GLSL ES (`gpu/src/contract.zig:212`), so
  an application writes or compiles each; every backend draws one in SDR
  and HDR windows (`16-defects:78-direct3d-materials`). The CPU
  reference draws a material's fallback color. `Default` carries only
  the pattern material (`renderers/gpu/src/root.zig:42`). No guide named
  materials then, so the agent concluded zui has no application shaders;
  `plugins/zui/guides/design.md` names them since
  `34-consumers:09-guides-gaps`.
- **The pieces planned separately are one mechanism.**
  `17-draw:06-effects` built a backdrop blur over a reduced copy of what
  lies beneath (`BackdropReduction`), a shadow in closed form and
  materials on the GPU contract, and waits only for its OpenGL check;
  `17-draw:07-vocabulary` plans group opacity and blending;
  `17-draw:08-stacking-contexts` (done) keeps a context's commands
  together for exactly that. A backdrop blur is already a batch boundary
  (*Made*: *Backdrop blur as a scene boundary*). Each is a subtree, or
  what lies beneath one, drawn into a texture at some scale, filtered
  and composited: CSS's `filter`, `backdrop-filter`, `opacity` and
  `mix-blend-mode` share that model.
- **Shadows mean something else than CSS's.** `Shadow.blur` is a
  `1 - smoothstep` fade outside a solid shape (`castShadow`,
  `draw/src/scene_builder.zig:1549`; `shadow`,
  `draw/src/reference.zig:435`; the GPU shader the same), while CSS's
  blur is a Gaussian of sigma blur/2 centered on the edge; the agent
  fitted the difference by least squares
  (`blur 48, spread -17, alpha 0.38` for CSS's `0 12 32` on a 34-unit
  pill). A zui shadow also paints under a translucent element, where CSS
  clips an outer shadow to outside the border box.
  `BackdropBlur.radius`, by contrast, is a Gaussian sigma
  (`BlurTaps.gaussian`). SPEC.md now says both: §9.1 (`SPEC.md:2208` and
  `SPEC.md:2215`), and §13.6.4, which says the shadow "is not a
  Gaussian".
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

**The options, measured.** On 2026-12-23, on an i9-10900K and an RTX
2060 SUPER under Linux, in ReleaseFast unless said, with other work
running and the CPU not in benchmarking mode. GPU times are the fastest
of 30, from a throwaway benchmark drawing straight on `zui_gpu` with
zui's own blur pipelines; Vulkan and OpenGL are given as "Vulkan /
OpenGL". The names in the snippets are proposals.

*1. Layers.* What a window-sized layer adds to drawing the same element
directly, in ms. Sigma is in the layer's pixels, so 5.5 at ¼ and 21 at 1
blur the scene about equally wide.

| Layer | 1280×800 | 2560×1600 |
|---|---|---|
| ¼, 8-bit, no filter | 0.005 / 0.010 | 0.013 / 0.014 |
| 1, 8-bit, no filter | 0.028 / 0.020 | 0.069 / 0.065 |
| ¼, half-float, no filter | 0.007 / 0.011 | 0.017 / 0.017 |
| 1, half-float, no filter | 0.033 / 0.036 | 0.127 / 0.124 |
| ¼, half-float, sigma 5.5 | 0.043 / 0.045 | 0.117 / 0.115 |
| 1, half-float, sigma 5.5 | 0.406 / 0.416 | 1.605 / 1.613 |
| 1, half-float, sigma 21 | 1.240 / 1.249 | 4.935 / 4.966 |

- **One mechanism.** An element's subtree is drawn into a texture,
  filtered and composited; a backdrop blur is the same over what lies
  beneath, on the passes already built.

  ```zig
  ui.open(.{ .effects = &.{ .layer = .{ .opacity = 0.6, .blur = 22, .blend = .screen } } });
  ```

  It replaces the separate plans for group opacity and blending in
  `17-draw:07-vocabulary`. It rules out nesting without a limit: layers
  need textures fixed at start, so a count and a size, and past them an
  element is drawn without its layer and reported. It makes later work
  harder in one place: whatever draws a subtree must know its target's
  size, scale and format.

- **A scale the application names, or one zui picks.** At full size a
  wide blur costs about 30 to 40 times what it does at ¼. A scale named
  by hand makes the costly case the default, and a low one without a
  blur softens text. zui already picks the reduction for a backdrop
  blur.

- **Separate features.** Each is simpler alone, and nothing built
  changes. Group opacity still needs the texture, so the saving is
  small, and a blurred depth layer and blending each need another path
  later.

*2. Materials that read textures.* One material over the whole window,
in ms; the finish pass samples what lies beneath and adds noise, grain
and dither.

| Material | 1280×800 | 2560×1600 |
|---|---|---|
| glow | 0.024 / 0.029 | 0.096 / 0.120 |
| vignette | 0.013 / 0.012 | 0.049 / 0.049 |
| grain | 0.014 / 0.013 | 0.050 / 0.050 |
| finish, sampling beneath | 0.025 / 0.027 | 0.111 / 0.108 |

- **Sampling, and drawing above the children.**

  ```zig
  ui.open(.{ .effects = &.{ .overlay = .{ .material = grain, .reads = .beneath } } });
  ```

  It replaces the `.cpu` stream for grain, glass and color grading. Each
  such material ends a batch and needs a copy of what it reads, which
  the times above leave out. It rules out reading the target while
  drawing into it, and makes a renderer without layers lower one more
  thing. A material above text can hide it, and the audit does not
  measure text over a material.

- **Color only.** Nothing changes, and grain over text stays impossible
  except as a plain translucent color, which needs only the drawing
  order. Refraction and overlay blending stay in a stream.

*3. The shading language.*

- **(a) One WGSL or GLSL source, through naga.**

  ```zig
  const film = zui_gpu.materialFromWgsl(b, b.path("src/film.wgsl")); // in build.zig
  ```

  naga 30.0.2 is a 6.7 MB program, MIT or Apache-2.0. It wrote one
  material to each of SPIR-V, HLSL, MSL, WGSL and GLSL ES in 2.0 to 2.4
  ms (best of 10, with process start), from WGSL and from Vulkan GLSL,
  and refused none. Its page offers only `cargo install`, so zui would
  pin a build of its own or ask each application's machine for Rust;
  building it was not timed, since nothing could be installed. Its HLSL
  puts samplers behind a heap of its own and uniforms in another space
  than zui's root signature, and its GLSL renames textures and blocks,
  so zui must rewrite its output. HLSL and MSL were not compiled: fxc
  and a Mac are not here. It replaces six sources by one, but leaves the
  reference without the material unless it is written again in Zig.

- **(b) A source for each language, as now.** It costs zui nothing. The
  application writes up to six, or its users on the others see the
  fallback. Nothing keeps the six the same.

- **(c) An expression language in Zig.**

  ```zig
  pub fn vignette(x: anytype, y: @TypeOf(x), width: @TypeOf(x), height: @TypeOf(x)) @TypeOf(x) {
      const cx = width.mul(x.of(0.5));
      const cy = height.mul(x.of(0.5));
      const reach = cx.mul(cx).add(cy.mul(cy)).sqrt();
      return unit(distance(x, y, cx, cy).div(reach).sub(x.of(0.45)).div(x.of(0.55))).mul(x.of(0.72));
  }
  ```

  The capability test's glow, vignette and grain, composed, take about
  45 lines and twelve operations: add, sub, mul, div, min, max, sqrt,
  floor, fract, mix, a comparison that selects, and constants. The
  test's ribbons and beams would add sin, exp, pow and a sample of a
  layer. A prototype emits GLSL and WGSL that validate, and evaluates
  the same source on the CPU. HLSL and MSL differ in names. SPIR-V needs
  a writer of modules that holds zui's coverage code too, which is most
  of the work. It rules out pasting a shader from the web, and a loop is
  unrolled at comptime. It reads worse than a shader, as Zig has no
  operators to overload.

*Direct3D 12 is open in all three.* zui gives it DXBC, compiled by fxc
from the Windows SDK, which this machine lacks. So (a) and (c) end in
HLSL text that the application's build compiles where fxc is found;
elsewhere the material is its fallback on Direct3D 12, or the
application lists Vulkan first.

*4. The reference and a material.* The three materials above over
1280×800, one thread, in a loop of its own and not inside the reference:

| How the function is called | ReleaseFast | ReleaseSafe | Debug |
|---|---|---|---|
| a flat color, for each pixel | 9.4 ms | 12.4 ms | 48.9 ms |
| the materials, for each pixel | 34.3 ms | 35.3 ms | 371 ms |
| the materials, eight pixels at a time | 4.4 ms | 4.1 ms | 129 ms |

- **The fallback color.** It costs nothing, and a picture for review or
  a test never shows the material.

- **A Zig function.** With (c) it is the same source:

  ```zig
  const film: zui_gpu.MaterialDescription = zui_gpu.material(.{ .name = "film", .color = filmColor });
  ```

  With (a) or (b) it is a second source that can drift. Either way the
  reference draws the tour's screens in 81 to 199 ms each here
  (`bench-reference`, fastest of 20), so a material by eights is small
  beside a screen. `sin`, `exp` and `pow` must be zui's own for the
  pixels to be the same on every machine, and the GPU is compared within
  a tolerance. The terminal can take a color for each cell from it.

*5. Blend modes.*

- **`plus_lighter` on every primitive.** Premultiplied color with an
  alpha of 0, under the blending zui has, adds. It needs no pipeline and
  ends no batch. It has no time of its own to measure.

  ```zig
  canvas.line(from, to, .{ .color = accent, .blend = .plus_lighter });
  ```

- **Screen and multiply** are fixed-function blends, a pipeline each for
  every target format. On a layer that is one more batch where a layer
  already ends one; on every primitive each change of mode ends a batch.
  Multiply is exact only over an opaque target.

- **Overlay** depends on what lies beneath, so it is a material that
  samples it: the finish pass above, 0.11 ms at 2560×1600.

- **On layers only, as planned,** is the smallest, but turns each
  additive line into a layer, or all of them into one.

*6. Meshes.* The grid page, whole, in ms at 2560×1600 at a scale of 2,
its beams additive quads, one instanced draw with no vertex buffer:

| Beams | at full size | in a layer at ½ |
|---|---|---|
| 1,000 | 0.98 / 1.03 | 0.90 / 0.94 |
| 4,000 | 1.40 / 1.48 | 1.03 / 1.08 |
| 16,000 | 3.04 / 3.20 | 1.50 / 1.56 |

- **None.** One material cannot draw thousands of beams at this cost,
  since each pixel would visit every beam. They would stay in a `.gpu`
  stream, with a device and shaders of the application's own.

- **Instanced quads of a material.** The contract draws this today.

  ```zig
  ui.quads(beams.items, .{ .material = beam, .blend = .plus_lighter }); // a rectangle, a turn and 8 numbers each
  ```

  It needs a limit on quads and a place in the wire and the record. It
  rules out free triangles.

- **`ui.mesh`.** It draws anything, and brings a vertex format, index
  buffers and edges without zui's coverage, into every backend, the
  reference and the web. It was not measured: the contract has no vertex
  buffer to measure with.

*7. Shadows.*

- **CSS's.** A Gaussian of sigma blur/2, clipped to outside the element.

  ```zig
  .shadow = .{ .color = .rgba(0x00000061), .offset = .{ 0, 12 }, .blur = 32 } // CSS's 0 12px 32px
  ```

  In closed form across a row and four samples down, it is at most 0.029
  from the exact Gaussian (0.014 at blurs of 16 and more), inside the 5%
  CSS allows; one filling the window costs 0.172 / 0.200 ms at
  2560×1600. Two of the test card's seven approved scenes hold a shadow,
  `dialog` and `focused`, as do the five approved hashes of the
  reference's test of every kind. The review's verdicts were not
  searched part by part. Today's shadow is solid to its edge, where a
  Gaussian is at half, and the two differ by up to 0.72 of the shadow's
  alpha, so the elevations of §18.7 are tuned again. The closed form is
  for round corners; continuous and chamfered ones need an
  approximation.

- **Today's, with `Shadow.gaussian` beside it.** No image changes. Two
  falloffs stay in every backend, and a value copied from CSS looks
  wrong until its author finds the second field.

**Recommended.**

1. One layer mechanism, since every case shares its passes; I part from
   the plan in letting zui pick the scale from the blur, since the wrong
   one costs up to 40 times more.
2. Materials that sample what lies beneath and may draw above the
   children, as planned, since the grain and finish passes cost 0.05 to
   0.11 ms at 2560×1600.
3. (c), the Zig expression language, with (b) kept for a shader it
   cannot say, since only it gives the reference and every backend one
   source; its SPIR-V writer is the risk, so that is built first, and if
   it fails the choice falls back to (a).
4. A function the reference evaluates, eight pixels at a time, since
   with (c) it is free to write and pictures then show what users see.
5. `plus_lighter` on every primitive, where I part from layers only,
   since it ends no batch; screen and multiply on layers; overlay in a
   material.
6. Instanced quads of a material, where I part from none, since nothing
   else of zui's draws the test's beams; no general meshes.
7. CSS's shadow, as planned, since few approved images change and values
   from the web then mean what they say.

**What the choice changes elsewhere.**

- **Items.** `17-draw:07-vocabulary` gives group opacity and blending to
  the layer's item. `17-draw:06-effects` is built and keeps its blur;
  its shadow changes in a new item. New items, in order: the shadow;
  layers; `plus_lighter`; the expression language, SPIR-V first;
  materials that sample; quads. `28-embed:07-cpu-producers` is scoped
  after them.
- **SPEC.md.** §9.1 (`Effects`, `Shadow`), §13.1 and §13.3 (the commands
  and their lowering), §13.6.2 to §13.6.6, §16.8 (materials, layer
  textures), §17 (the new limits), §18.7 (elevations), §20.2 only if the
  owner wants a budget for a layer, and §22's question 3 removed.
- ***Made*.** (c) reopens *How each shader language is produced*, which
  turned down generating every language at comptime for zui's own
  shaders; the entry stands for those, and gains the application's as an
  exception. (a) reopens it too, for a tool in the application's build.
  *Backdrop blur as a scene boundary* stands, and layers follow it.

**Whether *Done when* can be met.** The first three lines need only the
owner's choice and the documents. The fourth can be met, with one limit:

- The prism page, whole, took 0.71 / 0.79 ms at 2560×1600 at a scale of
  2 and 0.93 / 0.99 ms at a scale of 1. The grid page with up to 4,000
  beams stays under 1.5 ms.
- With 16,000 beams it misses 2 ms at full size at a scale of 2 (3.04 /
  3.20) and meets it with the beams in a layer at ½ (1.50 / 1.56).
- These pages are ports with simplified constants, not compared with the
  test's own pictures, and hold no UI over them. The Vulkan and OpenGL
  grid pages differ by up to 65 levels of 255 in some pixel, whose cause
  was not looked into. The items must measure the real ones.

**Plan.** Slice 1, the options above with their measurements, then the
owner's choice. After it: SPEC.md §9.1, §13.6 and §16.8 written to the
choice; `17-draw:06-effects` and `17-draw:07-vocabulary` re-planned on
it, or merged into items this file then names; the implementation filed
as items in `17-draw` and `18-gpu`, in dependency order, each with its
measurement; `34-consumers:09-guides-gaps` told what the guides say.

**Done when.**

- [x] open decision 7 is settled by the owner and recorded under *Made*
- [x] SPEC.md says what was chosen, and its §22 entry is gone
- [x] the items that build it are in the queue, and this file names them
- [x] those items' *Done when* includes the capability test's two
  backdrops, the glass card and the grain drawn by zui on the GPU, with
  no `.cpu` stream, at under 2 ms of GPU time at 2560×1600 here

**Waits for** nothing; its implementation waits for
`17-draw:05-renderers-on-draw`, as `17-draw:06-effects` does.

**Spec.** §9.1, §13.6, §16.8, §22.

**Status.** Done: the owner settled open decision 7 on 2026-12-24
(`docs/roadmap/decisions.md`, *Made*). It is built by
`18-gpu:12-slang-proof`, `18-gpu:13-slang-shaders`,
`17-draw:20-css-shadows`, `17-draw:21-layers`,
`17-draw:22-additive-blending`, `18-gpu:14-application-shaders`,
`17-draw:23-sampling-materials` and `17-draw:24-material-quads`, in that
order.

**Changes.** The shading language is Slang, with naga for WebGL 2 and
OpenGL, in place of the expression language in Zig recommended above,
and zui's own shaders move to it too. Everything else is as recommended.
