## 31-compute:03-gpu-timing — zui's GPU time

zui says how long its own work took on the GPU.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.
`zui_profile` puts zones on the processor's timestamp counter (SPEC.md
§19.12.3).

**Plan.** Timestamp queries around each execute on Direct3D 12, Vulkan
and OpenGL (`GL_TIMESTAMP`), resolved without blocking, put on the
program's clock with `GetClockCalibration` and
`VK_EXT_calibrated_timestamps`; `zuiTimings`; `zui_profile` shows them
as GPU zones on the same timeline as the CPU's.

**Done when.**

- [ ] each backend reports every execute's time within two frames, never
  blocking
- [ ] timing on costs under 0.5% of a frame's GPU time, and off
  generates no code, shown by instruction counts

**Waits for** `31-compute:02-adopt-a-device`.

**Spec.** §16.8, §19.12.

**Status.** Not started.
