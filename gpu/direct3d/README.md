# zui_gpu_direct3d

zui's GPU backend on Direct3D 12 (SPEC.md §16.8): `Direct3D12`, which
keeps the GPU contract of `zui_gpu` and draws the drawing stage's
pipelines, `zui_gpu.pipelines`, from their DXBC, into textures of its
own and into Win32 windows, shown through DirectComposition. It is what
Windows will draw with once a renderer drives it.

```zig
const zui_gpu = @import("zui_gpu");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");

var gpu: zui_gpu.Gpu(.{ zui_gpu_direct3d.Direct3D12, zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &.{ zui_gpu.pipelines.primitives(.{}), zui_gpu.pipelines.present(.{}) } });
defer gpu.stop();
// gpu.report().startedApi() is .direct3d12 on every Windows: WARP where no GPU starts
```

## What it needs at run time

Nothing of Direct3D or DXGI is linked: `zuiStart` opens `d3d12.dll` and
`dxgi.dll` with `LoadLibraryW` and finds `D3D12CreateDevice`,
`D3D12GetDebugInterface`, `D3D12SerializeRootSignature` and
`CreateDXGIFactory2` with `GetProcAddress`, and the first window's
swapchain opens `dcomp.dll` and `user32.dll` for
`DCompositionCreateDevice2`, `IsWindow` and `GetClientRect`; the module
calls only kernel32 besides. Its COM interfaces are written by hand in
`src/d3d12.zig`, each vtable in the SDK headers' order. It asks DXGI 1.6
for the hardware adapters in the order `StartOptions.power` gives
(`EnumAdapterByGpuPreference`) and keeps the first that makes a device
at feature level 11_0, and WARP, the software rasterizer every Windows
has, where none does. With the environment variable
`ZUI_DIRECT3D12_ADAPTER=warp` (`forced_adapter_variable`) it skips the
hardware adapters and starts WARP. `Capabilities.adapter` is the
adapter's description.

`StartOptions.validation` enables the debug layer for the process where
it is installed (Windows' optional *Graphics Tools*), and the backend
reads its messages into `failureMessage()`, and counts its errors in
`validationErrorCount()`; where it is not installed the backend starts
without it. A missing library or entry point is `error.DriverMissing`,
and no adapter, WARP among them, making a device is
`error.NoSuitableAdapter`; `failureMessage()` says which. On any system
but Windows the module compiles and `zuiStart` returns
`error.DriverMissing`.

## On a program's device

```zig
try gpu.start(gpa, .{ .start = .{ .adopt = .{ .direct3d12 = .{ .device = @intFromPtr(d3d12_device) } } }, .pipelines = &drawing_pipelines });
```

The backend keeps a reference to the `ID3D12Device`, makes its own
direct queue on it, and releases both at `zuiStop`. A device below
feature level 11_0 is `error.FeatureMissing`, named in
`zuiDeviceReport().missing`. `StartOptions.validation` never enables the
debug layer there, which would remove the program's device: it reads the
messages stored after the start where the program enabled it, and clears
none.

The queue zui draws on is made at `D3D12_COMMAND_QUEUE_PRIORITY_HIGH` on
any device, or at normal priority where the system refuses it, as
`Capabilities.queue_priority` says. Each resource counts for what
`GetResourceAllocationInfo` gives, against
`StartOptions.memory_budget_bytes`, and `QueryVideoMemoryInfo` is read
at most once a second.

## What it draws

Everything is reserved at `zuiStart`: one direct queue and one fence of
its own; a command allocator for each of `Capacities.frames_in_flight`;
one command list; one root signature for every pipeline, a table of 16
shader resource views at `t0` to `t15`, four root constant buffers at
`b0` to `b3` and the bilinear clamping sampler at `s0`, as
`zui_gpu.pipelines.direct3d_registers` says; descriptor heaps for every
texture's views and, shader-visible, for every draw of every frame in
flight; an upload buffer of `Capacities.staging_bytes` for each frame
(at least 256 KiB, the widest row); and a readback buffer of the same
size. Every texture and buffer is a committed resource held in a table
reserved at start, and is released once the last execute that uses it
has finished, so nothing waits for the queue to empty outside `zuiStop`.

A write is copied into the current frame's upload region and recorded as
a copy, which runs before the next execute's passes; a write past the
region is submitted in parts. A pass transitions its target and every
texture and buffer its draws read, binds its target, clears it or keeps
it, and records each draw: its pipeline, its scissor, its textures'
views copied into a table of the frame's own, its uniform ranges as root
constant buffers (a range left unbound reads zeros), its instances as
the one vertex buffer, and an instanced triangle strip. Each pipeline is
made by `zuiCreatePipeline`, never while drawing, from its `hlsl` code,
the DXBC committed in `gpu/src/shaders/dxbc/`, its input layout from
`zui_gpu.pipelines.instanceAttributes`, blending as its `Blend` says,
`replace` among them; DXBC the device refuses is
`error.PipelineRejected`, saying which pipeline. An execute ends with a
signal of the fence, and the next past `Capacities.frames_in_flight`
waits for the oldest, at most 5 s before the device is taken as lost; so
does a removed device. `zuiReadTexture` copies into the readback buffer
as many rows at a time as it holds and waits for each band.

A `win32` window's swapchain is a flip-model swapchain of two buffers on
the backend's queue, made for composition and shown through a
DirectComposition device, target and visual of its own, so the window's
system backdrop shows through its alpha where
`SwapchainDescription.transparent` asks for it (premultiplied), and its
alpha is ignored otherwise. An `sdr` swapchain is `rgba8_unorm`, a
`scrgb_fp16` one `rgba16_float` in scRGB's color space; each buffer's
render target view is in the heap reserved at start, two for each of
`Capacities.swapchains`. A pass draws into the current buffer, and
`readSwapchain` reads it before it is presented. `zuiPresent` returns
the buffer to the present state, presents it with the display's refresh
and signals the fence after it; then a window whose client size differs
from its size when the swapchain was made or last resized is
`error.OutOfDate`, and a window that is gone is `error.SurfaceLost`,
nothing presented. `zuiResizeSwapchain` waits only for its own buffers'
last executes and presents, and a resize DXGI refuses keeps the old
size, still drawn into, saying why in `failureMessage()`. A removed
device, from a present or a resize, is `DeviceLost`.

| | |
|---|---|
| `Capabilities` | `api` `.direct3d12`; `adapter` the adapter's description; textures to 16,384 on a side; every format sampled and drawn into; `sdr` and `scrgb_fp16` output; `read_back`; every corner shape; `sharing` `.within_device` when `StartOptions.sharing` asks |
| surfaces | `offscreen`: a swapchain is a texture of its own, `rgba8_unorm` or `rgba16_float` as its output format says, read with `readSwapchain`; presenting it counts it. `win32`: a DirectComposition swapchain of the window, `sdr` or `scrgb_fp16`, opaque or transparent |

## Limits

- A `win32` surface carries no transparency, so
  `SwapchainDescription.of` makes an opaque swapchain for it; a
  transparent one is asked for in the description itself.
- A removed device is reported as `DeviceLost`, with its reason in
  `failureMessage()`; recovering from it is not done yet.
- With `StartOptions.sharing`, a content stream's producer draws on the
  same device from its own thread, on a direct queue made for producers;
  a shared texture is lent and returned in `COMMON`, finished by an
  `ID3D12Fence`. A producer in another process (SPEC.md §16.9) waits for
  `28-embed:03-across-processes`.

## Development

Run from `gpu/direct3d/`:

| Command | What it does |
|---|---|
| `zig build test` | with the debug layer where it is installed: the backend through `zui_gpu.expectGpuConforms` with the primitive pipeline of either color and an `offscreen` swapchain; `zui_gpu.Gpu` starting it; a program's device drawn on and left to it, and one below feature level 11_0 refused; a memory budget kept; a window's swapchain refused, with its reason, as is a surface it cannot draw to; every pipeline of the drawing stage made, a broken one refused; a write and a read wider than a frame's staging done in parts; the present pass copying an SDR scene exactly and decoding into scRGB, a backdrop blur of one color leaving it, the sheen material drawing; and every scene of the test card built by `zui_draw`, drawn, read back and compared with its approved image within SPEC.md §16.2's tolerance for each kind that drew a pixel. The tests that draw fail on any error the debug layer reports. Where no adapter starts, they are skipped, saying why |
| `zig build conformance` | with the debug layer where it is installed, in a Win32 window of the test card's size that is never shown: `zui_gpu.expectGpuConforms` on the window's swapchain, and again on a program's device, on a hardware adapter while its compute queue copies for 1.5 s, which no call waits for; every scene of the test card drawn into the window, read back before each present and compared with its approved image; a transparent swapchain keeping its alpha through a resize; an scRGB swapchain holding the half floats the present pass decodes; `error.OutOfDate` once the window is resized behind its swapchain's back, until the swapchain is resized, and `error.SurfaceLost` once it is destroyed. Skipped on any system but Windows, and where no adapter starts |
| `zig build check` | compiles the tests and the conformance harness; on Linux and macOS, where they would skip |
| `zig build fmt` | formats the package |

The tests draw on the first hardware adapter. To run them on WARP
instead, as CI's runner, which has no GPU, does:

```sh
ZUI_DIRECT3D12_ADAPTER=warp zig build test -Dtest-filter=e
ZUI_DIRECT3D12_ADAPTER=warp zig build conformance -Dtest-filter=e
```

On WARP, the check that no call waits for the program's compute queue is
left out, and the run says so: once a swapchain has presented, WARP's
`ResizeBuffers` waits for every queue of the device, with zui or without
it. So CI does not cover that check; run `conformance` on a GPU after
changing what the backend waits for.

A run's result is cached by its build, not by the environment, so a
filter (here, every test whose name holds an "e") makes it run again.
