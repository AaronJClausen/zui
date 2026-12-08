## 18-gpu:02-shaders — The shaders

One small set of shaders, in every language a backend needs, known to
agree.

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

**Plan.** The set is fixed by `17-draw:01-primitives-in-spec`: the
primitives, the blur's passes, the material hook, the present. Each
language's version is checked against the reference's pixels, so
agreement is tested, not assumed. Nothing is compiled while frames are
drawn. The drawing pipeline is also made with `replace` blending, which
a content stream's hole draws with (SPEC.md §13.6.5, §16.9.7).

**Done when.**

- [x] every shader exists for HLSL, GLSL and GLSL ES, SPIR-V, WGSL and
  Metal's language
- [x] each is checked against the reference by the backend that uses it,
  and the ones with no backend yet are at least compiled in CI
- [x] sokol-shdc and its generated files are gone

**Settled.** Each language is written by hand from the spec's
mathematics, the default (`docs/roadmap/decisions.md`). GLSL 3.30 core,
GLSL ES 3.00 and Vulkan's GLSL share one source per stage, each given
its dialect's preamble at comptime; the Vulkan GLSL is compiled to
SPIR-V offline by `zig build shaders` in `gpu/`, and the SPIR-V
committed. HLSL is Shader Model 5.1, one source per stage beside the
GLSL, compiled to DXBC by fxc in the same step and committed. WGSL is
one source per stage beside them too, a variant's defines given as
`bool` constants, and embedded as text, since WebGPU compiles it. MSL is
one source per stage beside them as well, a variant's defines given as
`#define`s, and embedded as text, since Metal compiles it.

**Waits for** `18-gpu:01-contract`, `17-draw:03-cpu-reference`.

**Spec.** the shader set, to be written by
`17-draw:01-primitives-in-spec` and `18-gpu:01-contract`.

**Status.** Done but for its first run on GitHub. Slice 1 is done: the
drawing stage's primitive pipeline,
`zui_gpu.pipelines.primitives(.{ .colors, .target_format, .blend })`, in
GLSL 3.30 core, GLSL ES 3.00 and SPIR-V, ported from the sokol and WebGL
renderers' coverage and checked against SPEC.md §13.6: every kind,
corner shape, clip and transform, an HDR target blending in the sRGB
encoding as an SDR one does, glyph and image texels mixed as 8-bit
levels as the reference mixes them, and a `replace` variant whose
fragments write their coverage, for a content stream's hole. Its binding
layout is written down once in `zui_gpu.pipelines`: the clip and
transform tables in texture slots 0 and 1, a batch's 8 scene textures in
slots 2 to 9, `DrawUniforms` in uniform range 0, and the instance
attributes at the primitive record's offsets, 64 or 72 bytes.
`zig build shaders-check` in `gpu/` validates each of the 10 GLSL and
GLSL ES stages with `glslangValidator` and the 5 SPIR-V files with
`spirv-val` for Vulkan 1.0; `zig build shaders` regenerates the SPIR-V
byte for byte; `gpu`'s tests check every description's languages, the
SPIR-V's magic number and alignment, the instance layout and that the
recording backend makes them all. Slice 2 is done: a backdrop blur's two
passes, `blurHorizontally` into an intermediate texture and
`blurredBackdrop` along columns inside the blur's shape, with
`zui_draw.BlurTaps`' taps packed into `BlurUniforms` and each sample
clamped to the region and interpolated by texel; the material hook,
`pipelines.material`, which wraps an application's GLSL
`zuiMaterialColor` in a rectangle's coverage, clip and blending, with
`sheenMaterial` as zui's own; and `present`, a copy for `sdr` and
SPEC.md §13.6.5's decode into linear scRGB for `scrgb_fp16`. Each pass
reads texture slot 10 and uniform range 1 besides the shared layout,
which SPEC.md §16.8 now states. `shaders-check` validates 22 GLSL and
GLSL ES stages and 11 SPIR-V files; `zig build shaders` from an empty
cache writes the same bytes twice; `gpu`'s tests go from 22 to 27. No
pixel has been drawn by these shaders yet: `18-gpu:04-opengl` and
`18-gpu:06-vulkan` check them against the CPU reference, which has no
blur, material or present of its own yet. Slice 3 is done: every stage
of the set in HLSL, Shader Model 5.1 for Direct3D 12, written by hand
beside the GLSL, line for line, in the same shared parts, assembled per
variant at comptime with the same defines; the GLSL's assembled text is
unchanged, byte for byte. fxc in `zig build shaders-dxbc` compiles the
11 stages into DXBC, committed in `gpu/src/shaders/dxbc/` and embedded
as each description's `hlsl`, its debug and private data stripped and
its reflection kept; two runs from empty caches write the same bytes.
`shaders-check-hlsl` compiles all 11 with `/WX`. Where SM 5.1's fxc
warns of what the GLSL does, the HLSL is restructured without changing a
result: early returns as `if`/`else`, table indices as `uint`, an `abs`
on a base that is never negative, and an `edgeCoverage` branch that
tests `b == 0` before dividing by it. `shaders` and `shaders-check` now
run both halves, each also a step of its own (`shaders-spirv`,
`shaders-check-glsl`), since CI's runner has no fxc. The register
mapping (`t<n>`, `b<n>`, `s0`, space 0) and the instance attributes'
semantic, `ZUI_ATTRIBUTE` at index `location`, are written down once in
`pipelines.direct3d_registers`; an application's material compiles
`materialHlslSource` offline and passes the DXBC as
`MaterialOptions.hlsl_fragment`, as with SPIR-V. `gpu`'s tests go from
27 to 30, reading each DXBC container's header and the vertex stage's
input signature against `instanceAttributes`. No pixel has been drawn by
the HLSL yet: `18-gpu:03-direct3d` checks it against the CPU reference.
Slice 4 is done: every stage of the set in WGSL for WebGPU, written by
hand beside the GLSL and HLSL, line for line, in the same shared parts.
WGSL has no preprocessor, so a variant's defines are now a struct of
flags, `shader_sources.Defines`, which the GLSL and HLSL still receive
as `#define`s and the WGSL as a `bool` constant each, branched on with
`if`; the assembled GLSL, GLSL ES, Vulkan GLSL and HLSL of all 11
variants hash the same as at `021fa51`, and `zig build shaders-spirv`
leaves the committed SPIR-V unchanged. Each description's `wgsl` is the
assembled text, entry point `main` in each stage; nothing is compiled or
committed from it. `shaders-check-wgsl` validates all 11 stages with
naga 30.0.2 and is part of `shaders-check`. Where WGSL's rules differ
from the GLSL's, the WGSL is restructured without changing a result:
`#ifdef` alternatives become one function branching on its constant
(`workingColor`, `gradientColorAt`, the present, and the `replace`
fragment as `coverageAlone`); `touched.zw = …` builds `touched` from its
two halves, since WGSL assigns no multi-component swizzle; a ternary is
`select` only where both sides are pure, and an `if` where a side may
discard or is costly (the rectangle's choice of gradient or solid fill,
and its border's coverage); uniform members are read through their
block's variable (`draw_uniforms.target_size`); `from` and `unorm`,
which WGSL reserves, are renamed; and, as in HLSL, the vertex stage
flips y for WebGPU's clip space. Every texture is read by `textureLoad`
and no derivative is taken, so WGSL's uniformity analysis has nothing to
reject. The binding layout is written down once in
`pipelines.webgpu_bindings`: texture slot `n` at
`@group(0) @binding(n)`, the sampler at `@group(0) @binding(16)`,
uniform range `n` at `@group(1) @binding(n)`, and instance attribute `n`
at `@location(n)`. An application's material gives
`MaterialOptions.wgsl_color_function`, and `materialWgslSource` is its
stage to validate; `sheenMaterial` ships `sheen.material.wgsl`. `gpu`'s
tests go from 30 to 35: every description's entry points, every
`@group`/`@binding` against `webgpu_bindings`, the vertex stage's
`@location`s against `instanceAttributes`, each uniform block's WGSL
layout member by member against its Zig struct, and the WGSL material.
No pixel has been drawn by the WGSL yet: `18-gpu:07-webgpu` checks it
against the CPU reference. Slice 5 is written: every stage of the set in
MSL, Metal Shading Language 3.0, by hand beside the HLSL and WGSL, line
for line, in the same shared parts (`gpu/src/shaders/*.metal`),
assembled per variant at comptime with the defines as `#define`s; the
assembled GLSL, GLSL ES, Vulkan GLSL, HLSL and WGSL of all 11 variants
hash the same as at `a482dea`, and `zig build shaders-spirv` leaves the
committed SPIR-V unchanged. Each description's `msl` is the assembled
text, entry point `main0` in each stage, since MSL reserves `main`;
nothing is compiled or committed from it. Where MSL's rules differ from
the HLSL's, the MSL is restructured without changing a result: MSL has
no mutable variable at program scope, so the HLSL's `static` copies of
the varyings, `varyingsAt` and `readVaryings` go, and the vertex stage
fills a `Varyings` struct, which is the fragment stage's `[[stage_in]]`
and is passed as `thread const Varyings&` to each function that read a
copy; textures, uniform buffers and the sampler are the entry point's
parameters, so each function that read one takes it (`pixelCentre` and
`slotOfSceneTexture` the `DrawUniforms`, `blurAlong` the `BlurUniforms`
and its source, and a material's `zuiMaterialColor` its
`MaterialUniforms` as a fourth parameter); the two table reads are one
`tableTexel(table, texel)`; the scene texture is picked by its slot
once, in the fragment entry point's `switch`, and passed through
`textured` to `glyph` or `image`, where the HLSL picks it at each texel
read, the same texture either way; `device` and `fragment`, which MSL
reserves, are renamed; the instance attributes are an `Instance`
struct's members; vector choices are `select`; and, as in HLSL, the
vertex stage flips y for Metal's clip space. No uniform block holds a
3-vector, so MSL's 16-byte `float3` changes no layout. The binding
layout is written down once in `pipelines.metal_bindings`: texture slot
`n` at `[[texture(n)]]`, uniform range `n` at `[[buffer(n)]]`, the
sampler at `[[sampler(0)]]`, instance attribute `n` at
`[[attribute(n)]]` with the instances' vertex buffer at buffer index 30,
clear of every uniform range. An application's material gives
`MaterialOptions.msl_color_function`, and `materialMslSource` is its
stage to compile; `sheenMaterial` ships `sheen.material.metal`.
`shaders-check-msl` compiles all 11 stages with
`xcrun -sdk macosx metal -std=metal3.0 -Werror`; on macOS it is part of
`shaders-check`, and elsewhere it fails saying xcrun is not on the path.
CI's `gpu-shaders-msl` runs it on `macos-latest`, downloading Xcode's
Metal toolchain where the runner lacks it. No Metal compiler runs on
Linux: here the MSL was compiled only as C++ against a stand-in for
`metal_stdlib`, which checks names, arity and types but not Metal's own
rules. `gpu`'s tests go from 35 to 40: the MSL material, every stage's
entry points and qualifiers, every `[[texture]]`, `[[buffer]]` and
`[[sampler]]` against `metal_bindings`, the vertex stage's
`[[attribute]]`s against `instanceAttributes`, and each uniform block's
MSL layout member by member against its Zig struct. No pixel has been
drawn by the MSL yet: `14-macos:05-metal` checks it against the CPU
reference, compiling it with fast math off, which Metal's compiler turns
on by default. CI's `gpu-shaders-msl` compiles every stage (run
47958531169). sokol-shdc and its generated files left with
`18-gpu:08-retire-sokol`. `gpu-shaders` also runs `shaders-check-wgsl`
with naga 30.0.2, installed by `cargo install naga-cli --locked` and
cached by version, the whole job taking 40 s in local CI with nothing
cached. Its first run on GitHub is awaited.
