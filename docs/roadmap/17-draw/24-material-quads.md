## 17-draw:24-material-quads — Thousands of quads of one material

An application draws thousands of beams or particles without a GPU
device of its own.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`)). One instanced draw of additive
quads, as part of a whole page at 2560×1600 on the RTX 2060 SUPER: 4,000
in 1.4 ms, and 16,000 in 3.0 ms, or 1.5 ms in a layer at half size.

**Plan.** `ui.quads(items, .{ .material, .blend })`: each a rectangle, a
turn and 8 numbers for the material, one instanced draw, with a limit
and a place in the record and the wire. No free triangles, vertex
formats or index buffers.

**Done when.**

- [ ] quads are drawn by the reference and every backend, and past the
  limit what fits is kept and reported
- [ ] the capability test's two backdrops, its glass card and its grain
  are drawn by zui on the GPU with no `.cpu` stream, in under 2 ms of
  GPU time at 2560×1600 on the RTX 2060 SUPER, the 16,000 beams in a
  layer at half size

**Waits for** `17-draw:22-additive-blending`,
`17-draw:23-sampling-materials`.

**Spec.** §10, §13.1, §13.6, §17.

**Status.** Not started.
