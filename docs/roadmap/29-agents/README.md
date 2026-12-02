# 29-agents: Agents in development

Stage 29 of SPEC.md §21, added at the owner's request of 2026-11-29: a
default way for a coding agent to run, see, drive, debug and check an
application built on zui as easily as a person uses it. Its feedback is
made for an agent, so that each answer costs the agent as little as it
can: the cheapest view that answers the question, what changed rather
than everything, and problems said without being asked. Whatever an
agent finds out by exploring becomes a script it can run again without
deciding anything. Stage 30, `30-assist`, builds the platform an
application's own users reach on top of it.

**Done when:** an agent with no display attaches to the tour through
`zui-agent`'s MCP tools alone, opens a screen, fills and submits a form
by role and label, waits for its result without sleeping, and reads what
changed in fewer bytes than the screen's whole outline; it exports the
session as a script and as a `zui_testing` test, and both pass;
`zui-agent audit` of the test card finds an injected defect, a button
that ignores its press and a label cut short, each with a shrunk script
that reproduces it; and a build in a release mode contains none of it.

**Status.** In progress: the spec is written
(`29-agents:01-agents-in-spec`); the rest is not started.

## Items

| Item | Status |
|---|---|
| `29-agents:02-attach-and-outline` Attaching, the outline and semantic actions | not started |
| `29-agents:03-changes-and-problems` What changed, the other views, and problems | not started |
| `29-agents:04-time` Steps, settling and waiting on a condition | not started |
| `29-agents:05-every-input` Every input, the environment and sources | not started |
| `29-agents:06-scripts` Scripts, and a session exported | not started |
| `29-agents:07-explanations` Why a press missed, and why a size | not started |
| `29-agents:08-probes` What an application offers an agent | not started |
| `29-agents:09-audit` The audit, with shrunk scripts | not started |
| `29-agents:10-mcp-and-skill` MCP tools, the skill and the template | not started |
| `29-agents:11-the-web` Agents on the web host | not started |
| `29-agents:12-time-travel` Going back, branching and bisecting | not started |

How the pieces divide:

- **`zui_agent`,** a module on the public API in `core/zui_agent/`, is
  the side inside the application: the protocol, the views of a frame,
  selectors and handles, actions, time and the recording of a session.
  It reads each frame (`Frame.semantics`, `Frame.inspect`,
  `Diagnostics`), adds its events to the record after the host's as
  `zuiRecord` does, and keeps every record through the relay. It builds
  its input as `zui_testing.Driver` does and checks a frame as
  `zui_design.audit` does, so the module graph gives it both.
- **`zui_app`** attaches it when the build has it and the run asks for
  it, so an application written for `zui_app` needs no code to be used
  by an agent.
- **`zui-agent`,** a native program in `agent/`, a package of its own as
  `profile/` is, starts an application with or without a window, or
  attaches to one running; runs and exports scripts; audits; and serves
  the protocol as MCP tools.

The protocol, in short. A request names a view or an action and gets one
reply; a request may carry many steps and gets one reply for all of
them. Every reply ends with the problems the frame has, and says nothing
of them when it has none.

```text
> outline @12
@12 dialog "Save changes?"
  @13 label "You have 3 unsaved vessels"
  @14 button "Save" focused [invoke focus]
  @15 button "Discard" [invoke focus]
> invoke @14; settle
invoke @14 (semantic): @12 dialog "Save changes?" gone, with 4 nodes; @31 status "Saved" appeared; focus @14 to @9 list_box "Vessels"
settled after 18 frames, 300 ms
```
