## 17-draw:16-anchored-shapes — Shapes between elements

A shape anchored to elements rather than to coordinates, for diagrams,
callouts and a tutorial's arrows, resolved by the core at emission.

**Grounding** (at `ed96987`, `VECTOR-RESEARCH-2026-12-02-ed96987.md`
§7).

- **Worth building, in the core.** At emission the core knows every
  element's rectangle after scrolling and floating, and its transform;
  100 routes between element boxes took 0.19 µs. A module reading the
  last frame's rectangles would trail every moving end by a frame.
- **Edges placed by hand today:** `nodeGraph` places its ports from its
  own data (`core/zui_widgets_views/zui_widgets_views.zig:1315`), and
  its test computes a port's rim by hand
  (`core/zui_widgets_views/tests.zig:662`).

**Plan.** An anchor is an element's id, a point on its box (a side and a
fraction along it, a corner or its centre) and an offset, or a point the
element declares; a shape names two or more, a route (straight,
orthogonal or a curve) and an arrowhead, and is declared inside an
element like any path. The core resolves each anchor at emission,
through its element's transform and the declaring element's inverse, and
emits a path; a shape whose anchor is not in the frame is left out and
counted. It is clipped by its declaring element's clip and painted in
its declaring element's stacking context, at its place in it, as the
owner chose on 2026-12-02 (`docs/roadmap/decisions.md`, *Made*).

**Done when.**

- [ ] SPEC.md states anchors, their routes and their stacking context
- [ ] the test card's scene of paths draws shapes between elements that
  follow them across a scroll and a transform, approved from the
  reference
- [ ] the shapes scene of `zig build bench-vector` meets its §20.2
  budget

**Waits for** `17-draw:12-reference-paths`,
`17-draw:08-stacking-contexts`.

**Spec.** §8, §13.2, §13.6.

**Status.** Not started.
