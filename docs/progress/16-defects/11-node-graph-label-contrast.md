## 16-defects:11-node-graph-label-contrast — A selected node's port labels pass the contrast audit

**Grounding** (at `56ece10`). In the default design's light scheme, a
`nodeGraph` node that is selected or hovered draws its port labels
(`node_graph_port_label`,
`core/zui_widgets_views/zui_widgets_views.zig:1037`) in
`on_surface_muted`, #53555a, on #e2e5eb: Lc 70.5, below what
`zui_design.audit` asks of that text.
`apps/tour/src/cargo_flow_tests.zig:125` audits Cargo flow with nothing
selected for this reason.

**Plan.** Give the port label a role that holds its contrast on the
selected and hovered node's surface, in every scheme and density.

**Done when.**

- [x] `nodeGraph`'s previews audit clean with a node selected and
  hovered, in every scheme and density
- [x] Cargo flow's audit test selects a crane before auditing

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. The label was styled `.idle` whatever the node's
state, and its `on_surface_muted` held only on the idle surface: on the
focused node's, #e2e5eb in the light scheme, it measured Lc 70.5 (Lc 75
asked), and on the hovered node's, #e7ebf0, Lc 73.8. `graphNode` now
styles the title and the port labels in the node's state, and
`node_graph_port_label` takes `on_surface` while hovered, pressed or
focused, the role the state's surface is audited against. A test in
`core/zui_widgets_views/tests.zig` audits the selected preview with the
selected node hovered, another hovered, and the selected one clicked and
Tab pressed past it, in all four schemes and three densities: 36 audits,
none with a finding; it found both pairs before the change. Cargo flow's
audit, with crane 1 clicked and Tab pressed, finds nothing in light or
dark; it found two labels at Lc 70.5 before. The fluent, libadwaita and
breeze designs of `themes/` still audit clean.
