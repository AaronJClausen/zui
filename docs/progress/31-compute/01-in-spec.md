## 31-compute:01-in-spec — Sharing the GPU, in the spec

SPEC.md states what zui does on a GPU it shares, before the backends
that must do it are written.

**Grounding** (at `d2cd78e`).

- `zui_gpu.StartOptions` (`gpu/src/contract.zig:37`) holds capacities, a
  power preference, validation and the first surface; a backend's
  `zuiStart` finds an adapter and makes its own device (SPEC.md §16.8).
  Nothing lets the program hand it a device, so a program that needs
  features, extensions or queues of its own on the drawing GPU cannot
  share the device with zui: Vulkan and Direct3D 12 fix them when a
  device is made.
- `zuiNativeDevice` (SPEC.md §16.8, §16.9.7) lends zui's device to a
  producer, the other way round, with only the queues and features zui
  chose.
- `zui.RendererSetup` and `zui.RendererPreferences`
  (`core/src/surface.zig:259`, `:271`) carry an allocator, an `Io`, the
  first surface, a power preference and validation; `zui_app` passes
  `Options.renderer_preferences` (SPEC.md §19.5).
- No backend times its work on the GPU; `zui.FrameClock` (SPEC.md §16.3)
  says when a frame is expected on screen and the display's refresh, but
  not whether the refresh is variable or whether `zui_app` paces below
  it.
- A content stream's texture is drawn into or uploaded to (SPEC.md
  §16.9.4); `TextureDescription.uses` has no storage use, so a compute
  kernel cannot write one.
- `zui_app` submits on a render task it starts with the program's `Io`
  (`core/zui_app/zui_app.zig:870`), so the program's `Io` already
  decides where it runs.

**Plan.** Write, in SPEC.md §16.8, §16.9 and §19.5:

- **Adopting a device.** `zui.AdoptedDevice`, the API's device and, on
  Vulkan, the queue reserved for zui, given in `RendererSetup` and
  passed to `zui_gpu.StartOptions.adopt`. `zuiStart` checks it has what
  zui needs (`FeatureMissing`, naming the feature in
  `zui_gpu.Diagnostics`), never destroys it, submits only to its own
  queue, and returns `CannotPresent` when the adapter cannot present to
  the surface. A host's `zuiSurfaceAdapter(window)` names the adapter
  that drives a window's display. A backend that cannot adopt declares
  `zui_adopt = false`, and asking it to is a compile error.
- **No wait on a whole device.** No backend waits for a device or a
  queue to empty outside `zuiStop`; a swapchain recreated or a resource
  freed waits only on zui's own fences. A conformance check runs a
  second queue's long job beside zui's resizes, presents and stops.
- **Queue priority and memory.** `StartOptions.queue_priority` and
  `memory_budget_bytes`; `Capabilities.device_memory_bytes`, what zui
  reserved; the OS's budget read and reported when it falls below it.
- **zui's GPU time.** `StartOptions.timing`, and `zuiTimings`, each
  execute's begin, end and busy time on the program's clock, a frame or
  two late, never blocking; nothing generated when it is off.
- **Each frame's budget.** `zui_app`'s optional
  `zuiFrameBudget(app, budget)`, with when the frame is expected on
  screen, the refresh and whether it is variable, whether `zui_app`
  paces below the display, the last time the drawing GPU may finish, and
  zui's own CPU and GPU time.
- **Drawing into the program's frame.**
  `zuiRecordInto(target, commands, passes)`: zui's passes recorded into
  the program's command list, onto its image, left in the state zui
  found it; the program submits, presents and says when, and its fence
  value tells zui when its resources are free.
- **Streams a compute kernel writes.** A `storage` use of a texture
  where the API has one; `zuiImportFence` for a ring finished on the
  program's own fence; a stream's `.sync = .this_frame`, a wait on the
  GPU for a fence value the producer names, never on the CPU.
- **Threads.** zui starts no thread but through the program's `Io`;
  `zui_app` reports the threads its UI and render tasks ran on.
- **Losing an adopted device.** zui never recreates a device it did not
  make: `zui_app` asks the program for another through
  `zuiDeviceLost(app) ?AdoptedDevice`, and holds the UI until it is
  given one.

Add to the Plans of `18-gpu:03-direct3d` and `18-gpu:06-vulkan` what
they must build for it, and to `19-present:04-loss-and-resize` the
adopted device's loss.

**Done when.**

- [x] SPEC.md states each of the above, with the compile-error message
  of each mistake
- [x] the Plans of the backends and of `19-present:04-loss-and-resize`
  say what they build for it

**Waits for** `18-gpu:01-contract`, `19-present:01-contract`.

**Spec.** §16.3, §16.8, §16.9, §19.5; the section on sharing the GPU,
written by this item.

**Status.** Done. SPEC.md §16.10 states sharing the GPU: what a backend
does as a tenant, declared in `zui_tenancy` as `.adopt`, `.timing`,
`.record_into` and `.compute_streams`, and nothing without it; a device
the program made, `zui.AdoptedDevice`, given in `RendererSetup.device`
and `StartOptions.adopt`, checked for what zui needs, never destroyed,
with one queue zui's and, on Vulkan, the program's
`vkGetInstanceProcAddr` and lock, and `zuiSurfaceAdapter` naming the
adapter that drives a window (§16.10.1); every backend waiting only on
its own work, checked by a second queue in `expectGpuConforms`
(§16.10.2); its queue's priority, its memory budget and the system's
(§16.10.3); zui's GPU time on the program's clock, `zuiTimings` and the
renderer's `zuiGpuTimes` (§16.10.4); `zui_app.FrameBudget` through
`zuiFrameBudget`, with `FrameClock.refresh_range_ns` (§16.10.5);
`zuiRecordInto` onto the program's image in its command list, the
`target` path's `.recorded` case run by a `Session` (§16.10.6); a
storage use, `zuiImportFence` and a stream's `.this_frame` sync, waited
for on the GPU and only for work already submitted (§16.10.7); zui's
tasks only through the program's `Io`, and `Session.threads()`
(§16.10.8); a lost adopted device replaced by the program through the
same `zuiDevice` that gave it (§16.10.9); and each mistake's
compile-error message (§16.10.10). §15.1, §16.2, §16.3, §16.4, §16.8,
§16.9 and §19.5 follow. Where the plan above differed, the spec's is
kept: one call, `zuiDevice` with a reason, both starts and replaces a
device, in place of `zuiDeviceLost`; what a backend does is one set,
`zui_tenancy`, as `zui_sharing` is, in place of `zui_adopt`; and a
window the program presents is the existing `target` path's, not a new
one. The Plans of `18-gpu:03-direct3d`, `18-gpu:06-vulkan` and
`19-present:04-loss-and-resize` say what they build for it. The
compile-error cases land with the checks, in
`31-compute:02-adopt-a-device` to `31-compute:08-adopted-loss`, as
`28-embed:01-embedding-in-spec`'s did. Markdown only; no code changed.
