## 29-agents:10-mcp-and-skill — MCP tools, the skill and the template

An agent reaches all of it as tools, and a new project tells its agent
how.

**Grounding** (at `46e0842`). The template project is a package of its
own (`examples/template/`); `zui-profile`'s JSON report and queries are
written for an agent (`26-profile:05-analyzer`).

**Plan.** `zui-agent mcp`, the protocol's requests as MCP tools, named
in `plugins/zui/`'s manifests; one more skill there, `zui-drive`, with
its guide, that runs, observes and scripts an application; the
template's `agent` step, and a line on it in `scaffold/app/agents.md`.
The other skills and the instructions are
`34-consumers:01-scaffold-and-skills`'s.

**Done when.**

- [ ] the stage's *Done when* passes through the MCP tools alone
- [ ] the template, copied out, is driven by an agent from its own
  instructions with no other reading

**Waits for** `29-agents:06-scripts`.

**Spec.** As `29-agents:02-attach-and-outline`.

**Status.** Not started.
