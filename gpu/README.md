# zui_gpu

The GPU contract (SPEC.md §16.8): what a GPU backend provides, checked
at comptime by `zui.checkGpu`, and nothing a general-purpose graphics
library would add. A backend starts a device, keeps the textures,
buffers, swapchains and fixed list of pipelines it is told to make, runs
passes of draws and reads a texture back; the scene builder (`zui_draw`)
has already made the primitives it draws. Pure Zig, importing only
`zui`, for every target the core builds for, `wasm32-freestanding` among
them.

`Recording` passes the contract's conformance suite with no GPU;
`gpu/gl/` (`zui_gpu_gl`) draws through OpenGL 3.3 and OpenGL ES 3.0 into
textures of its own and into Wayland and X11 windows, and
`gpu/direct3d/` (`zui_gpu_direct3d`) through Direct3D 12 into textures
of its own and Win32 windows; `gpu/webgl/` (`zui_gpu_webgl`) through
WebGL 2 into textures of its own and the page's canvas; `gpu/vulkan/`
(`zui_gpu_vulkan`) through Vulkan 1.3 into textures of its own and
Win32, Wayland and X11 windows. zui's own backends for WebGPU and Metal
come with `18-gpu:07-webgpu` and `14-macos:05-metal`, each in a
directory of its own here. The GPU renderer,
[`renderers/gpu/`](../renderers/gpu/README.md), drives them.

```zig
const zui_gpu = @import("zui_gpu");

var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{ .api = .vulkan, .fail_at_start = error.DriverMissing }), zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
defer gpu.stop();
const report = gpu.report(); // the second started; the first failed with error.DriverMissing

const Ui = zui.Context(.{ .ImageHandle = zui_gpu.Image, .MaterialHandle = zui_gpu.Material, .commands = .initOne(.material) });
const portrait = try gpu.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels });
const glow: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
const sea: zui_gpu.Material.PatternMaterial = .{ .pattern = .aurora, .first = .rgb(0x10304a), .second = .rgb(0x40e0a0), .phase = phase };
ui.open(.{ .decoration = .{ .background = .rgb(0x1a3050), .material = sea.material() } }); // pipelines.patternMaterial, the renderer's first material
```

## The contract

A backend is a struct with `zui_api`, `zui_surfaces` and every call from
`zuiStart` to `zuiReadTexture`, each of exactly the type SPEC.md §16.8
gives, and optionally `zui_render_thread`, `zui_sharing` and
`zui_tenancy`. `zui_gpu.check(Backend)` is
`zui.checkGpu(Backend, zui_gpu)`; the core takes the vocabulary as an
argument, since it cannot import this package.

| Part | What it is |
|---|---|
| `Texture`, `Buffer`, `Pipeline`, `Swapchain`, `Fence` | handles, indices below their capacity chosen by the caller, so each names the same thing on every backend |
| `StartOptions`, `Capacities` | what `zuiStart` reserves: every table, the passes and draws of one execute, the bytes staged between two, the executes in flight |
| `PipelineDescription`, `Shaders` | a pipeline's code in HLSL, SPIR-V, MSL, WGSL, GLSL and GLSL ES, its target's format, into which alone it draws, its instance stride and its blending; all made after `zuiStart`, none while frames are drawn |
| `TextureDescription`, `PixelRegion` | `rgba8_unorm`, `rg8_unorm`, `rgba16_float` or `rgba32_float`, sampled, drawn into or read back; updated a region at a time |
| `Pass`, `Draw` | a target, a texture or a swapchain's image, cleared or kept; draws of a pipeline with up to 16 textures, 4 ranges of uniforms, instances and a scissor |
| `Capabilities` | what this device can do, which the renderer makes `zui_draw.Device` |
| `TextureRing`, `SharedHandle`, `Shareable` | content drawn on another thread or in another process: textures marked finished by a fence, and handles to share them by, which no backend gives yet |
| `NativeDevice`, `NativeTexture`, `QueueLock` | the API's device, queue or context and textures as integers, for a content stream's producer that draws with the API on its own thread (SPEC.md §16.9.4); made only when `StartOptions.sharing` asks |
| `StartOptions.adopt`, `Tenancy` | a device the program made, which the backend draws on and never destroys, waiting only for its own work (SPEC.md §16.10); `Gpu.start` tries only backends whose `zui_tenancy` includes `.adopt` for its API, each other failing with `CannotAdopt` |
| `DeviceReport`, `DeviceMemory` | what a backend says of the device beside its errors: what an adopted one lacks, the capacity that did not fit `StartOptions.memory_budget_bytes`, the memory held and the system's budget; `Direct3D12`, `Vulkan` and `Recording` report it, and the others keep no budget |
| `validation` | the contract's checks, each giving a `Violation` (why a call breaks the contract, printed as a backend's panic prints it) or null, and `Table`, the slots a backend holds a kind of resource in, refusing a handle past its capacity, not made or made twice; every backend panics through them on a call the contract forbids, such as a pipeline drawn into a target of another format or a fence signalled out of order |

## The set of backends

`Gpu(.{ ... })` names backends at comptime, in order; only those
compile. `start` starts each in turn, making its pipelines, and keeps
the first that starts; `report()` gives each attempt's API and outcome,
`started` or the error, and which started. A backend whose API is in
`Options.switched_off` is not tried, as though the machine lacked it,
and reported `switched_off`. `Gpu` hands out the handles and reserves
their tables at `start`: nothing is allocated after it.

```zig
try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .switched_off = .initOne(.vulkan) });
```

## What it reports

Every failure follows SPEC.md §17.2. A backend refuses what it cannot
hold with its call's error (`Unsupported`, `StagingFull`, `OutOfMemory`,
`OutOfDate`, `SurfaceLost`), and `Gpu` refuses a handle, a pass or a
draw past its capacity with `CapacityExceeded`, counted in
`Gpu.diagnostics` by the capacity's name with the peak it needed. A lost
device is `DeviceLost` from every call after it, and `gpu.lost()`. A
material whose pipeline this device did not make is drawn as its
fallback and counted in `diagnostics.lowered_materials`.
`diagnostics.missing` names what an adopted device lacks,
`diagnostics.over_budget` the capacity whose memory passed the budget,
and `diagnostics.memory` what the backend holds.

## The drawing stage's pipelines

`pipelines.primitives(.{ .colors, .target_format, .blend })` is the
pipeline that draws a batch of `zui_draw`'s primitives, every kind and
corner shape, with the coverage, clip, transform and blending the CPU
reference computes (SPEC.md §13.6): `.colors` is `.color` for
`zui.Color` (64-byte instances) or `.extended_color` for
`zui.ExtendedColor` (72), and `.blend = .replace` makes the pipeline a
content stream's hole draws with, its fragments writing their coverage
as alpha. Beside it:

| Pipeline | What it draws |
|---|---|
| `blurHorizontally(.{ .target_format })` | a backdrop blur's first pass: the scene, read at texture slot 10, blurred along rows into an intermediate texture (`rgba16_float` by default) of the scene's size, scissored to the blur's region; no instances |
| `blurredBackdrop(.{ .colors, .target_format })` | its second pass, in the resumed scene pass: the intermediate, read at slot 10, blurred along columns and drawn times the blur's rectangle's coverage over the scene, before `primitives` draws the tint |
| `reducedBackdrop()`, `blurVertically()`, `enlargedBackdrop(.{ .colors, .target_format })` | a wide blur's passes beside `blurHorizontally`: the scene's region reduced into a half-float texture, each pixel the mean of a square `BackdropReductionUniforms.factor` on a side, with one past each edge; the second pass along columns; and, in the resumed scene pass, the result interpolated back to full size and drawn as `blurredBackdrop` is |
| `material(.{ .name, .colors, .color_function, .spirv_fragment, .hlsl_fragment, .wgsl_color_function, .msl_color_function })` | the material hook, a `MaterialDescription`: a material's rectangle with a rectangle's coverage, clip and blending, its color from the application's GLSL `vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback)`, its 8 parameters in `material_parameters[0]` and `[1]`; `materialVulkanSource` is the stage to compile to SPIR-V, and `materialHlslSource`, around the same function in HLSL (`float4 zuiMaterialColor(float2 position, float2 size, float4 fallback)`), the stage to compile to DXBC; the same function in WGSL (`fn zuiMaterialColor(point: vec2<f32>, size: vec2<f32>, fallback: vec4<f32>) -> vec4<f32>`, its parameters in `material_uniforms.material_parameters`) is its WGSL, assembled by `material` itself, and `materialWgslSource` is that stage, to validate with `naga`; in MSL (`float4 zuiMaterialColor(float2 position, float2 size, float4 fallback, constant MaterialUniforms& material_uniforms)`) it is its MSL, assembled the same way, and `materialMslSource` is that stage, to compile with Xcode's `metal` |
| `sheenMaterial(colors)` | zui's own material through the hook: a band of the color in parameters 0 to 3 sweeping across the fallback, at the phase in parameter 4 |
| `patternMaterial(colors)` | zui's pattern material through the hook, which `zui_gpu.Material.PatternMaterial` names: a pattern between two colors, `solid`, `sheen` or `aurora`, moved by its phase, its colors packed two channels to a parameter; `zui_gpu_renderer.Default` and `zui_webgl.Renderer` list it as their first material. |
| `present(.{ .output })` | a scene drawn into a texture, read at slot 10, written into a swapchain's image: as it is for `sdr`, and for `scrgb_fp16` decoded into linear scRGB times the display's SDR white (`PresentUniforms`); no instances |

`primitiveVariant(.{ .colors, .target_format, .variant })` is a narrow
program of `primitives`: one `PrimitiveVariant` of the 11 in
`PrimitiveVariant.all` (solid rectangles with or without rounded corners
and a border, gradients, glyphs, images and shadows with or without
rounded corners, all untransformed), its fragment stage holding only
that work, drawing the same pixels. A device that runs every branch at
every pixel, taken or not, says so in
`Capabilities.prefers_narrow_programs`; WebGL 2 sets it, as SwiftShader,
Chromium's fallback, is such a device. `Gpu.start` makes
`Options.narrow_pipelines` after `Options.pipelines`, at the handles
following theirs and before the materials', only on a backend that sets
it (`gpu.narrow_pipelines_made`); any other compiles none. The variants
are in GLSL, GLSL ES, SPIR-V and WGSL; their HLSL and MSL are the one
program's, so Direct3D 12 and Metal draw every primitive with it.

A blur's taps are `zui_draw.BlurTaps`', packed into `BlurUniforms` by
`BlurUniforms.init`; each sample is clamped to the region's first and
last pixel centres and interpolated linearly between the two pixels
either side, read by texel, so the passes need no filterable format.

Each holds its code in GLSL 3.30 core (OpenGL 3.3), GLSL ES 3.00 (OpenGL
ES 3, WebGL 2), SPIR-V (Vulkan), HLSL as DXBC (Shader Model 5.1,
Direct3D 12), WGSL (WebGPU) and MSL (Metal Shading Language 3.0). An
application's material has SPIR-V or DXBC only when it gives that
compiled fragment stage, and WGSL or MSL only when it gives its color
function in that language.

The shaders are written by hand in `src/shaders/`: one source per stage
in GLSL, given each dialect's preamble at comptime, and one each in
HLSL, WGSL and MSL beside it, line for line, assembled the same way. A
variant's defines (`ZUI_EXTENDED_COLOR`, `ZUI_REPLACE`,
`ZUI_PRESENT_SCRGB`) are `#define`s in GLSL, HLSL and MSL, and in WGSL,
which has no preprocessor, `bool` constants every variant declares,
branched on with `if`. A narrow program's (`ZUI_ONLY_<KIND>`,
`ZUI_SQUARE_CORNERS`, `ZUI_BORDERLESS`, `ZUI_UNTRANSFORMED`) are written
in GLSL and WGSL alone, so its HLSL and MSL are the one program's text,
compiled once by `shaders-check-hlsl`, `shaders-dxbc` and
`shaders-check-msl`, its DXBC the one program's file. The SPIR-V is
compiled offline from the Vulkan dialect's and committed in
`src/shaders/spirv/`, and the DXBC from the HLSL by the Windows SDK's
`fxc` and committed in `src/shaders/dxbc/`; WebGPU and Metal take the
WGSL and the MSL as text, so they are embedded as assembled and nothing
is compiled from them. Building the module runs no shader tool.

Every pipeline binds alike, as `pipelines` writes down:

| Binding | What it holds |
|---|---|
| texture slot 0 (`texture_slots.clips`) | the clips, `rgba32_float`, one texel each, `table_row_texels` (1,024) to a row |
| texture slot 1 (`texture_slots.transforms`) | the transforms, `rgba32_float`, three texels each: `to_device`, then `to_local` |
| texture slots 2 to 9 | the batch's 8 scene textures: glyph atlas pages (`rg8_unorm`, coverage in green) and images (`rgba8_unorm`) |
| texture slot 10 (`texture_slots.source`) | the texture a pass reads at the pixel it draws: the scene, or a blur's intermediate |
| uniform range 0 (`uniform_ranges.draw`) | `DrawUniforms`: the target's size, whether its rows count up, and the scene texture in each slot |
| uniform range 1 (`uniform_ranges.pass`) | a pass's own: `BlurUniforms`, `BackdropReductionUniforms`, a material's 8 parameters or `PresentUniforms` |
| instances | the primitive records, read as `instanceAttributes(colors)` says; no vertex buffer, `vertex_count` (4) vertices of a strip each |

OpenGL finds a texture slot by its sampler's name, `zui_texture_<slot>`,
and a uniform range by its block's, `zui_uniforms_<range>`
(`opengl_names`); Vulkan, at binding `<slot>` of set 0, its one sampler
at binding 16, and a uniform range at binding `<range>` of set 1
(`vulkan_bindings`); Direct3D 12, in register space 0, texture slot `n`
at `t<n>`, uniform range `n` at `b<n>` and the sampler at `s0`, and the
instance attribute at location `n` as the per-instance input
`ZUI_ATTRIBUTE` at semantic index `n` (`direct3d_registers`); WebGPU, as
Vulkan, texture slot `n` at `@group(0) @binding(n)`, the sampler at
`@group(0) @binding(16)` and uniform range `n` at
`@group(1) @binding(n)`, the instance attribute at location `n` at the
vertex stage's `@location(n)`, and each stage's entry point `main`
(`webgpu_bindings`); Metal, texture slot `n` at `[[texture(n)]]`,
uniform range `n` at `[[buffer(n)]]` and the sampler at
`[[sampler(0)]]`, the instance attribute at location `n` at the vertex
stage's `[[attribute(n)]]`, its vertex buffer at buffer index 30, and
each stage's entry point `main0`, since MSL reserves `main`
(`metal_bindings`). Every texture is a `texture_2d<f32>` read by
`textureLoad`, or in MSL a `texture2d<float>` read by `read`, so the
tables' `rgba32_float` bind as unfilterable floats. The uniform blocks
pack the same under HLSL's, WGSL's and MSL's rules as under std140,
which the tests check member by member. Direct3D's, WebGPU's and Metal's
clip space points y up over rows that count down, so their vertex stages
flip y where Vulkan's do not, and a strip's winding is reversed: a
Direct3D, WebGPU or Metal backend draws with culling off.

## The recording backend

`Recording(.{ ... })` records every call, keeps textures, buffers and
swapchain images in memory reserved at start (`memory_bytes`, 4 MiB by
default), and answers read-back from what was written and cleared; it
rasterizes nothing. It can be made to report another API, to fail at
start, to refuse a pipeline by name, and, with `loseDevice()`, to lose
its device. It panics on a call the contract forbids, such as sampling a
pass's own target. Its checks, and its tables of resources, are
`zui_gpu.validation`'s, which every backend makes, each panicking with
its own text.

## Conformance

`expectGpuConforms(Backend, gpa, .{ .pipeline, .surface })` checks a
backend: what it reports, textures written in part and read back,
refusals past its limits, clears into SDR and HDR targets, pipelines and
draws, a swapchain made, resized and presented, nothing allocated after
`zuiStart`, and starting again after it stops. It starts the backend for
`.surface`, as `StartOptions.surface`, so a backend that must make its
device on a window's display can present to it. With `.adopt` it starts
on a device the test made, and with `.other_work`, a job on another
queue of that device, it fails if the backend waits for the job. A
draw's pixels are checked against the CPU reference by
`17-draw:04-conformance-on-the-reference`.

## Development

Run from `gpu/`:

| Command | What it does |
|---|---|
| `zig build test` | the recording backend through the conformance suite, the contract's checks, and the set of backends, the handles, a lost device, the capacities, the embedding types and the drawing stage's pipelines |
| `zig build check` | compiles the tests, natively and for `wasm32-freestanding` |
| `zig build fmt` | formats the package |
| `zig build shaders-check` | runs `shaders-check-glsl`, `shaders-check-hlsl` and `shaders-check-wgsl`, and on macOS `shaders-check-msl`; neither `test` nor `check` runs any of the shader steps, which need their tools on the path |
| `zig build shaders-check-glsl` | validates each GLSL 3.30 and GLSL ES 3.00 stage with `glslangValidator`, and each committed SPIR-V file with `spirv-val` for Vulkan 1.0; CI runs it, and `shaders-spirv`, in a job of its own |
| `zig build shaders-check-hlsl` | compiles each HLSL stage with `fxc /WX` for Shader Model 5.1, failing on any warning; CI runs it, and `shaders-dxbc`, in a job of its own on Windows with the fxc of SDK 10.0.26100.0, whose bytes the committed DXBC are |
| `zig build shaders-check-wgsl` | validates each WGSL stage with `naga`, found on the path or in cargo's bin directory (`cargo install naga-cli --locked`); CI runs it, with naga 30.0.2, in the job that runs `shaders-check-glsl` |
| `zig build shaders-check-msl` | compiles each MSL stage with `xcrun -sdk macosx metal -std=metal3.0 -Werror`, failing on any warning; it needs macOS, Xcode and its Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`), fails elsewhere saying so, and CI runs it in a job of its own on macOS |
| `zig build shaders` | runs `shaders-spirv` and `shaders-dxbc`; run it after changing a shader, and commit what it writes |
| `zig build shaders-spirv` | compiles each stage's Vulkan GLSL into its SPIR-V in `src/shaders/spirv/` with `glslangValidator -V` |
| `zig build shaders-dxbc` | compiles each stage's HLSL into its DXBC in `src/shaders/dxbc/` with `fxc`, its debug and private data stripped and its reflection kept, so two runs write the same bytes |

`fxc` comes with the Windows SDK, in
`C:\Program Files (x86)\Windows Kits\10\bin\<version>\x64\`; put that
directory on the path to run the HLSL steps.
