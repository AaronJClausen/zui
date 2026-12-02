## 16-defects:15-node-graph-focus-ring-on-an-edge — A node's focus ring stands out from a selected edge beneath it

**Grounding** (at `f5d18fd`). In `nodeGraph`'s selected preview, in the
default design's light scheme, clicking an unselected node (node 0) and
pressing Tab focuses node 1, whose focus ring, #2a71d6, is drawn over
the selected edge's accent, #2269cd: 1.12:1, which `zui_design.audit`
reports. Found by `16-defects:11-node-graph-label-contrast`, whose test
clicks the node already selected to avoid it
(`core/zui_widgets_views/tests.zig`, the node graph's audit test).

**Plan.** Find whether the ring or the edge is at fault: a focus ring
that keeps its contrast against whatever lies under it (an outer halo of
the surface's colour), or a selected edge that does not run beneath a
node's ring. Then audit the case.

**Done when.**

- [x] the node graph's audit test clicks an unselected node and tabs to
  the next, and audits clean in every scheme and density

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. The edge was at fault, not the ring: an edge ran to
its port's centre, which lies on the node's border, so the selected
edge's accent met the focus ring just outside it, where the audit
measures the ring against what lies beneath it. The port's dot is drawn
over the node's border and covers the edge's end, so `nodeGraph` now
runs each edge from the outer rim of its output's dot to the outer rim
of its input's (`outerRimOfPort`), and the graph looks the same with no
edge beneath a node's border. The change stays in `zui_widgets_views`;
the shared focus ring and the design's tokens are unchanged. The node
graph's audit test in `core/zui_widgets_views/tests.zig` now clicks the
unselected node 0 and presses Tab to focus node 1: 36 audits (four
schemes, three densities, three pointers), none with a finding. Before
the change it found the ring, #2a71d6, against the edge's #2269cd at
1.12:1 (3:1 asked) in the light scheme. The edge test now checks that an
edge starts a port's radius beyond its node. The review's scripted
snapshots do not cover the node graph and did not move; Cargo flow's
tests pass.
