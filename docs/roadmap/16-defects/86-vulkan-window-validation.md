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

**Status.** Done but for the owner's review. The errors' text now
reaches the test: the Vulkan backend's `copyValidationLog` copies the
layer's messages, under the log's lock, into a buffer the caller holds,
and `expectNoValidationErrors` in `renderers/gpu/` prints them. The two
errors, the same in all three tests, were
`VUID-vkDestroySwapchainKHR-swapchain-01282` and
`VUID-vkDestroySemaphore-semaphore-05149`: a window's swapchain and its
`presentable` semaphore were destroyed (at detach, at a resize's rebuild
and at deinit) while a present still waited on the semaphore, which the
timeline semaphore that `settleWindow` waited for cannot see.
`settleWindow` now also waits for the queue to idle, under the queue's
lock. Measured on NVIDIA GeForce RTX 2060 SUPER with the layer:
`zig build conformance` in `renderers/gpu/` passes 11, skips 1, on
Wayland and with `ZUI_HOST_BACKEND=x11`; `zig build conformance` (4
pass, 1 skip) and `zig build test` (17 pass) in `gpu/vulkan/` pass. The
scRGB white at 1 is not a consequence of the errors, nor a failure:
`SdrWhite` in `renderers/gpu/src/sdr_white.zig` reads the monitor's SDR
white only on Win32 and answers 1 elsewhere, so on Wayland it waits for
a reading of the compositor's reference white (the color-management
protocol's preferred image description), proposed as its own item.
