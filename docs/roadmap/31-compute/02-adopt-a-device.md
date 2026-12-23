## 31-compute:02-adopt-a-device — A device the program made

Direct3D 12 and Vulkan start on a device the program made, and wait only
on their own work.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `AdoptedDevice` on both backends: Direct3D 12 makes its own
direct queue on the program's `ID3D12Device`; Vulkan takes the queue the
program reserved, with a lock the program shares where the family has
one queue. Every wait in either backend is on one of zui's fences. Queue
priority through `D3D12_COMMAND_QUEUE_PRIORITY_HIGH` and
`VK_EXT_global_priority`, a refusal reported. The memory budget,
`device_memory_bytes`, and the OS's budget through
`QueryVideoMemoryInfo` and `VK_EXT_memory_budget`. `zuiSurfaceAdapter`
on the Windows and Linux hosts, by LUID and by `deviceUUID`. The
conformance check of a second queue never waited on, on both backends.

**Done when.**

- [x] each backend passes the GPU suite on a device a test made, with
  the features it chose
- [x] a second queue's job of a second is never waited on while zui
  resizes, presents, and frees textures, on both backends
- [x] a device missing a feature zui needs is refused, naming it

**Waits for** `31-compute:01-in-spec`, `18-gpu:03-direct3d`,
`18-gpu:06-vulkan`.

**Spec.** §16.8.

**Status.** Built, and checked on Windows on an NVIDIA RTX 2060 SUPER,
and on Linux on Wayland; on X11 a resize waits for the program's other
queue.

- **Adoption.** `zui.AdoptedDevice`, `RendererSetup.device` and
  `zui_gpu.StartOptions.adopt`; `zui_tenancy = .initOne(.adopt)` on
  Direct3D 12, Vulkan and `Recording`. A test makes a device of its own
  on each API and runs the GPU suite on it, on a window. A Direct3D 12
  device below feature level 11_0 and a Vulkan device without the
  version, a feature or `VK_KHR_swapchain` are refused by name, and a
  Vulkan queue that cannot present is `CannotPresent`.
- **Waits.** `vkQueueWaitIdle` is gone: a present is followed by an
  empty submit that signals zui's semaphore, which a resize waits for. A
  full list of retired objects waits for the oldest alone. A second
  queue copying for 1.5 s is never waited for on either backend, each
  call's quickest round within a 60 Hz frame. NVIDIA's Windows driver
  itself emptied every queue of an adopted Vulkan device at a mailbox
  swapchain's resize or a present to a hidden window (1.4 s measured),
  so there the backend presents with FIFO, whose resizes took 2 to 14 ms
  while the job ran.
- **Not on WARP.** Once a swapchain has presented, WARP's
  `ResizeBuffers` waits for every queue of the device: 1.4 to 2.1 s
  beside the 1.5 s job in calls to DXGI alone, without zui, on 1, 2 and
  20 logical cores, where the GPU took 1.4 ms. So Direct3D 12's second
  queue is checked on hardware adapters alone, and not by CI, whose
  runner has only WARP; the rest of the suite runs on a program's WARP
  device there.
- **Priority and memory.** Direct3D 12 gives the high priority. NVIDIA's
  Vulkan driver refuses it here (`VK_ERROR_NOT_PERMITTED`), which costs
  the start 5 ms, and the queue is then normal.
- **Changed from the plan.** Textures and buffers take their memory when
  made, not at the start, so the budget bounds both and SPEC.md §16.10.3
  says so. `zuiDeviceReport` is a new call, by which a backend tells
  `Gpu` what is missing and what it holds. The Linux host has no
  `zuiSurfaceAdapter`: a `deviceUUID` needs a Vulkan instance.
- **Left to others.** `timing` comes with `31-compute:03-gpu-timing`;
  `zui_app`'s `zuiDevice` and its notice of the system's budget with
  `31-compute:08-adopted-loss`.
- **On Linux,** on the same card with NVIDIA's 620.73 driver under
  Hyprland: `timeout 600 zig build test` in `gpu/vulkan/` passes with
  `VK_LAYER_KHRONOS_validation` installed, once the loader's report of
  the high priority the driver refuses an unprivileged process is
  forgotten with the refused attempt, and `conformance` passes on
  Wayland. On X11, through Xwayland, a resize of the swapchain on a
  program's device waits for its other queue, 1.2 to 1.3 s, with mailbox
  and with fifo alike, which remains:
  `ZUI_HOST_BACKEND=x11 timeout 600 zig build conformance -Dtest-filter="program's"`
  in `gpu/vulkan/`.
