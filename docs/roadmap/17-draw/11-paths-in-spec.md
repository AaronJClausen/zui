## 17-draw:11-paths-in-spec — Paths and their mathematics, in the spec

SPEC.md defines what `17-draw:10-vector-research` recommends: the path
commands, the `segment` and `fill` primitives and the frame's edge
table, the coverage of each, the API, the limits and the budgets.

**Grounding** (at `ed96987`, `VECTOR-RESEARCH-2026-12-02-ed96987.md`).

- **The technique** (§8 of the report): strokes as joined segments,
  flattened by the scene builder within a quarter of a device pixel by
  Wang's formula; fills as winding in the shader over bands 8 pixels
  wide; an outline unchanged between frames accumulated into the glyph
  atlas. Measured on this machine: the chart's 31,984 segments built in
  88 µs and drawn by the GPU in 0.082 ms; the sparklines' areas in bands
  in 0.140 ms, against 1.31 ms unbanded.
- **What the spec says today.** §13.6.2 has four kinds, `rectangle`,
  `glyph`, `image` and `shadow` (`SPEC.md:2451`); §13.6.1 says nothing
  is tessellated or multisampled (`SPEC.md:2426`), which the
  recommendation keeps. §19.2.2 has the views draw lines in boxes.
- **What the owner chose** on 2026-12-02 (`docs/roadmap/decisions.md`,
  *Made*): mitre and bevel joins as well as round, each segment's band
  clipped at its join's bisector, a mitre past its limit drawn as a
  bevel; butt, round and square caps; NURBS taken, split at their knots
  into rational cubics; a shape between elements painted in its
  declaring element's stacking context.

**Plan.** As `17-draw:01-primitives-in-spec` did for rectangles:

1. The commands (§13.1, §13.3): `path`, holding where its points, verbs
   and, for a trail, its widths and colors start in the frame's columns,
   its stroke (width or widths, colors, joins and a mitre limit, caps,
   dashes) or fill (rule, color); its lowering into rectangles for a
   renderer that declares no path.
2. The primitives and the edge table (§13.6.2): `segment` and `fill`,
   their fields and offsets, what the builder guarantees of each; the
   edges, 24 bytes each, beside clips and transforms.
3. The coverage of each as code (§13.6.4): the flattening and its
   tolerance; a segment's distance, its neighbours' and `edgeCoverage`;
   a mitre's and a bevel's clip at the bisector; a band's winding by
   non-zero and even-odd; the touched pixels of each.
4. The declaration (§10): `ui.path` with a slice, `ui.beginPath` and its
   builder, arcs as conics, NURBS split at their knots into rational
   cubics, `.hit = .stroke(reach)`; a path as content of an element, in
   its units.
5. The limits (§4, §17.2): `Limits.max_path_points` and the verbs beside
   it, `zui_draw.Capacities.edges`, and a path that does not fit left
   out whole and counted.
6. The budgets of the report's §8, proposed in §20.2 for the owner.

**Done when.**

- [ ] SPEC.md states each, with the owner's choices of 2026-12-02, and
  the owner has approved the budgets
- [ ] every new public API is exercised in `core/tests/instantiate.zig`,
  and each configuration mistake's message pinned by a compile-error
  case, as stubs where the code is not yet written

**Waits for** `17-draw:10-vector-research`.

**Spec.** §4, §10, §13.1, §13.3, §13.6, §17.2, §20.2, §22.

**Status.** Not started.
