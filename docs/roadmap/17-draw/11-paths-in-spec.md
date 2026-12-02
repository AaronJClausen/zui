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
- **What a review found** (2026-12-02, the report's §11): a piece nearer
  than its two neighbours is not alone in drawing a pixel where a line
  zig-zags or crosses itself; ties between neighbours break differently
  on each device; the seam of a clipped join is avoidable; one edge's
  coverage draws a stroke narrower than a pixel too heavy; a tapered
  piece is not a capsule of interpolated width; Wang's formula does not
  bound conics or rational cubics; segments fill `Capacities.primitives`
  (65,536, `draw/src/scene_builder.zig:38`) faster at higher scales;
  degenerate and non-finite points are not said; the segment record has
  no byte to spare (`draw/src/primitives.zig`); and the budgets were
  measured with Turbo Boost on, without the builder's lookups and
  without building bands.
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
   their fields and offsets, what the builder guarantees of each; a
   segment's caps, join, mitre limit and "no neighbour" in its header's
   spare bits, since its fields fill 64 bytes; the edges beside clips
   and transforms, padded to 32 bytes, two `RGBA32F` texels, unless
   reading across texels is stated instead.
3. The coverage of each as code (§13.6.4), settling the review's
   findings:
   - the flattening and its tolerance: Wang's formula for polynomial
     Béziers, and a bound of its own for conics and rational cubics;
   - a pixel owned by one piece, by the side of each join's bisector its
     centre is on, computed from the join's three points in one stated
     order, so neighbours never both or neither take it; and the owner
     covering the whole join, round, mitre or bevel, so a clipped join
     has no seam;
   - a piece's coverage as a strip's,
     `edgeCoverage(d − w, n) − edgeCoverage(d + w, n)` for a half width
     w, exact below a pixel's width; a tapered piece by an uneven
     capsule's exact distance;
   - what is not promised: pieces further apart along a line overlap
     where it zig-zags within its reach or crosses itself, and a
     translucent line blends twice there;
   - a band's winding by non-zero and even-odd; the touched pixels of
     each.
4. The declaration (§10): `ui.path` with a slice, `ui.beginPath` and its
   builder, arcs as conics, NURBS split at their knots into rational
   cubics, `.hit = .stroke(reach)`, tested against the previous frame's
   points by the flattening the builder uses, so a stroke is hit where
   it is drawn; a path as content of an element, in its units.
5. The limits (§4, §17.2): `Limits.max_path_points` and the verbs beside
   it, the previous frame's points kept for hit testing,
   `zui_draw.Capacities.edges`, and a path that does not fit left out
   whole and counted; segments' share of `Capacities.primitives`, which
   a curve's pieces fill faster at a higher scale, with the most used at
   any scale in `Diagnostics`; whether memory for paths is reserved by
   an application that declares none; a piece of two equal points
   dropped, and a non-finite point ending its subpath, as a gap in a
   series.
6. The budgets of the report's §8, proposed in §20.2 for the owner as
   provisional: `17-draw:12-reference-paths` confirms or revises them in
   benchmarking mode, through the builder with its lookups and with
   bands built, before they hold.

**Done when.**

- [ ] SPEC.md states each, with the owner's choices of 2026-12-02, and
  the owner has approved the budgets
- [ ] each of the review's findings (the report's §11) is settled in the
  coverage's code, the limits or what is not promised
- [ ] every new public API is exercised in `core/tests/instantiate.zig`,
  and each configuration mistake's message pinned by a compile-error
  case, as stubs where the code is not yet written

**Waits for** `17-draw:10-vector-research`.

**Spec.** §4, §10, §13.1, §13.3, §13.6, §17.2, §20.2, §22.

**Status.** Not started.
