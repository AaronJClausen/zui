# 18-gpu: The GPU

Stage 18 of SPEC.md §21, in waves 2 and 3 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.6): `zui_gpu`: the contract,
one set of shaders in every language a backend needs, and zui's own
backends for Direct3D, OpenGL and OpenGL ES, WebGL 2, Vulkan and WebGPU;
sokol retired. The contract is only as wide as the drawing stage needs.
Each backend is small because the stage has already done the work.

**Done when:** each backend passes the suite against the reference; a
renderer built with two backends starts the second when the first fails;
no sokol anywhere in the repository.

**Status.** In progress: `18-gpu:01-contract` is done; the shaders are
in GLSL, GLSL ES, SPIR-V, HLSL (DXBC), WGSL and MSL, and OpenGL 3.3
draws them offscreen (`18-gpu:04-opengl`, slice 1); the other backends
are next.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `18-gpu:01-contract` The GPU contract | done |
| `18-gpu:02-shaders` The shaders | in progress, waiting on CI |
| `18-gpu:03-direct3d` Direct3D | not started |
| `18-gpu:04-opengl` OpenGL and OpenGL ES | in progress |
| `18-gpu:05-webgl2` WebGL 2 | not started |
| `18-gpu:06-vulkan` Vulkan | not started |
| `18-gpu:07-webgpu` WebGPU | not started |
| `18-gpu:08-retire-sokol` sokol, retired | not started |

---

## 18-gpu:01-contract — The GPU contract

`zui_gpu`: what a backend provides, checked at comptime, with nothing a
general-purpose graphics library would add.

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
  now reserved with `try` (`:135`), since `16-defects:05-glyph-atlas`,
  where at `dbdf313` it was `create(...) catch null`. Present and resize
  results are discarded (`renderers/sokol/src/composition.zig:75`,
  `:105`). There is no path for a lost device.
- **F-28: `zui_app` fixes the renderer in ways a choice at run time
  cannot use.** `contextConfig` copies one renderer type's declarations
  into the context (`core/zui_app/zui_app.zig:32`). A renderer's `init`
  takes a surface and optionally the text, with no allocator, `Io` or
  preference (`:647`, `:1232`). `zui_render_thread` is a comptime
  constant (`:750`). Lowering is decided at comptime alone (SPEC.md
  §13.3). A host holds four windows in fixed slots, the owner's choice
  over a comptime parameter (`roadmap/decisions.md`).
- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`roadmap/14-macos.md`), and Metal with it. None of this was audited,
  since there is no code.

It carries D-03 (*One drawing stage*), D-04 (*Lowering at run time too*)
and D-17 (*macOS and Metal*), under *Made* in `roadmap/decisions.md`.

**Plan.** A device; a swapchain for each surface; buffers; textures that
update in part and can be drawn into; a fixed list of pipelines made at
`init`; passes; scissor; read-back, which conformance needs; a report of
what this device can do; a signal that the device was lost. A renderer
names a set of backends at comptime, only those compile, and the first
that starts at run time is used. Images and materials become zui's
handles. The contract is written with Metal's and WebGPU's models beside
Direct3D's and Vulkan's, so none has to be bent to fit later. It leaves
room for the content streams of `28-embed:01-embedding-in-spec`: a ring
of textures another thread draws into, fences that say when each is
finished, and textures and fences exported to and imported from another
process by handle.

**Done when.**

- [ ] the contract is in SPEC.md §16, with `zui.checkGpu`, exact
  messages and a compile-error case for each
- [ ] a recording backend passes a conformance suite for the contract,
  with no GPU
- [ ] a renderer built with two backends starts the second when the
  first fails, shown by a test
- [ ] an application makes an image and a material without naming any
  backend's types
- [ ] the contract can express a texture drawn on another thread or in
  another process and a fence for it, as `28-embed:01-embedding-in-spec`
  needs, though no backend implements them yet

**To settle.** Direct3D 11 or 12 as the Windows backend; default: 12,
with today's Direct3D 11 code as the bridge until it passes.

**Waits for** `17-draw:02-scene-builder`.

**Spec.** §3.1, §13.6.2, §16.8.

**Status.** Done. SPEC.md §16.8 states the contract;
`zui.checkGpu(Backend, zui_gpu)` checks it, the vocabulary passed in
since the core cannot import `gpu/`, with twelve compile-error cases in
core pinning its messages. The package `gpu/` holds `zui_gpu`: the
vocabulary, `Gpu(backends)`, which keeps the first backend that starts
and reports each attempt's API and outcome, hands out handles from
tables reserved at start, refuses and counts what is past a capacity and
remembers a lost device; `Image` and `Material` as zui's handles;
`TextureRing`, `Shareable` and `SharedHandle` for content drawn
elsewhere; the conformance suite `expectGpuConforms`; and `Recording`, a
backend with no GPU that passes it. 16 tests pass in Debug, ReleaseSafe,
ReleaseFast and on x86-linux, and `check` compiles them for
`wasm32-freestanding` and `x86_64-windows`. *To settle* is settled on
its default: Direct3D 12 is the Windows backend, the sokol renderer's
Direct3D 11 its bridge. The scene builder now makes a material a batch
of its own on a device with `zui_draw.Device.materials`, as §13.6.2
says, naming its command in `Batch.material_command`, and lowers it on
the CPU reference, whose hashes and approved images are unchanged. What
remains for others: for F-28, `19-present:01-contract` and
`19-present:02-the-app-loop` give `zui_app` a renderer whose `init`
takes an allocator and its backends' options, whose render thread is
known only once a backend starts (each backend's `zui_render_thread`),
and whose `zui_draw.Device` comes from `Capabilities`, in place of
`contextConfig` copying one renderer type's declarations and
`zui_render_thread` being a comptime constant.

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

- [ ] every shader exists for HLSL, GLSL and GLSL ES, SPIR-V, WGSL and
  Metal's language
- [ ] each is checked against the reference by the backend that uses it,
  and the ones with no backend yet are at least compiled in CI
- [ ] sokol-shdc and its generated files are gone

**Settled.** Each language is written by hand from the spec's
mathematics, the default (`roadmap/decisions.md`). GLSL 3.30 core, GLSL
ES 3.00 and Vulkan's GLSL share one source per stage, each given its
dialect's preamble at comptime; the Vulkan GLSL is compiled to SPIR-V
offline by `zig build shaders` in `gpu/`, and the SPIR-V committed. HLSL
is Shader Model 5.1, one source per stage beside the GLSL, compiled to
DXBC by fxc in the same step and committed. WGSL is one source per stage
beside them too, a variant's defines given as `bool` constants, and
embedded as text, since WebGPU compiles it. MSL is one source per stage
beside them as well, a variant's defines given as `#define`s, and
embedded as text, since Metal compiles it.

**Waits for** `18-gpu:01-contract`, `17-draw:03-cpu-reference`.

**Spec.** the shader set, to be written by
`17-draw:01-primitives-in-spec` and `18-gpu:01-contract`.

**Status.** In progress. Slice 1 is done: the drawing stage's primitive
pipeline,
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
naga 30.0.2 and is part of `shaders-check`; CI calls the per-language
steps and has no naga, so it runs no WGSL job yet. Where WGSL's rules
differ from the GLSL's, the WGSL is restructured without changing a
result: `#ifdef` alternatives become one function branching on its
constant (`workingColor`, `gradientColorAt`, the present, and the
`replace` fragment as `coverageAlone`); `touched.zw = …` builds
`touched` from its two halves, since WGSL assigns no multi-component
swizzle; a ternary is `select` only where both sides are pure, and an
`if` where a side may discard or is costly (the rectangle's choice of
gradient or solid fill, and its border's coverage); uniform members are
read through their block's variable (`draw_uniforms.target_size`);
`from` and `unorm`, which WGSL reserves, are renamed; and, as in HLSL,
the vertex stage flips y for WebGPU's clip space. Every texture is read
by `textureLoad` and no derivative is taken, so WGSL's uniformity
analysis has nothing to reject. The binding layout is written down once
in `pipelines.webgpu_bindings`: texture slot `n` at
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
on by default. Waiting on CI: the first run of `gpu-shaders-msl`
compiling all 11 stages. Next: sokol-shdc removed with
`18-gpu:08-retire-sokol`.

## 18-gpu:03-direct3d — Direct3D

Windows draws through zui's own backend.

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

**Plan.** Port `renderers/sokol/src/composition.c` into Zig as the
backend's swapchain: composition with alpha for system materials, and
scRGB for HDR. Handle a failed resize and a removed device as the
contract says. For content streams (SPEC.md §16.8, §16.9.7), declare
`.within_device` and `.across_processes`: fences as `ID3D12Fence` shared
by handle, textures by `CreateSharedHandle`, a direct queue of the
producer's own from `zuiNativeDevice`, the adapter's LUID in
`Capabilities.adapter`, and a swapchain for composition on a child
surface's visual. For sharing the GPU (SPEC.md §16.10), build it from
the start to make its device or take the program's through
`StartOptions.adopt`, keeping every object it makes in tables it can
free without touching the device, and to wait only on its own fences: no
wait for the queue to empty outside `zuiStop`, and a swapchain resized
after its own frames' fences alone. Its queue's priority and the memory
it reserves are `StartOptions`' (§16.10.3). Declaring `zui_tenancy` and
its calls is `31-compute:02-adopt-a-device`'s, and later items'.

**Done when.**

- [ ] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite, in SDR and in scRGB
- [ ] the tour and the test card run on the Windows host with no sokol
  in the build
- [ ] `composition.c` is gone, and the repository's only C is what
  `12-font-system:02-own-face` removes

**Waits for** `18-gpu:02-shaders`,
`17-draw:04-conformance-on-the-reference`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.

## 18-gpu:04-opengl — OpenGL and OpenGL ES

The floor: a backend that runs wherever a GPU does.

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
- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:24` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:117`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

**Plan.** OpenGL 3.3 and OpenGL ES 3, through EGL loaded at run time. It
is what Linux uses until Vulkan passes, and what a machine falls back to
when Vulkan does not start. For content streams (SPEC.md §16.8,
§16.9.7), `.within_device` through an EGL context in the backend's share
group for the producer's thread and sync objects for its fences, and
`.across_processes` where `EXT_memory_object_fd` and `EXT_semaphore_fd`
are offered, with `GL_DEVICE_UUID_EXT` as `Capabilities.adapter`; an EGL
window surface on a subsurface's `wl_surface` for a layer.

**Done when.**

- [x] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite on Wayland and X11
- [x] it starts on OpenGL 3.3 and on OpenGL ES 3, each checked
- [ ] a machine without EGL starts the CPU renderer and says so

**Waits for** `18-gpu:02-shaders`,
`17-draw:04-conformance-on-the-reference`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** In progress: slices 1 to 3 are done. The Grounding holds at
`ccdb9be`, and again at `021fa51`, its lines moved: OpenGL 4.3 is asked
for at `renderers/sokol/src/egl.zig:158`, the host's Linux libraries are
linked at `hosts/native/build.zig:26` and the renderer's EGL,
wayland-egl and X11 at `renderers/sokol/build.zig:142`.

`gpu/gl/` is a package of its own, the module `zui_gpu_gl`, whose
`OpenGl` keeps the GPU contract on OpenGL 3.3 core and links libc alone:
`zuiStart` opens `libEGL.so.1`, finds every OpenGL entry point through
`eglGetProcAddress` and makes a context with no window, on each EGL
device in turn (`EGL_EXT_platform_device`), else Mesa's surfaceless
platform, else the default display, with no surface where
`EGL_KHR_surfaceless_context` allows it and a 1 × 1 pbuffer where not. A
missing library, entry point, display or 3.3 core context is an error
from `zuiStart` with EGL's reason in `failureMessage()`; where there is
no EGL to open, as on Windows and macOS, it is `error.DriverMissing`.
Textures are texture objects with a framebuffer when drawn into or read
back, uniforms are uniform blocks bound by range, instances one vertex
array, each pipeline compiled from its `glsl` code when it is made and
bound by `pipelines.opengl_names`, a compile or link log in
`failureMessage()`; an execute ends with a fence, the next past
`frames_in_flight` waits for the oldest. An `offscreen` surface's
swapchain is a texture; it declares no `zui_sharing`. The test binaries
need only `libc.so.6` and the loader, and link through LLVM and LLD on
Linux, as `renderers/sokol/` does, since Zig's linker rejects GCC 16's
`crt1.o`.

Its `test` runs 13 tests, in Debug and ReleaseSafe, on the RTX 2060
SUPER's driver and on Mesa's llvmpipe (`__EGL_VENDOR_LIBRARY_FILENAMES`
naming Mesa's vendor file and `LIBGL_ALWAYS_SOFTWARE=1`), both on the
EGL device platform: `expectGpuConforms` with the primitive pipeline of
either color and an `offscreen` swapchain; `zui_gpu.Gpu` starting it
before the recording backend with a material; a debug context; every
pipeline of `zui_gpu.pipelines` made, and a broken stage refused with
its log; the present pass copying an SDR scene exactly and decoding
white into scRGB at the SDR white given; a backdrop blur of one color
leaving it within a level inside its rectangle and nothing outside; the
sheen material drawing; and every scene of the test card, built by
`zui_draw` as the CPU reference builds it, drawn, read back and compared
with its approved image within `zui_testing.reference_tolerances` for
the kinds the reference marks at each pixel, each pixel it marks none at
the background exactly. On both drivers every scene's largest difference
is 2 levels and no pixel is beyond its tolerance or off the background:
at a glyph, (53, 6), in `rest`, `hovered`, `pressed`, `focused` and
`scrolled`, and at (80, 7) in `dialog`, where the reference marks a
rectangle's interior beneath a kind of larger tolerance. llvmpipe's
rounding of each blend's products separately costs no scene a level more
than NVIDIA's. Without the glyph atlas uploaded the comparison fails,
13,764 pixels beyond in `rest`. The tests take about a second on each
driver once compiled; where EGL has no device they are skipped, saying
why. CI runs the package in a job of its own with Mesa's EGL installed,
so its tests draw on llvmpipe there.

Slice 2 adds window swapchains. `OpenGl.zui_surfaces` is `offscreen`,
`wayland` and `x11`. When `StartOptions.surface` names a Wayland or X11
window, `zuiStart` makes the context on that window's own display
(`eglGetPlatformDisplayEXT` with `EGL_PLATFORM_WAYLAND_KHR` or
`EGL_PLATFORM_X11_KHR`), without a configuration where
`EGL_KHR_no_config_context` allows, and does not fall back to another
display; with no window named it starts as slice 1 did. A window's
swapchain is its EGL surface, made with
`eglCreatePlatformWindowSurfaceEXT` in the first 8-bit RGB configuration
without multisampling that the window takes, those with alpha first for
a transparent window and last otherwise; on Wayland through
`libwayland-egl.so.1`, opened with `dlopen` when the first Wayland
swapchain is made. A pass targeting it makes the surface current and
draws into its default framebuffer, `glDrawBuffer(GL_BACK)` set each
time since a context first made current with no surface draws into no
buffer; the scissor is flipped for its rows counting up, as
`DrawUniforms.rows_count_up` does in the shaders. `readSwapchain` reads
its back buffer rows from the top; `zuiPresent` swaps, a Wayland
surface's at interval 0, paced by its host, an X11 window's at 1;
resizing calls `wl_egl_window_resize` on Wayland. A window on a display
other than the one started on, or a format other than `sdr`, is
`error.SurfaceUnsupported` with the reason in `failureMessage()`; a
failed swap is `SurfaceLost` or `DeviceLost`. `expectGpuConforms` now
starts the backend for the surface it is given, as
`StartOptions.surface` (`gpu/src/conformance.zig`), since a backend
whose device must be made on the window's display could not otherwise
present to it; the recording backend's 30 tests in `gpu/` still pass.

`test` runs 14 tests, in Debug and ReleaseSafe, with no display: the new
one refuses a Wayland and an X11 window on a backend started for none,
saying to name the window as `StartOptions.surface`, and a `web`
surface. The new `conformance` step (`gpu/gl/src/conformance.zig`) opens
a Wayland surface with no role, or with `ZUI_HOST_BACKEND=x11` an
unmapped X11 window, through `libwayland-client.so.0` or `libX11.so.6`
opened at run time, every wait for the compositor bounded at 5 s, so its
binary still needs only `libc.so.6` and the loader. It runs
`expectGpuConforms` on the window's swapchain, draws every scene of the
test card into the window with the same drawing code as `test`'s
(`gpu/gl/src/card_drawing.zig`), reads each back before presenting it
and compares it with its approved image, and checks a transparent window
drawing and presenting and an scRGB one refused. On Wayland (Hyprland)
and on X11 (Xwayland), on the RTX 2060 SUPER's driver and on Mesa's
llvmpipe, all four runs measure the same as offscreen: every scene's
largest difference is 2 levels, at a glyph, (53, 6), in `rest`,
`hovered`, `pressed`, `focused` and `scrolled`, and at a rectangle's
interior, (80, 7), in `dialog`, with no pixel beyond its tolerance and
none off the background. Without the display server its tests are
skipped, saying so. CI compiles the harness through `check` but has no
display to run it on.

Slice 3 adds OpenGL ES 3.0. One implementation, generic over the API at
comptime, is two backends: `OpenGl` (`zui_api = .opengl`) and `OpenGlEs`
(`.opengl_es`), so a build names either or both, and `zui_gpu.Gpu`
starts the first that starts. `OpenGlEs` binds `EGL_OPENGL_ES_API`,
chooses a configuration of `EGL_OPENGL_ES3_BIT` and asks for a 3.0
context, on the same displays in the same order as `OpenGl`; a display
that makes none is `error.FeatureMissing` from `zuiStart`, its message
naming OpenGL ES 3.0 with EGL's error. Its pipelines are compiled from
their `glsl_es` code, every one of `zui_gpu.pipelines` unchanged. The
entry points loaded are those both APIs have: `glDrawBuffer`, which ES
lacks, gave way to `glDrawBuffers`, naming `GL_BACK_LEFT` on desktop
OpenGL, which refuses `GL_BACK` there, and `GL_BACK` on ES; and
`glGetStringi` was added to read ES's extensions. ES 3.0 draws into
`rgba8_unorm` and `rg8_unorm` alone, so `Capabilities` adds
`rgba16_float` where the driver offers `GL_EXT_color_buffer_float` or
`GL_EXT_color_buffer_half_float`, `rgba32_float` with
`GL_EXT_color_buffer_float` and `GL_EXT_float_blend`, and `scrgb_fp16`
output only with a half-float target; a 32-bit float texture is sampled
from the nearest texel without `GL_OES_texture_float_linear`, which the
shaders' texel fetches read alike. ES reads a framebuffer as RGBA in
unsigned bytes, or in floats where it holds floats, and in one pair its
driver chooses; `rg8_unorm` and `rgba16_float` are read in that pair
where it is theirs, else as RGBA a piece of a row at a time through 4
KiB on the stack, narrowed into their bytes. Both drivers here choose
their pair, so the narrowing path is not taken; forced on, all 25 tests
pass with it on both.

`test` runs 25 tests where it ran 14, in Debug and ReleaseSafe, on the
RTX 2060 SUPER's driver and on Mesa's llvmpipe, none skipped: each of
the 9 tests of `gpu/gl/src/tests.zig` that start a backend runs on each
API (`Suite(OpenGl)` and `Suite(OpenGlEs)`), as does the test card's
(`CardOn(Backend)`); and a new one starts a `zui_gpu.Gpu` naming
`OpenGlEs` alone, which reports `.opengl_es`, and one naming
`OpenGl, OpenGlEs`, which starts `.opengl`. A test of ES is skipped,
saying why, where the display makes no ES context, and one drawing into
a half-float texture where ES cannot. `conformance` runs its 3 tests on
each API, 6 where it ran 3. On both drivers, offscreen and in a window
on Wayland (Hyprland) and on X11 (Xwayland), OpenGL ES measures as
OpenGL 3.3 does: every scene's largest difference is 2 levels, at a
glyph, (53, 6), in `rest`, `hovered`, `pressed`, `focused` and
`scrolled`, and at a rectangle's interior, (80, 7), in `dialog`, with no
pixel beyond its tolerance and none off the background. `check` passes
for Linux, x86-64 Windows and aarch64 macOS.

Next: a machine without EGL starting the CPU renderer and saying so;
and, with stage 28, content streams.

## 18-gpu:05-webgl2 — WebGL 2

The page executes the same primitives with the same shaders as OpenGL
ES.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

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
- **F-26: The web path.** The host needs cross-origin isolation and
  throws without it (`hosts/web/web/host_page.mjs:30`), though its
  workers take turns one at a time (`hosts/web/src/stepped_io.zig:128`);
  there is no single-threaded build. Every `keydown` on the canvas is
  cancelled (`hosts/web/web/input_recorder.mjs:136`), which traps Tab
  and the browser's shortcuts. Two ways of running exist, a thin client
  over `zui_wire` and the host in a worker, and only the second is
  published (`hosts/web/build.zig:259`). The client is fixed to one
  context's shape (`hosts/web/src/browser.zig:9`), the package exports
  no module (`hosts/web/build.zig:160`), and the drawer's constants are
  copied by hand between Zig and JavaScript
  (`renderers/webgl/web/frame_drawer.mjs:1`). There is no URL, history,
  file dialog or fullscreen, and text entry on a phone is unproven.

**Plan.** The page's JavaScript becomes a thin executor of batches. The
layout of every record it reads is generated from Zig, not copied by
hand. It draws images. It takes in `11-polish:44-test-card-on-the-web`,
retired into it: the test card's scenes are among what the page draws
and is compared on. WebGL 2 shares nothing between contexts, so a
content stream on the page takes `pixels_copied` from a worker's
`ArrayBuffer`, `SharedArrayBuffer` or `ImageBitmap`, or a layer the host
places over the canvas (SPEC.md §16.9.6), and declares no `zui_sharing`.

**Done when.**

- [ ] the page's drawer passes
  `17-draw:04-conformance-on-the-reference`'s suite in a browser
- [ ] no constant is written twice, in Zig and in JavaScript
- [ ] an image declared in a frame is drawn on the page
- [ ] the test card's scenes are drawn on the page and compared with the
  reference's, a failing pixel named by the card's region that holds it,
  as `11-polish:44-test-card-on-the-web` planned
- [ ] `test-demo` declares the test card's scenes in the worker and
  checks each against the scene the native build lays out, frame for
  frame

**Waits for** `18-gpu:04-opengl`.

**Spec.** §16.4, §20.1; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.

## 18-gpu:06-vulkan — Vulkan

The first choice on Linux and Android, and a choice on Windows.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:24` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:117`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

**Plan.** Loaded at run time. Its swapchain is the window system's where
zui still uses one, and images zui allocates and hands to the host once
`21-windowing:04-wayland-on-its-own-wire` lands. For content streams
(SPEC.md §16.8, §16.9.7), timeline semaphores as fences, a queue
reserved at start for producers where the family has a second, external
memory and semaphores (dma-bufs and sync files on Linux, handles on
Windows) for `.across_processes`, and `deviceUUID` as
`Capabilities.adapter`. For sharing the GPU (SPEC.md §16.10), every
Vulkan call goes through the `vkGetInstanceProcAddr` it was started
with, its own loader's or the program's, so an adopted device needs no
second loader; its device's features and extensions are checked rather
than assumed; it submits to one queue, under the program's lock when it
is given one; and it waits only on its own fences, as
`18-gpu:03-direct3d` does. Declaring `zui_tenancy` and its calls is
`31-compute:02-adopt-a-device`'s, and later items'.

**Done when.**

- [ ] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite on Linux and Windows
- [ ] with Vulkan made to fail, the same binary starts OpenGL, and with
  both, the CPU renderer
- [ ] a lost device is recovered through `19-present:04-loss-and-resize`

**Waits for** `18-gpu:03-direct3d`, `19-present:02-the-app-loop`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.

## 18-gpu:07-webgpu — WebGPU

The page uses WebGPU where the browser has it.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-26: The web path.** The host needs cross-origin isolation and
  throws without it (`hosts/web/web/host_page.mjs:30`), though its
  workers take turns one at a time (`hosts/web/src/stepped_io.zig:128`);
  there is no single-threaded build. Every `keydown` on the canvas is
  cancelled (`hosts/web/web/input_recorder.mjs:136`), which traps Tab
  and the browser's shortcuts. Two ways of running exist, a thin client
  over `zui_wire` and the host in a worker, and only the second is
  published (`hosts/web/build.zig:259`). The client is fixed to one
  context's shape (`hosts/web/src/browser.zig:9`), the package exports
  no module (`hosts/web/build.zig:160`), and the drawer's constants are
  copied by hand between Zig and JavaScript
  (`renderers/webgl/web/frame_drawer.mjs:1`). There is no URL, history,
  file dialog or fullscreen, and text entry on a phone is unproven.

**Plan.** A second executor on the page, chosen at run time, with WebGL
2 as its fallback. Like WebGL 2 it shares nothing: a content stream
takes `pixels_copied`, by `writeTexture` or
`copyExternalImageToTexture`, or a layer over the canvas (SPEC.md
§16.9.6).

**Done when.**

- [ ] the page passes `17-draw:04-conformance-on-the-reference`'s suite
  through WebGPU
- [ ] a browser without WebGPU draws through WebGL 2 with no change to
  the application

**Waits for** `18-gpu:05-webgl2`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.

## 18-gpu:08-retire-sokol — sokol, retired

No sokol anywhere in the repository.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-01: One call owns the device, the swapchain, presentation and the
  drawing.** The renderer contract is `zuiSubmit(surface, frame)` and
  `zui_surfaces` (SPEC.md §16.2). `renderers/sokol/src/renderer.zig` is
  one struct that makes the device, keeps a swapchain per window,
  tessellates, draws text and presents. An image handle is a sokol id,
  so an application calls sokol_gfx to make one
  (`renderers/sokol/src/root.zig:21`).
- **F-09: `Surface` is a union of native handles.** `zui.Surface` is a
  closed union in the core: `win32`, `cocoa`, `wayland` (libwayland's
  display and surface), `x11` (an Xlib display), `web`, `offscreen`,
  `terminal`, `wire`, and `library` for a window raylib or sokol_app
  owns (`core/src/surface.zig:45`). The renderer is given no pixel size,
  which it derives as `round(viewport × scale × zoom)`
  (`renderers/sokol/src/renderer.zig:669`), and no window id, so it
  matches windows by raw handle.

It carries D-05 (*What a surface is*), under *Made* in
`roadmap/decisions.md`.

**Plan.** Remove `renderers/sokol/`, its dependency, its CI legs and its
documents, and the `library` surface with the last harness that used it.
Look again at the Linux link workaround, LLVM and LLD for the system's
`crt1.o`, in each package that carried it for sokol.

**Done when.**

- [ ] `renderers/sokol/` and every mention of sokol in a `build.zig.zon`
  are gone
- [ ] `zui.Surface` has no `library`
- [ ] an empty-cache build of every package fetches nothing of sokol's
- [ ] README.md, ARCHITECTURE.md §8 and `docs/development.md` describe
  the renderers that exist

**Waits for** `18-gpu:03-direct3d`, `18-gpu:04-opengl`,
`18-gpu:05-webgl2`, `19-present:01-contract`.

**Spec.** §3.2, §16.4.

**Status.** Not started.
