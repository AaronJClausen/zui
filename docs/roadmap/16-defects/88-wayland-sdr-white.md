## 16-defects:88-wayland-sdr-white — The GPU renderer reads the SDR white on Wayland

An scRGB window on Linux is presented with SDR white at scRGB's 1.0,
whatever the monitor's reference white: the GPU renderer reads the SDR
white only on Win32.

**Grounding** (at `998b149f`, found by
`16-defects:86-vulkan-window-validation`).

- `SdrWhite` (`renderers/gpu/src/sdr_white.zig`) reads the monitor's SDR
  white on Win32 and answers 1 everywhere else.
- `renderers/gpu`'s conformance test "a window's swapchain holds the
  frame the present pass copied into it…"
  (`renderers/gpu/src/conformance.zig`) reports "an scRGB window's white
  was presented at 1 times scRGB's 1.0" on Wayland, and passes, since it
  checks only for at least 1.

**Plan.** On Wayland, read the compositor's reference luminance from the
color-management protocol's preferred image description for the window's
surface, where the compositor offers the protocol, and present SDR white
at it; on X11, which has no source for it, keep 1. Then have the
conformance test expect the value read.

**Done when.**

- [ ] on a Wayland compositor that offers color management, an scRGB
  window's white is presented at the compositor's reference white, in
  `zig build conformance` in `renderers/gpu/`
- [ ] without the protocol, and on X11, it stays at 1, tested

**Waits for** nothing; it needs a compositor with the color-management
protocol.

**Spec.** §16.8.

**Status.** Not started. Opened 2026-12-14.
