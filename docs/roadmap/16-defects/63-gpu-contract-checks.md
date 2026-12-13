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

**Status.** Not started. Opened 2026-12-13.
