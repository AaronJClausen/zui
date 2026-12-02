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
