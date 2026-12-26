## 31-compute:05-record-into — Drawing into the program's frame

zui's UI drawn over a game's frame with no swapchain, submission or copy
of its own.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zuiRecordInto` and `zuiImportFence` on Direct3D 12 and
Vulkan; the `target` path's `.recorded` case on the stepped host, a
`Session` calling `recordInto` and `presented` for the program; the
renderer suite's scenes drawn into a test's own image and compared with
the reference.

**To settle first,** with SPEC.md §16.10.6:

- **Which host.** The section ties a recorded window to the stepped
  host. A program that wants zui's native window, its input and its
  frame clock, and draws the frame itself, cannot have both. Planned:
  any host whose loop the program turns, as it already can with a native
  one (`zui_app.zig:1030`).
- **10-bit targets.** The section takes 8-bit and 16-bit-float images
  alone, and an HDR swapchain is often 10-bit. Planned: a 10-bit format
  too, with the encoding it holds said by the program, since zui writes
  encoded values itself.
- **Who owns the image.** On Vulkan an image used on two queue families
  must be released by one and acquired by the other, or made to be
  shared. Nothing in §16.10 says who does which. Planned: the program
  hands over and takes back images its recording queue family owns.

**Done when.**

- [ ] the test card's scenes drawn into a program's image match the
  reference, on both backends, with one submission a frame, the
  program's
- [ ] a native window's frame is recorded into a program's image, with
  zui's input and frame clock, and the program presents it
- [ ] a 10-bit target matches the reference within its precision
- [ ] the image is left in the state and queue family it was found in,
  with no message from Vulkan's validation

**Waits for** `31-compute:02-adopt-a-device`.

**Spec.** §16.8, §19.5.

**Status.** Not started.
