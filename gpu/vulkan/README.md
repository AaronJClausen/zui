# zui_gpu_vulkan

zui's GPU backend on Vulkan 1.3 (SPEC.md §16.8): `Vulkan`, which keeps
the GPU contract of `zui_gpu` and draws the drawing stage's pipelines,
`zui_gpu.pipelines`, from their SPIR-V, into textures of its own, and
presents them to Wayland, X11 and Win32 windows. The GPU renderer tries
it first on Linux, and after Direct3D 12 on Windows.

```zig
const zui_gpu = @import("zui_gpu");
const zui_gpu_vulkan = @import("zui_gpu_vulkan");

var gpu: zui_gpu.Gpu(.{ zui_gpu_vulkan.Vulkan, zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &.{ zui_gpu.pipelines.primitives(.{}), zui_gpu.pipelines.present(.{}) } });
defer gpu.stop();
// gpu.report().startedApi() is .vulkan where a device of Vulkan 1.3 starts
```

## What it needs at run time

Nothing of Vulkan is linked: the module links libc alone on Linux, and
nothing but kernel32 on Windows, and `zuiStart` opens the system's
loader, `libvulkan.so.1` with `std.DynLib`, or `vulkan-1.dll` from
Windows' system directory alone with `LoadLibraryExA`'s
`LOAD_LIBRARY_SEARCH_SYSTEM32`, and finds `vkGetInstanceProcAddr` there;
every other entry point comes through it, then through
`vkGetDeviceProcAddr` for the device's. Its types, enums and
function-pointer tables are written by hand in `src/vk.zig`, from
`vulkan_core.h`; no third-party binding is used.

It needs Vulkan 1.3, of the loader and of the device, and the device's
dynamic rendering, synchronization2 and timeline semaphores, each
checked rather than assumed, so it makes no render pass or framebuffer.
It lists the physical devices in the order `StartOptions.power` gives
(`high_performance` a discrete GPU first, `low_power` an integrated one,
`default` the loader's order with a CPU device last), passes over any
below 1.3 or lacking a feature, and makes one graphics queue on the
first left. `Capabilities.adapter` is the device's name.

`StartOptions.validation` makes the instance with
`VK_LAYER_KHRONOS_validation` and `VK_EXT_debug_utils` where both are
installed, counts the layer's errors in `validationErrorCount()` and
adds them to `failureMessage()` when a call fails; where they are not,
the backend starts without them. The layer reports a call on the thread
that made it, a producer's among them, so the log it writes is held
behind a spin lock only while a message is added or read. A missing
loader or entry point, or an instance the loader refuses, is
`error.DriverMissing`; no physical device is `error.NoSuitableAdapter`;
and devices that all fall short are `error.FeatureMissing`,
`failureMessage()` saying why for each. On any system but Linux, the
BSDs and Windows the module compiles and `zuiStart` returns
`error.DriverMissing`.

## On a program's device

```zig
const device: zui.AdoptedDevice = .{ .vulkan = .{
    .get_instance_proc_addr = @intFromPtr(getInstanceProcAddr),
    .instance = @intFromPtr(instance),
    .physical_device = @intFromPtr(physical_device),
    .device = @intFromPtr(vulkan_device),
    .api_version = vk.API_VERSION_1_3,
    .queue_family = graphics_family,
    .queue_index = 1, // the program keeps queue 0
    .extensions = &.{"VK_KHR_swapchain"},
    .features = @intFromPtr(&enabled_features), // the VkPhysicalDeviceFeatures2 the device was made with
} };
try gpu.start(gpa, .{ .start = .{ .adopt = device, .surface = surface }, .pipelines = &drawing_pipelines });
```

The backend opens no loader, and `zuiStop` destroys only what it made.
`zuiStart` checks the version, the three features, in Vulkan 1.2's and
1.3's structures or in each feature's own, and, for a window,
`VK_KHR_swapchain` and the window's surface extension; what is missing
is `error.FeatureMissing`, named in `zuiDeviceReport().missing`. A queue
that does not present to the window is `error.CannotPresent`. zui
submits and presents to the one queue, under `queue_lock` where it is
given. The program enables `VK_EXT_memory_budget` itself for the
system's budget to be reported.

A device zui makes asks for `VK_EXT_global_priority`'s `HIGH`; where the
driver refuses it, as NVIDIA's does on Windows, the device is made again
without it, and `Capabilities.queue_priority` is `normal`. Each
allocation counts against `StartOptions.memory_budget_bytes`, and the
budget `VK_EXT_memory_budget` gives is read at most once a second.

## What it draws

Everything is reserved at `zuiStart`: one graphics queue and one
timeline semaphore of its own, signalled with each execute's value; a
command pool, its command buffer and a descriptor pool for each of
`Capacities.frames_in_flight`, the pool holding a set of each layout for
every draw of an execute; one pipeline layout of two set layouts, as
`zui_gpu.pipelines.vulkan_bindings` says, 16 sampled images and the
bilinear clamping sampler, immutable, at binding 16 of set 0, and four
uniform buffers in set 1; an upload buffer of `Capacities.staging_bytes`
for each frame (at least 256 KiB, the widest row); a readback buffer of
the same size; and a texture of transparent black and a range of zeros,
at every slot and range a draw leaves unbound. Every texture and buffer
has memory of its own, held in a table reserved at start, and is
destroyed once the last execute that uses it has finished, so nothing
waits for the queue to empty outside `zuiStop`.

A write is copied into the current frame's upload region and recorded as
a copy, which runs before the next execute's passes; a write past the
region is submitted in parts. A pass moves its target and every texture
its draws read into their layouts behind one barrier over every command
before it, begins dynamic rendering, clears its target or keeps it, and
records each draw: its pipeline, its scissor, its textures and uniform
ranges as descriptor sets of the frame's own (a range is bound 16 KiB
long, and a uniform buffer is made that much longer, so none reaches
past it), its instances as the one vertex buffer, and an instanced
triangle strip. Each pipeline is made by `zuiCreatePipeline`, never
while drawing, from its `spirv` code, the SPIR-V committed in
`gpu/src/shaders/spirv/`, its vertex input from
`zui_gpu.pipelines.instanceAttributes`, blending as its `Blend` says,
`replace` among them; code that is not SPIR-V, or that the device
refuses, is `error.PipelineRejected`, saying which pipeline. An execute
ends with a signal of the timeline semaphore, and the next past
`Capacities.frames_in_flight` waits for the oldest, at most 5 s before
the device is taken as lost; so does a lost device. `zuiReadTexture`
copies into the readback buffer as many rows at a time as it holds and
waits for each band.

| | |
|---|---|
| `Capabilities` | `api` `.vulkan`; `adapter` the device's name; textures to 16,384 on a side, or the device's largest; the formats the device samples, and draws into with blending, in optimal tiling, as `vkGetPhysicalDeviceFormatProperties` reports them, `rgba8_unorm` and `rg8_unorm` required; `scrgb_fp16` output where it draws into `rgba16_float`; `read_back`; every corner shape; `sharing` `.within_device` when `StartOptions.sharing` asks |
| surfaces | `offscreen`: a swapchain is a texture of its own, `rgba8_unorm` or `rgba16_float` as its output format says, read with `readSwapchain`; presenting it counts it. `wayland` and `x11` off Windows, `win32` on it: a swapchain of the window's, below. Any other surface is `error.SurfaceUnsupported`, saying so |

With `StartOptions.sharing`, a content stream's producer draws on the
same device from its own thread: `zuiNativeDevice` gives it a second
queue of the family, or, where the family has only one, zui's own with a
lock both hold around each submission. A shared texture is lent and
returned in `SHADER_READ_ONLY_OPTIMAL`, finished by a timeline
semaphore.

## Presenting to windows

The instance is made with `VK_KHR_surface`, `VK_KHR_wayland_surface`,
`VK_KHR_xlib_surface`, `VK_KHR_win32_surface` and
`VK_EXT_swapchain_colorspace`, each where the loader offers it, and the
device with `VK_KHR_swapchain` where it offers it; a window whose
extension is missing is `error.SurfaceUnsupported`, `failureMessage()`
naming it. A Wayland window's surface is made from libwayland's
`wl_display` and `wl_surface`, an X11 window's from Xlib's `Display` and
the window's XID, and a Win32 window's from its `HWND` and the program's
module, `GetModuleHandleW(null)`, as `zui.Surface` carries only the
window.

`zuiCreateSwapchain` makes the surface, checks that the device's
graphics queue presents to it, and makes the swapchain, everything it
holds reserved there: up to 8 images, a semaphore for each to present
after, and one more than that to acquire with. A window's swapchain
draws into a texture of its own, as an `offscreen` one does, and a
present copies it into the window's image: an `sdr` swapchain takes
`rgba8_unorm` in sRGB where the window offers it, copied as it is, and
otherwise `bgra8_unorm`, blitted; an `scrgb_fp16` one takes
`rgba16_float` in extended linear sRGB, and is refused where the window
does not offer it. A transparent swapchain's alpha is premultiplied, or
inherited where that is what the window takes; a window that blends no
alpha, such as an X11 window of a 24-bit visual, is presented opaque.
Mailbox is chosen where the window offers it, and FIFO elsewhere, as the
host's frame clock paces presents. On a program's device a Win32 window
is presented to with FIFO, since NVIDIA's driver waits for every queue
of the device, the program's among them, when it makes a mailbox
swapchain again. On X11 that driver waits for them with FIFO too,
whenever a swapchain is made again or destroyed, so a resize there may
take as long as the work the program has submitted. The window's size
sets the swapchain's where it has one (X11); on Wayland, the size given
does.

The first pass that targets a window's swapchain acquires its next
image, which the submit that copies into it waits for, and the present
waits for that submit's semaphore; every other wait is the backend's own
timeline semaphore. `readSwapchain` copies into the acquired image and
reads it back, before it is presented, where the window's images may be
read and are the swapchain's size, and otherwise reads the texture. An
image out of date, or not given within 5 s, leaves the swapchain
`error.OutOfDate` at its next present, and a window that is gone
`error.SurfaceLost`; neither presents, and a suboptimal one presents.
NVIDIA's driver reports a destroyed Win32 window as out of date, so an
image out of date is taken as lost where the surface's capabilities say
the surface is. A present signals nothing itself, so an empty submit
after it signals the timeline semaphore; `zuiResizeSwapchain` and
`zuiDestroySwapchain` wait for the window's last such value, and
resizing makes the swapchain again from the one before it.

## Limits

- A window's present copies the drawn texture into its image, one copy
  of the window a frame, rather than drawing into the image itself.
- Once Direct3D 12's debug layer is on in a process, NVIDIA's Vulkan
  driver ends the process, with exit code 125, in `vkDestroyDevice` when
  an scRGB Win32 swapchain was destroyed unpresented and none was
  presented after it. Only tests start both backends in one process.
- A lost device is reported as `DeviceLost`, with its reason in
  `failureMessage()`; recovering from it is
  `19-present:04-loss-and-resize`'s.
- A content stream's producer in another process (SPEC.md §16.9) waits
  for `28-embed:03-across-processes`.
- Every barrier covers every command before and after it, which is
  correct and not the narrowest.
- The windows of `src/conformance.zig` repeat `gpu/gl/`'s; they should
  be merged.

## Development

Run from `gpu/vulkan/`:

| Command | What it does |
|---|---|
| `zig build test` | with the validation layer where it is installed: the backend through `zui_gpu.expectGpuConforms` with the primitive pipeline of either color and an `offscreen` swapchain; `zui_gpu.Gpu` starting it, and skipping a backend before it that fails to start; a program's device drawn on under its queue lock and left to it, and one lacking the version or a feature refused by name; a memory budget kept; a Cocoa window's swapchain refused with its reason, and an offscreen one drawn and read back; every pipeline of the drawing stage made, SPIR-V that is not SPIR-V refused; a write and a read wider than a frame's staging done in parts; the present pass copying an SDR scene exactly and decoding into scRGB, a backdrop blur of one color leaving it, the sheen material drawing; the layer reporting a producer's call on the producer's thread while the backend reads and clears its log; and every scene of the test card built by `zui_draw`, drawn, read back and compared with its approved image within SPEC.md §16.2's tolerance for each kind that drew a pixel. The tests that draw fail on any error the validation layer reports. Where no loader or device starts, they are skipped, saying why |
| `zig build conformance` | the backend through `zui_gpu.expectGpuConforms` on a window's swapchain, and again on a program's device while another of its queues copies for 1.5 s, which no call waits for (left out for NVIDIA's driver on X11, which waits for it itself); a program's device that cannot present refused; every scene of the test card drawn into the window, read back before each present and compared with its approved image; a transparent window drawn and presented, and an scRGB one where the window offers it; a window's swapchain resized; and on Windows a window resized behind its swapchain's back, out of date until the swapchain is resized, then destroyed, lost. A Win32 window never shown on Windows; elsewhere Wayland, or X11 with `ZUI_HOST_BACKEND=x11`, in a window no one sees, through the client libraries opened at run time; skipped where there is no display server or no Vulkan device |
| `zig build check` | compiles the tests, the conformance among them on Linux and Windows; on macOS, where they would skip |
| `zig build fmt` | formats the package |

The tests draw on the device the loader lists first. To run them on
another, name its driver's manifest:

```sh
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json zig build test -Dtest-filter=e
ZUI_HOST_BACKEND=x11 zig build conformance -Dtest-filter=e
```

A run's result is cached by its build, not by the environment, so a
filter (here, every test whose name holds an "e") makes it run again.

With `-Dzui-sanitize-thread=true` the backend is built with
ThreadSanitizer too. Under it, a start on NVIDIA's driver fails a check
in ThreadSanitizer's interceptors, so run it on lavapipe:

```sh
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json zig build test -Dzui-sanitize-thread=true -Dtarget=x86_64-linux-gnu -Dtest-filter=thread
```
