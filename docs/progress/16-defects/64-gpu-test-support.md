## 16-defects:64-gpu-test-support — One test window and test support for the GPU backends

The OpenGL and Vulkan harnesses repeat their Wayland and X11 test
window, Direct3D 12 and Vulkan their Win32 one, and three `tests.zig`
their pipeline helpers.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
findings 1 and 10: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's findings 1 and 10.

**Plan.** Item 07 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, as one commit
or more.

**Done when.**

- [x] a test-only module of `gpu/` holds the windows and helpers, and no
  backend keeps a copy
- [x] `zig build test` and `conformance` pass in `gpu/gl/` and
  `gpu/vulkan/`, `check` in `gpu/direct3d/`

**Waits for** `16-defects:63-gpu-contract-checks`.

**Spec.** §16.8.

**Status.** Done. Built in the orchestrated run of 2026-12-13, item 07
of the plan: `gpu/` exports `zui_gpu_test_windows` (the Wayland, X11 and
Win32 test windows, linking libc on Linux alone) and
`zui_gpu_test_support` (the helpers, a module of its own so WebGL 2's
browser suite, built for wasm32-freestanding, can take it), and the
copies in the backends are gone. Measured: `test` and `conformance`
(Wayland and X11) pass in `gpu/gl/` and `gpu/vulkan/`, `check` in
`gpu/direct3d/` natively and for Windows, and an empty cache fetches
nothing in each package. On 2026-12-22, on Windows 11, `zig build test`
(13) and `zig build conformance` (5) in `gpu/direct3d/` pass on an
NVIDIA adapter in Debug, ReleaseSafe and ReleaseFast, and in Debug on
WARP, the largest difference 2 and no pixel beyond tolerance.
`conformance` in `gpu/vulkan/` passes too, all 5 in its Win32 window.
