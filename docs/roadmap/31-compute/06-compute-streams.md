## 31-compute:06-compute-streams — Streams a compute kernel writes

A stream's texture written by a compute kernel and shown with no copy.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** The `storage` use on Direct3D 12 and Vulkan, announced in
`Capabilities`; `zuiImportFence` for an `ID3D12Fence` and a timeline
`VkSemaphore`; `.sync = .this_frame` waiting on the GPU.

**To settle first,** with SPEC.md §16.10.7: which queue family owns a
stream's texture at each hand-over, on Vulkan. A compute queue is often
of another family than zui's, and an exclusive image must then be
released and acquired, in both directions, or its contents are
undefined. The section says nothing of it.

**Done when.**

- [ ] a compute kernel on the program's queue writes a stream's texture
  that zui draws with no copy, on both backends
- [ ] the same with the program's compute queue in a family other than
  zui's, with no message from Vulkan's validation
- [ ] with `.this_frame`, a frame shows the kernel's result of the same
  frame, and the CPU never waits

**Waits for** `31-compute:02-adopt-a-device`,
`28-embed:02-shared-textures`.

**Spec.** §16.8, §16.9.

**Status.** Not started.
