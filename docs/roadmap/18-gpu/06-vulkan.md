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
- [ ] with Vulkan made to fail, the same binary starts OpenGL, and with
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
not run. Next, slice 2: Wayland and X11 swapchains
(`VK_KHR_wayland_surface`, `VK_KHR_xlib_surface`) with a `conformance`
step; then slice 3, Vulkan first in `renderers/gpu`'s
`default_backends`.
