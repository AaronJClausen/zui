## 30-assist:10-users-own-agent — A user's own agent

An agent of the user's own reaches the application once the user pairs
it, and only through the grants.

**Grounding** (at `46e0842`). `29-agents:10-mcp-and-skill` serves the
protocol as MCP tools.

**Plan.** Pairing: an agent asks to connect, the application shows a
code in the confirmation layer, and the user confirms; local only unless
the application allows more; every request through the grants.

**Done when.**

- [ ] an agent paired with the sample does a task in its grant, and one
  that is not paired, or whose pairing was revoked, reaches nothing

**Waits for** `30-assist:04-plans`, `29-agents:10-mcp-and-skill`.

**Spec.** §19.15.10, §19.14.2.

**Status.** Not started.
