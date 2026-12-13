## 16-defects:78-direct3d-materials — Direct3D 12 draws materials in a window

The feature tour said Direct3D 12 draws a material's fallback, while its
backend test builds material pipelines; nobody checked which a window
shows.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- `gpu/direct3d/src/tests.zig` starts `zui_gpu.Gpu` with
  `pipelines.sheenMaterial(.color)` and expects
  `report.materials_unavailable == 0`.
- `renderers/gpu/README.md` (line 69) draws a material only when the
  frame's colors and output are `Options.material_target`'s, and lowers
  it otherwise.
- The sentence was deleted from the feature tour unproven.

**Plan.** First confirm on Windows: run the tour's material on the GPU
renderer with Direct3D 12 and read `gpuDiagnostics().lowered_materials`.
If it is lowered where it should draw, find why and fix it; either way,
say in `renderers/gpu/README.md` which backends draw materials.

**Done when.**

- [ ] a run on Windows shows whether Direct3D 12 draws the material or
  lowers it
- [ ] `renderers/gpu/README.md` says so

**Waits for** nothing.

**Spec.** §13.

**Status.** Not started. Opened 2026-12-13.
