## 30-assist:02-grants — What an agent may see and do, and the user's grants

An agent sees and does only what the application exposes and the user
grants.

**Grounding** (at `46e0842`). Semantics carry each node's role, label,
value and actions (`core/src/semantics.zig:143`), and an element's flags
add the actions it takes (SPEC.md §13.5).

**Plan.** `Semantics.agent` and named areas; the grant table and its
lengths; views filtered by it and inputs refused outside it, before the
core sees them; an agent's input given the agent's origin.

**Done when.**

- [ ] an element marked `hidden` and everything inside it are absent
  from every view, the picture included, which draws them covered
- [ ] an input outside a grant is refused and reported, and the frame
  after it is the frame without it
- [ ] an application without `zui_assist` has the same instruction
  counts as before
- [ ] an irreversible action is never part of a grant, which
  `30-assist:05-journal` left to this item

**Waits for** `30-assist:01-assist-in-spec`,
`29-agents:03-changes-and-problems`, `20-input:02-core-modules-adopt`.

**Spec.** §19.15.1 to §19.15.3, §13.5.

**Status.** Not started.
