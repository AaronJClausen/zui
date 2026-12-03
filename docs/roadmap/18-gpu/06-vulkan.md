## 18-gpu:06-vulkan — Vulkan

The first choice on Linux and Android, and a choice on Windows.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5; its lines confirmed at
`6c8fd8e`).

- **F-10: Linux windowing is tied to link-time libraries.**
  `hosts/native/build.zig:28` links libc and eight libraries:
  wayland-client, xkbcommon, X11, X11-xcb, xcb, xcb-xkb, xcb-cursor and
  xkbcommon-x11. The renderer adds EGL, wayland-egl and X11
  (`renderers/sokol/build.zig:144`). EGL and Vulkan's window integration
  take libwayland's or Xlib's own objects, which is why `Surface`
  carries them.

**Plan.** Loaded at run time. Its swapchain is the window system's where
zui still uses one, and images zui allocates and hands to the host once
`21-windowing:04-wayland-wire` lands. For content streams (SPEC.md
§16.8, §16.9.7), timeline semaphores as fences, a queue reserved at
start for producers where the family has a second, external memory and
semaphores (dma-bufs and sync files on Linux, handles on Windows) for
`.across_processes`, and `deviceUUID` as `Capabilities.adapter`. For
sharing the GPU (SPEC.md §16.10), every Vulkan call goes through the
`vkGetInstanceProcAddr` it was started with, its own loader's or the
program's, so an adopted device needs no second loader; its device's
features and extensions are checked rather than assumed; it submits to
one queue, under the program's lock when it is given one; and it waits
only on its own fences, as `18-gpu:03-direct3d` does. Declaring
`zui_tenancy` and its calls is `31-compute:02-adopt-a-device`'s, and
later items'.

**Done when.**

- [ ] the backend passes `17-draw:04-conformance-on-the-reference`'s
  suite on Linux and Windows
- [x] with Vulkan made to fail, the same binary starts OpenGL, and with
  both, the CPU renderer
- [ ] a lost device is recovered through `19-present:04-loss-and-resize`

**Waits for** `18-gpu:03-direct3d`, `19-present:02-the-app-loop`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** In progress. Slice 1 done: `gpu/vulkan/`, the module
`zui_gpu_vulkan` and its backend `Vulkan` (`zui_surfaces` `offscreen`),
linking libc alone and opening `libvulkan.so.1` at run time, every other
entry point through `vkGetInstanceProcAddr` and `vkGetDeviceProcAddr`,
its types written by hand in `src/vk.zig`. It requires Vulkan 1.3 with
dynamic rendering, synchronization2 and timeline semaphores (the owner's
decision, `docs/roadmap/decisions.md`), picks a physical device by
`StartOptions.power`, reserves everything at start, makes every pipeline
from the committed SPIR-V, and waits only on its own timeline semaphore,
one for the queue, in place of a fence for each frame. It passes
`zui_gpu.expectGpuConforms` with either color, makes every pipeline of
`zui_gpu.pipelines`, and draws every scene of the test card within
tolerance of its approved image, in Debug and ReleaseSafe: largest
differences 2 levels on the RTX 2060 SUPER (NVIDIA) and on lavapipe, 1
on the UHD 630 (anv), none beyond tolerance and no background changed.
The validation layer is not installed here, so its path is compiled but
not run. Slice 2 done: `zui_surfaces` `offscreen`, `wayland` and `x11`.
The instance takes `VK_KHR_surface`, `VK_KHR_wayland_surface`,
`VK_KHR_xlib_surface` (`zui.Surface`'s X11 display is Xlib's) and
`VK_EXT_swapchain_colorspace`, and the device `VK_KHR_swapchain`, each
where offered, still linking libc alone. A window's swapchain draws into
a texture of its own and a present copies it into the window's image,
`rgba8_unorm` as it is or blitted into `bgra8_unorm`, or `rgba16_float`
in extended linear sRGB for scRGB where the window offers it; mailbox
where offered, else FIFO; the image acquired by the first pass that
targets the swapchain and waited for, by a binary semaphore, only by the
submit that copies into it, the present waiting for that submit's; out
of date and surface lost reported at the present; everything reserved at
swapchain creation, nothing per frame. A `conformance` step runs
`zui_gpu.expectGpuConforms` on a window's swapchain and draws every
scene of the test card into a window no one sees, read back from the
window's image before each present: on Wayland, all four tests pass on
the RTX 2060 SUPER (largest difference 2 levels, scRGB drawn exactly),
on lavapipe (2, no scRGB offered) and on the UHD 630 (anv, 1, scRGB
drawn); on X11 (Xwayland), on NVIDIA (2, `bgra8_unorm` blitted, FIFO)
and lavapipe (2); none beyond tolerance and no background changed, in
Debug and ReleaseSafe. On X11 anv's `vkCreateSwapchainKHR` fails with
`error_initialization_failed` under this machine's Xwayland, which
`vkcube` crashes on too, so the backend refuses the window with that
reason. CI does not run `conformance`: it needs a job with Weston or
Xvfb and Mesa's Vulkan drivers. Slice 3 done: on Linux
`zui_gpu_renderer.default_backends` is Vulkan, then OpenGL, then OpenGL
ES (Windows keeps Direct3D 12, other targets OpenGL), so every target of
the native host starts Vulkan here. `zui_gpu.Gpu` takes
`Options.switched_off`, a set of APIs it does not try, each reported
`.switched_off`, and `ZUI_GPU_BACKENDS` names them as a comma-separated
list (`none` still every one, an unknown name logged as a warning). Its
tests: with Vulkan switched off `Default` starts OpenGL, and with
Vulkan, OpenGL and OpenGL ES switched off it draws through the CPU
renderer; the native host's `smoke` logs `vulkan started` on Wayland and
X11 (NVIDIA),
`opengl started, after vulkan switched off by ZUI_GPU_BACKENDS` with
`ZUI_GPU_BACKENDS=vulkan`, and draws through the CPU renderer with all
three switched off, every target passing. The renderer suite now runs on
Vulkan too: its solid material has committed SPIR-V, and a Vulkan window
is presented in `.scrgb_fp16` where the window offers extended linear
sRGB. Largest differences from the CPU reference through the renderer on
Vulkan: on the RTX 2060 SUPER, 2 levels in `.sdr` offscreen and in
Wayland and X11 windows, 0.39 to 1.33 in `.scrgb_fp16` offscreen and in
a Wayland window, the X11 window refusing scRGB; on lavapipe (Wayland),
2 in `.sdr` and 0.39 to 0.66 in `.scrgb_fp16`, its window refusing
scRGB; every scene of the test card within tolerance on NVIDIA. The
second *Done when* is met. What remains: the suite on Windows, which
needs a Win32 surface (`VK_KHR_win32_surface`), and recovery from a lost
device, which is `19-present:04-loss-and-resize`'s. Next, slice 4:
Vulkan on Windows.
