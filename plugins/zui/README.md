# zui for agents

What a coding agent needs to build an application with zui: guides, and
skills that say when to read which. They are for agents outside this
repository; work on zui itself follows [CLAUDE.md](../../CLAUDE.md).

| Path | Holds |
|---|---|
| [guides/](guides/) | the knowledge, in Markdown any agent or person reads; part of the package, so an app's `zig build guides` finds the ones of its own zui |
| `skills/` | six skills in the [Agent Skills](https://agentskills.io) format: `zui`, `zui-design-app`, `zui-see`, `zui-polish`, `zui-live-data`, `zui-component` |
| `plugin.json` | the plugin for agents that read [Agent Plugins](https://agent-plugins.org), Codex and Cursor among them |
| `.claude-plugin/plugin.json` | the same plugin for Claude Code |

An app made by `zig build new` needs none of this installed: its
`AGENTS.md` points its agent at the guides.

## Install the skills

| Agent | Command |
|---|---|
| Claude Code | `claude plugin install zui --marketplace AaronJClausen/zui` |
| Codex | `codex plugin marketplace add AaronJClausen/zui`, then install `zui` from `/plugins` |
| any other | `gh skill install AaronJClausen/zui --all --agent <agent>`, or `npx skills add AaronJClausen/zui` |

## Keeping them true

Every `zig` example in the guides is code of
[the template](../../examples/template/), copied as it stands. The
template's `test` step fails when one no longer is, when a skill's
frontmatter or a manifest is malformed, or when something here would be
loaded by an agent working on zui.
