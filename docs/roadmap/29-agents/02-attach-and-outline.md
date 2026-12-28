## 29-agents:02-attach-and-outline — Attaching, the outline and semantic actions

An agent attaches to an application on `zui_app`, reads it and acts on
it by its semantics.

**Grounding** (at `46e0842`). `zui_app`'s `zuiRecord` and `zuiObserve`
(`core/zui_app/zui_app.zig:798`, `:932`); the semantic actions and their
kinds (`core/src/semantics.zig:67`); the CPU renderer
(`draw/src/cpu_renderer.zig:26`).

**Plan.** `core/zui_agent/` with the protocol over stdio and a Unix
socket, the `outline` and `describe` views, handles, selectors and the
semantic actions; `zui_app` attaching it at run time;
`zui-agent start <target>`, which builds a target and runs it with no
window on the CPU renderer, or with its window, and `zui-agent attach`.
The writer of a `layout` line and the search for a selector go in
`zui_testing`, beside `Selector`, unless `35-inspector:06-copy-elements`
has written them there.

**Done when.**

- [ ] `zui-agent start test-card --headless` lists every region of the
  card in `outline` and `describe`, and an `invoke` on its button
  changes the value its region prints
- [ ] the tour, run the same way, is driven by role and label from its
  first screen to another and back
- [ ] a build without `-Dzui-agent` has the same instruction counts as
  before, and a Debug build that is not attached grows less than CI's
  gate

**Waits for** `29-agents:01-agents-in-spec`,
`20-input:02-core-modules-adopt`.

**Spec.** The section `29-agents:01-agents-in-spec` writes.

**Status.** Not started.
