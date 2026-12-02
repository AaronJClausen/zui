## 29-agents:01-agents-in-spec — Agents in development, in the spec

SPEC.md states `zui_agent`, its protocol, its views, its selectors, its
actions, its time, its scripts, `zui-agent` and what a build contains.

**Grounding** (at `d552051`).

- A frame already says what an agent needs to see: `Frame.semantics()`
  lists each node's role, label, value, bounds, state and actions in
  tree order (`core/src/context.zig:606`, `core/src/semantics.zig:143`);
  `Frame.inspect` gives each element and its configs
  (`core/src/context.zig:662`), `Frame.rectOf` an element's rectangle
  (`:710`), `Frame.sweep` the first invariant broken (`:631`) and
  `Diagnostics` every limit exceeded (`:144`).
- Input by element exists for tests: `zui_testing.Driver` clicks, taps,
  drags, pinches, types, presses keys and requests actions by id, at
  fractions of an element's last rectangle
  (`core/zui_testing/zui_testing.zig:97`, `pointOn` at `:159`), and
  `Recording` with `Driver.replay` replays a session to the same
  commands (`:376`, `:350`). It runs frames itself and is reached only
  from a test.
- `zui_app` gives an application two places an agent can stand:
  `zuiRecord`, after the host's poll and before `beginFrame`
  (`core/zui_app/zui_app.zig:798`), and `zuiObserve`, with each frame
  (`:932`).
- An id keeps its name only with `-Dzui-debug` (`core/src/id.zig:4`),
  and `Id.dynamic` never does (`:33`), so an element made from data is
  named to an agent by its semantics or not at all.
- The text tools an agent can already run are per target: the terminal's
  `--dump --every-screen` fails on text cut short
  (`renderers/terminal/examples/tour.zig:11`), the test card's
  `--script` runs `script.steps` through a host's own input
  (`apps/test_card/src/script.zig:54`), and `zui_testing`'s snapshots
  print a frame's commands (`core/zui_testing/snapshot.zig:213`).
- `zui_draw.CpuRenderer` draws any frame with no GPU, the same on every
  machine (`draw/src/cpu_renderer.zig:26`), so a picture needs no
  display.
- The record changes shape once more, in `20-input:01-contract`; an
  agent's events must be told apart from the host's there, since
  `30-assist` refuses an agent's input on what only a person may answer.

**Plan.** Write SPEC.md §19's section for `zui_agent` and `zui-agent`:

- **What a build contains.** `-Dzui-agent`, on by default in Debug and
  off in release modes, where none of the module is compiled; with it,
  ids keep their names as with `-Dzui-debug`. At run time nothing
  listens until the run asks (`--agent stdio`, `--agent unix:<path>` or
  `ZUI_AGENT`). A release build reaches agents only through
  `30-assist`'s gate, never this channel.
- **The protocol.** JSON lines, versioned, over stdio or a socket; a
  request of many steps answered once; the MCP tools a thin layer over
  it, so scripts and CI never need MCP.
- **The views,** from cheapest: `outline` (the semantics, indented, one
  line a node), `layout` (elements, rectangles and configs), `commands`
  (the snapshot format) and `picture` (the CPU reference's pixels,
  cropped to an element and scaled); and `describe`, the map an agent
  reads first: the windows, landmarks and headings, the actions on
  offer, the declared features, sources and services.
- **Handles and selectors.** `@n` handles stable for a session while the
  id lives; selectors by role and label, by path (`dialog/button[Save]`)
  and by id name; an ambiguous or missing selector answered with its
  candidates or its nearest matches.
- **Changes.** After every action, the nodes that appeared, went, moved
  or changed, focus, and the frame's new problems.
- **Problems.** `Diagnostics`, a failed sweep, text cut short, fonts
  fallen back, and `zui_design.audit`'s findings, attached to every
  reply that has any.
- **Actions** of four kinds, each reply naming which path it took:
  semantic actions; pointer actions on an element; raw input; and input
  through the host's own path where the host can make it.
- **Time.** `step`, `advance`, `settle` (until no frame is needed and no
  source is pending) and `until` a condition, each with a bound, and
  what was there instead when it runs out.
- **Scripts.** The line format, which `26-profile:09-scripted-runs` also
  reads; `zui-agent run`; the exports.
- **Origin.** The second breaking change gives every event its origin:
  the host, the application or an agent (`20-input:01-contract`).

Add `agent/` to §3.2, the build option to §3.4, the stage to
ARCHITECTURE.md §6 and `zui_agent` to the module graph.

**Done when.**

- [x] SPEC.md has the section, with every request, view, selector,
  action and reply, the script format and the build option, each with an
  example
- [x] `20-input:01-contract` carries an event's origin
- [x] SPEC.md §21 and ARCHITECTURE.md §6 list the stage, and
  `roadmap/decisions.md` records what was settled

**Waits for** nothing.

**Spec.** §3.2, §3.4, §19, §21, which this item writes.

**Status.** Done. SPEC.md §19.14 states `zui_agent` and `zui-agent`:
what a build contains (`-Dzui-agent`, on by default in Debug only;
`--agent stdio`, `--agent unix:<path>` and `ZUI_AGENT`; headless runs on
`zui_agent.Host` and `zui_draw.CpuRenderer`); the protocol (JSON Lines,
versioned, a request of many steps answered once, its errors, and MCP
tools over it); the five views; handles and selectors; what changed;
problems; the four kinds of action, with the environment and sources;
time; scripts, with `expect`, `requires` and their three exports; the
origin of events; `zui-agent`'s commands; the later parts (explanations,
what an application offers, the audit, going back); and its limits,
compile errors and costs, each with an example. §3.2, §3.3 and §3.4 name
`agent/`, the module graph's new edges and `-Dzui-agent`; §16.2 and
§16.3 add the optional `zuiReadBack` and `zuiInject`; and §19.12.13's
scripted and guided runs take §19.14.9's format. ARCHITECTURE.md §6's
row for stage 29 says where each part lives, `20-input:01-contract`
carries an event's origin, and `roadmap/decisions.md` records *Open* 3
and 4 as made, with what the section settled. SPEC.md §21 already listed
the stage, and §19.14 keeps to it. Documents only; nothing was measured.
