## 16-defects:86-vulkan-window-validation — The GPU renderer's Vulkan windows pass the validation layer

With the Khronos validation layer installed, the GPU renderer's
conformance fails three window tests on Vulkan, each with "the debug
layer reported 2 errors" and no text of the errors.

**Grounding** (at `e9467fb3`, from the run of 2026-12-14 that installed
the layer for `16-defects:56-validation-log-race`; reproduced on NVIDIA
GeForce RTX 2060 SUPER, Wayland).

- `zig build conformance` in `renderers/gpu/` fails "the renderer's
  pixels presented to a window are the CPU reference's…"
  (`renderers/gpu/src/conformance.zig:427`), "a second window is
  attached, drawn and detached…" (`:542`) and "a window's swapchain
  holds the frame the present pass copied into it…" (`:596`). The same
  three fail at `e9467fb3`, before that run: the errors were there, and
  the layer, not installed before, hid them.
- The last also reports "an scRGB window's white was presented at 1
  times scRGB's 1.0", which may be its own defect or a consequence of
  the errors.
- `expectNoValidationErrors`
  (`renderers/gpu/src/backend_under_test.zig:50`) prints
  `failureMessage()`, which is empty here: the backend moves its
  validation log into the message only when a call fails
  (`moveValidationLogIntoMessage` in `gpu/vulkan/src/vulkan.zig`), so
  the errors' text is lost.
- `zig build conformance` in `gpu/vulkan/`, offscreen and in a window,
  passes with the layer; the errors come from what the GPU renderer does
  with the backend's windows (attach, resize, detach, the present pass,
  scRGB).

**Plan.** First make the errors readable: keep the validation log's text
where `expectNoValidationErrors` prints it, and read which VUIDs fire in
each test. Then fix each at its cause in `gpu/vulkan/` or
`renderers/gpu/`, and decide whether the scRGB white is a separate
defect; if it is, open it as its own item.

**Done when.**

- [ ] a validation error in a conformance test prints the layer's
  message
- [ ] `zig build conformance` in `renderers/gpu/` passes on Vulkan with
  the validation layer installed, on Wayland and with
  `ZUI_HOST_BACKEND=x11`
- [ ] the scRGB white is presented at the monitor's SDR white, or its
  own item says why not

**Waits for** nothing; it needs the Khronos validation layer.

**Spec.** §16.8.

**Status.** Not started. Opened 2026-12-14.
