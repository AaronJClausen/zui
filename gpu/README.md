# zui_gpu

The GPU contract (SPEC.md §16.8): what a GPU backend provides, checked
at comptime by `zui.checkGpu`, and nothing a general-purpose graphics
library would add. A backend starts a device, keeps the textures,
buffers, swapchains and fixed list of pipelines it is told to make, runs
passes of draws and reads a texture back; the scene builder (`zui_draw`)
has already made the primitives it draws. Pure Zig, importing only
`zui`, for every target the core builds for, `wasm32-freestanding` among
them.

No backend draws on a GPU yet: `Recording` is the only one, and passes
the contract's conformance suite with no GPU. zui's own backends for
Direct3D 12, OpenGL and OpenGL ES, WebGL 2, Vulkan, WebGPU and Metal
come with `18-gpu:03-direct3d` to `18-gpu:07-webgpu` and
`14-macos:05-metal`, each in a directory of its own here, and the GPU
renderer that drives them with `17-draw:05-renderers-on-zui-draw`.

```zig
const zui_gpu = @import("zui_gpu");

var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{ .api = .vulkan, .fail_at_start = error.DriverMissing }), zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
defer gpu.stop();
const report = gpu.report(); // the second started; the first failed with error.DriverMissing

const Ui = zui.Context(.{ .ImageHandle = zui_gpu.Image, .MaterialHandle = zui_gpu.Material, .commands = .initOne(.material) });
const portrait = try gpu.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels });
const glow: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
```

## The contract

A backend is a struct with `zui_api`, `zui_surfaces` and every call from
`zuiStart` to `zuiReadTexture`, each of exactly the type SPEC.md §16.8
gives, and optionally `zui_render_thread` and `zui_sharing`.
`zui_gpu.check(Backend)` is `zui.checkGpu(Backend, zui_gpu)`; the core
takes the vocabulary as an argument, since it cannot import this
package.

| Part | What it is |
|---|---|
| `Texture`, `Buffer`, `Pipeline`, `Swapchain`, `Fence` | handles, indices below their capacity chosen by the caller, so each names the same thing on every backend |
| `StartOptions`, `Capacities` | what `zuiStart` reserves: every table, the passes and draws of one execute, the bytes staged between two, the executes in flight |
| `PipelineDescription`, `Shaders` | a pipeline's code in HLSL, SPIR-V, MSL, WGSL, GLSL and GLSL ES, its target's format, its instance stride and its blending; all made after `zuiStart`, none while frames are drawn |
| `TextureDescription`, `PixelRegion` | `rgba8_unorm`, `rg8_unorm`, `rgba16_float` or `rgba32_float`, sampled, drawn into or read back; updated a region at a time |
| `Pass`, `Draw` | a target, a texture or a swapchain's image, cleared or kept; draws of a pipeline with up to 16 textures, 4 ranges of uniforms, instances and a scissor |
| `Capabilities` | what this device can do, which the renderer makes `zui_draw.Device` |
| `TextureRing`, `SharedHandle`, `Shareable` | content drawn on another thread or in another process: textures marked finished by a fence, and handles to share them by; in the contract, implemented by no backend yet |

## The set of backends

`Gpu(.{ ... })` names backends at comptime, in order; only those
compile. `start` starts each in turn, making its pipelines, and keeps
the first that starts; `report()` gives each attempt's API and outcome,
`started` or the error, and which started. `Gpu` hands out the handles
and reserves their tables at `start`: nothing is allocated after it.

## What it reports

Every failure follows SPEC.md §17.2. A backend refuses what it cannot
hold with its call's error (`Unsupported`, `StagingFull`, `OutOfMemory`,
`OutOfDate`, `SurfaceLost`), and `Gpu` refuses a handle, a pass or a
draw past its capacity with `CapacityExceeded`, counted in
`Gpu.diagnostics` by the capacity's name with the peak it needed. A lost
device is `DeviceLost` from every call after it, and `gpu.lost()`. A
material whose pipeline this device did not make is drawn as its
fallback and counted in `diagnostics.lowered_materials`.

## The recording backend

`Recording(.{ ... })` records every call, keeps textures, buffers and
swapchain images in memory reserved at start (`memory_bytes`, 4 MiB by
default), and answers read-back from what was written and cleared; it
rasterizes nothing. It can be made to report another API, to fail at
start, to refuse a pipeline by name, and, with `loseDevice()`, to lose
its device. It panics on a call the contract forbids, such as sampling a
pass's own target.

## Conformance

`expectGpuConforms(Backend, gpa, .{ .pipeline, .surface })` checks a
backend: what it reports, textures written in part and read back,
refusals past its limits, clears into SDR and HDR targets, pipelines and
draws, a swapchain made, resized and presented, nothing allocated after
`zuiStart`, and starting again after it stops. A draw's pixels are
checked against the CPU reference by
`17-draw:04-conformance-on-the-reference`.

## Development

Run from `gpu/`:

| Command | What it does |
|---|---|
| `zig build test` | the recording backend through the conformance suite, and the set of backends, the handles, a lost device, the capacities and the embedding types |
| `zig build check` | compiles the tests, natively and for `wasm32-freestanding` |
| `zig build fmt` | formats the package |
