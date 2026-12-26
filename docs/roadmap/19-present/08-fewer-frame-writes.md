## 19-present:08-fewer-frame-writes — A frame written once or twice, not three times

A presented frame costs a weak GPU as few full-window writes as it can.

**Grounding** (at `7e3d9207`). The GPU renderer draws a window's scene
into a texture of its own (`targetFor`,
`renderers/gpu/src/renderer.zig`), draws that into the backend's
swapchain image (`recordPresent`), and Vulkan copies that into the
window's (`recordCopyIntoWindow`, `gpu/vulkan/src/vulkan.zig`). So every
pixel is written three times before it is shown. One full-screen draw at
3840×2160 took 1.9 ms on an Intel UHD 630 and 0.17 ms on an RTX 2060
SUPER under Linux, so this is for integrated GPUs and laptops.

**Plan.** First measure what each write costs, by backend and by size,
and say why each is there: the scene is sampled by backdrops, read back
by tests and kept where a frame is not drawn whole; the present pass
turns and encodes it. Then bring the paths that need fewer: draw into
the window's image when nothing reads the scene, or present the scene
without the copy. `19-present:05-damage` lowers the same cost another
way, so decide the two together.

**Done when.**

- [ ] each write's cost is measured on an integrated and a discrete GPU
  and written here, with its reason
- [ ] a frame that needs no scene of its own is written at most twice,
  or this item says why it cannot be
- [ ] the renderer suite passes unchanged

**Waits for** nothing.

**Spec.** §16.4, §16.8.

**Status.** Not started.
