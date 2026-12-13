## 16-defects:63-gpu-contract-checks — One set of contract checks for every GPU backend

Five backends check the contract five ways: OpenGL and the recording
backend index their tables with no capacity check, and only some check a
pipeline's target format or the fence rules.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
finding 1: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's finding 1.

**Plan.** Items 01, 03 to 06 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, in
their order, each a commit.

**Done when.**

- [ ] `gpu/src/validation.zig` holds every check, and no backend keeps
  its own copy or `reserveTable`
- [ ] every backend refuses a pipeline drawn into a target of another
  format, and every backend with fences their order (the owner's
  decision of 2026-12-13)
- [ ] `zig build test` passes in `gpu/`, `gpu/gl/`, `gpu/vulkan/` and
  `gpu/webgl/`, and `conformance` in `gpu/gl/` and `gpu/vulkan/`;
  `gpu/direct3d/` on Windows
- [ ] each backend's execute costs what the baseline of plan item 01
  measured, but for the two new compares

**Waits for** nothing.

**Spec.** §16.8.

**Status.** Built in the orchestrated run of 2026-12-13, items 01 and 03
to 06 of the plan: `zui_gpu.validation` holds every check, as
`<rule>Violation` functions returning a reason each backend's
`violation` prints, and `Table(resource, Entry)`, through which every
create goes (OpenGL's buffers and the recording backend's creates no
longer index past their tables); every backend refuses a pipeline drawn
into a target of another format (`targetFormatViolation`, item 04's
review renaming the plan's `targetFormatMatches`), and the recording
backend, OpenGL, Vulkan and Direct3D 12 fences out of order
(`fenceOrderViolation`). A reviewer new to the pilot found a backend
still reads as its own flow and a check is found in one read; in the
owner's experiment, two agents given one task were both correct, the new
layout giving the check one home for about 9% more tokens. Measured:
`zig build test` in `gpu/`, `gpu/gl/` (25 and 2 tests), `gpu/vulkan/`
(16 and 1) and `gpu/webgl/`, `conformance` in `gpu/gl/` (6) and
`gpu/vulkan/` (4, 1 skipped) under Wayland and X11, and `hosts/web`'s
`test-gpu`, all pass. Baseline (item 01, ReleaseFast, Callgrind on each
package's `zig build test`, collecting inside `zuiExecute`): zui's own
instructions there rose from 13,057 to 22,744 on OpenGL and from 19,516
to 24,207 on Vulkan, the difference the new fence bookkeeping (a few
instructions per pass) and the target-format compare (about 2 per draw);
the symbols grew from 4,282 to 9,908 and from 6,746 to 18,638 bytes, the
panics' formatting inlined. Waiting on Windows: `zig build test` and
`conformance` in `gpu/direct3d/`, also with
`ZUI_DIRECT3D12_ADAPTER=warp`; and on the nightly full matrix for the
release modes.
