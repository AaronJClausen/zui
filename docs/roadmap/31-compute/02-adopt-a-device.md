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
