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
