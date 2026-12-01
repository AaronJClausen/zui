# 31-compute: Sharing the GPU with a program's compute

Stage 31 of SPEC.md §21, added at the owner's request of 2026-12-01: zui
as a good tenant on a GPU it shares with a program's own work, such as a
game whose simulations a compute library (the owner's `loom`) places
across every device of the machine. zui draws on a device the program
made, never waits on work that is not its own, says how long its own
work took and how much memory it holds, gives the program each frame's
budget, can draw into the program's frame rather than present its own,
and shows what the program's compute wrote without a copy.

**Done when:** a sample runs a simulation on the program's queues of a
device zui adopted, with zui's UI drawn into the program's frame and a
stream written by a compute kernel, on Direct3D 12 and on Vulkan; the
simulation's queue is never waited on by zui before `zuiStop`; and each
frame's budget reports zui's own CPU and GPU time.

**Status.** In progress: sharing the GPU is in the spec, SPEC.md §16.10
(`31-compute:01-in-spec`); no code is built.

The Direct3D 12 and Vulkan backends (`18-gpu:03-direct3d`,
`18-gpu:06-vulkan`) are not yet written. `31-compute:01-in-spec` goes
ahead of them in the queue, at the owner's request, so they are built to
adopt a device and to wait only on their own fences from the start,
rather than changed to afterwards.

## Items

| Item | Status |
|---|---|
| `31-compute:01-in-spec` Sharing the GPU, in the spec | done |
| `31-compute:02-adopt-a-device` A device the program made | not started |
| `31-compute:03-gpu-timing` zui's GPU time | not started |
| `31-compute:04-frame-budget` Each frame's budget | not started |
| `31-compute:05-record-into` Drawing into the program's frame | not started |
| `31-compute:06-compute-streams` Streams a compute kernel writes | not started |
| `31-compute:07-threads` The threads zui runs on | not started |
| `31-compute:08-adopted-loss` Losing a device zui adopted | not started |
| `31-compute:09-sample` The compute sample | not started |

---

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

- [ ] each backend passes the GPU suite on a device a test made, with
  the features it chose
- [ ] a second queue's job of a second is never waited on while zui
  resizes, presents, and frees textures, on both backends
- [ ] a device missing a feature zui needs is refused, naming it

**Waits for** `31-compute:01-in-spec`, `18-gpu:03-direct3d`,
`18-gpu:06-vulkan`.

**Spec.** §16.8.

**Status.** Not started.

## 31-compute:03-gpu-timing — zui's GPU time

zui says how long its own work took on the GPU.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.
`zui_profile` puts zones on the processor's timestamp counter (SPEC.md
§19.12.3).

**Plan.** Timestamp queries around each execute on Direct3D 12, Vulkan
and OpenGL (`GL_TIMESTAMP`), resolved without blocking, put on the
program's clock with `GetClockCalibration` and
`VK_EXT_calibrated_timestamps`; `zuiTimings`; `zui_profile` shows them
as GPU zones on the same timeline as the CPU's.

**Done when.**

- [ ] each backend reports every execute's time within two frames, never
  blocking
- [ ] timing on costs under 0.5% of a frame's GPU time, and off
  generates no code, shown by instruction counts

**Waits for** `31-compute:02-adopt-a-device`.

**Spec.** §16.8, §19.12.

**Status.** Not started.

## 31-compute:04-frame-budget — Each frame's budget

The program learns, each frame, how much of each device zui left it.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zuiFrameBudget` in `zui_app`, from the frame clock, the
pacing, zui's own CPU time from declaration to submission, and the
newest `zuiTimings`; `FrameClock` gains whether the display's refresh is
variable and its range, from each host.

**Done when.**

- [ ] on the Windows and Linux hosts, a frame's budget is reported each
  frame, with a variable refresh where the display has one

**Waits for** `31-compute:03-gpu-timing`,
`19-present:03-hosts-keep-time`.

**Spec.** §16.3, §19.5.

**Status.** Not started.

## 31-compute:05-record-into — Drawing into the program's frame

zui's UI drawn over a game's frame with no swapchain, submission or copy
of its own.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zuiRecordInto` and `zuiImportFence` on Direct3D 12 and
Vulkan; the `target` path's `.recorded` case on the stepped host, a
`Session` calling `recordInto` and `presented` for the program; the
renderer suite's scenes drawn into a test's own image and compared with
the reference.

**Done when.**

- [ ] the test card's scenes drawn into a program's image match the
  reference, on both backends, with one submission a frame, the
  program's
- [ ] the image is left in the state it was found in

**Waits for** `31-compute:02-adopt-a-device`.

**Spec.** §16.8, §19.5.

**Status.** Not started.

## 31-compute:06-compute-streams — Streams a compute kernel writes

A stream's texture written by a compute kernel and shown with no copy.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** The `storage` use on Direct3D 12 and Vulkan, announced in
`Capabilities`; `zuiImportFence` for an `ID3D12Fence` and a timeline
`VkSemaphore`; `.sync = .this_frame` waiting on the GPU.

**Done when.**

- [ ] a compute kernel on the program's queue writes a stream's texture
  that zui draws with no copy, on both backends
- [ ] with `.this_frame`, a frame shows the kernel's result of the same
  frame, and the CPU never waits

**Waits for** `31-compute:02-adopt-a-device`,
`28-embed:02-shared-textures`.

**Spec.** §16.8, §16.9.

**Status.** Not started.

## 31-compute:07-threads — The threads zui runs on

The program knows which threads zui's work runs on, to keep its own off
them.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zui_app` reports, after each frame, the threads its UI task
and its render task ran on, as the OS names them; a test that runs it on
an `Io` of its own and finds no thread zui started but through it.

**Done when.**

- [ ] the threads are reported, and none is started but through the
  program's `Io`

**Waits for** `31-compute:01-in-spec`, `19-present:02-the-app-loop`.

**Spec.** §15, §19.5.

**Status.** Not started.

## 31-compute:08-adopted-loss — Losing a device zui adopted

A lost device the program made is replaced by the program, and the UI
comes back with its state.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** On `DeviceLost` with an adopted device, `zui_app` stops the
backend, calls `zuiDevice` with `.lost`, holds the UI while it returns
null, and restarts on the device it returns, as
`19-present:04-loss-and-resize` restores a device zui made.

**Done when.**

- [ ] a device removed in a test (`ID3D12Device5::RemoveDevice`, a lost
  Vulkan device in a test layer) is replaced and the UI redrawn with its
  state, on both backends

**Waits for** `31-compute:02-adopt-a-device`,
`19-present:04-loss-and-resize`.

**Spec.** §16.8, §19.5.

**Status.** Not started.

## 31-compute:09-sample — The compute sample

A sample a game would start from: a simulation on the program's queues,
zui drawn into its frame, and both a stream and a source fed by the
simulation.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `examples/samples/compute/`: a device the sample makes, with a
compute queue of its own; a simulation written to a stream's texture and
drawn in a zui element; a result read back on the CPU and published into
a source the UI shows; zui's UI recorded into the sample's frame; the
frame's budget shown. It uses only the public API, as a user would.

**Done when.**

- [ ] the stage's *Done when* holds on Windows and on Linux

**Waits for** `31-compute:04-frame-budget`, `31-compute:05-record-into`,
`31-compute:06-compute-streams`, `31-compute:07-threads`,
`31-compute:08-adopted-loss`, `11-polish:10-samples`.

**Spec.** §16.8, §16.9, §19.5.

**Status.** Not started.
