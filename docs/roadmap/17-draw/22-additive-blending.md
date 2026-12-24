## 17-draw:22-additive-blending — Light that adds, on any primitive

A glow or a beam brightens what is beneath it, without a layer.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`)). Premultiplied color with an alpha of
0 adds under the blending zui already has, so it needs no pipeline and
ends no batch.

**Plan.** `plus_lighter` on what a primitive's color is declared with,
carried to its record. Screen and multiply stay on layers.

**Done when.**

- [ ] the reference and every backend add alike, in SDR and extended
  color
- [ ] `counts` within 2%, and mixed blending ends no batch

**Waits for** nothing.

**Spec.** §9.1, §13.1, §13.6.

**Status.** Not started.
