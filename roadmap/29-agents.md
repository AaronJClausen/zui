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
| `29-agents:01-agents-in-spec` Agents in development, in the spec | done |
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

---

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
`20-input:02-core-and-modules-adopt`.

**Spec.** The section `29-agents:01-agents-in-spec` writes.

**Status.** Not started.

## 29-agents:03-changes-and-problems — What changed, the other views, and problems

Every reply says what the action changed, the other views are there when
the outline does not answer, and problems arrive without being asked.

**Grounding** (at `46e0842`). `zui_wire` already writes a frame as a
delta from the one before (`core/zui_wire/zui_wire.zig:1`); the snapshot
format (`core/zui_testing/snapshot.zig:18`); `zui_design.audit`
(`core/zui_design/audit.zig:173`).

**Plan.** The semantic difference of two frames, by id: appeared, gone,
moved, changed, focus; the `layout`, `commands` and `picture` views; the
problems footer.

**Done when.**

- [ ] closing the test card's dialog is reported as the dialog and its
  nodes gone and focus moved, in fewer bytes than the outline after it
- [ ] `picture` of one region is the CPU reference's pixels of that
  region alone
- [ ] a label cut short, a layer overflow and a contrast failure each
  appear in the next reply's problems, and a frame with none adds no
  bytes

**Waits for** `29-agents:02-attach-and-outline`.

**Spec.** As `29-agents:02-attach-and-outline`.

**Status.** Not started.

## 29-agents:04-time — Steps, settling and waiting on a condition

An agent never sleeps: it steps frames, advances the clock, settles, or
waits for a condition, each with a bound.

**Grounding** (at `46e0842`). A record carries its instant, and
`nextFrame` says when the next frame is needed (SPEC.md §6.6); the web
host steps the tour on an `Io` of its own
(`hosts/web/src/stepped_io.zig`). `zui_app`'s loop changes in
`19-present:02-the-app-loop`.

**Plan.** In an attached run the clock is the agent's: `step`,
`advance <duration>`, `settle` and `until <condition>`, each bounded,
answered with what changed and, when the bound runs out, with what was
there instead. A run with its window may keep the wall clock, and says
so.

**Done when.**

- [ ] a tween on the tour finishes under `advance` in as many frames as
  it would at 60 Hz, with no wall-clock time passing
- [ ] `settle` after a source's delivery returns once the frame that
  shows it is drawn
- [ ] an `until` that never holds returns at its bound with the nearest
  match

**Waits for** `29-agents:02-attach-and-outline`,
`19-present:02-the-app-loop`.

**Spec.** As `29-agents:02-attach-and-outline`, §6.6.

**Status.** Not started.

## 29-agents:05-every-input — Every input, the environment and sources

An agent uses every input a person has, changes what the host would
report, and sets a source's state.

**Grounding** (at `46e0842`). `Driver`'s pointer, gesture, key and text
input (`core/zui_testing/zui_testing.zig:172` to `:336`);
`frameDelivering` sets any source's state (`:130`); the test card's
`ScriptDriver` hands input to a host's own path
(`apps/test_card/src/root.zig:58`).

**Plan.** Pointer actions on an element at fractions of it; raw pointer,
wheel, keys, text, composition, drops; touch, pen and gamepads as
`21-windowing` brings them to hosts; the environment (size, scale, zoom,
light or dark, contrast, reduced motion, locale, direction); a source's
state by name; and the host's own path where a host can make input, said
in the reply.

**Done when.**

- [ ] the test card's script (`apps/test_card/src/script.zig:54`) runs
  as a script of these actions on the headless run and through a native
  host's own path
- [ ] the tour, switched to dark, high contrast and a pseudo-locale by
  the agent, reports its problems in each
- [ ] a source set to a failure shows its failure state on the next
  frame

**Waits for** `29-agents:04-time`, `20-input:04-hosts-adopt`.

**Spec.** As `29-agents:02-attach-and-outline`, §7.

**Status.** Not started.

## 29-agents:06-scripts — Scripts, and a session exported

Whatever an agent did can be run again with no decision left in it.

**Grounding** (at `46e0842`). `Recording` keeps a session's records
(`core/zui_testing/zui_testing.zig:376`); `zui_wire` writes them
(`core/zui_wire/zui_wire.zig:1`); the test card's script is data
(`apps/test_card/src/script.zig:54`); `26-profile:09-scripted-runs`
replays a session under the profiler.

**Plan.** The script format: one step a line, actions, waits and
expectations (a node, a value, no problems, a snapshot of a region);
`zui-agent run <script>`, which prints a pass or the failing step with
what changed instead; every attached session recorded; exports as a
script, as a `zui_testing` test on `Driver`, and as a wire recording.

**Done when.**

- [ ] a session on the tour exported three ways replays the same: the
  script passes, the test passes, and the recording replays to the same
  commands
- [ ] a widget changed to ignore its press fails the script at that step

**Waits for** `29-agents:03-changes-and-problems`,
`29-agents:05-every-input`.

**Spec.** As `29-agents:02-attach-and-outline`, §19.4.

**Status.** Not started.

## 29-agents:07-explanations — Why a press missed, and why a size

An agent asks why, and is answered from what the frame decided.

**Grounding** (at `46e0842`). Hit regions and their order are the core's
(SPEC.md §13.4); a gesture's arbitration is the core's (§11.4); layout's
passes size each element (§8.2). None of them keeps why it decided, and
the open question of an element asked about that has no hit region
(`roadmap/decisions.md`, *Open* 1) is one case of it.

**Plan.** `explain hit <selector>`: what lies at its center and above
it, whether it is disabled, clipped, outside the window, not
interactive, or lost its press to a gesture; `explain size <selector>`:
its rule on each axis, its content's size, what its parent gave and what
grew or shrank it. Kept by the core only in builds with the agent,
measured with it off.

**Done when.**

- [ ] a button under a floating panel that captures, a disabled one and
  one clipped by its scroller are each explained as such
- [ ] a text cut short is explained by its parent's fixed width
- [ ] the instruction counts of a build without the agent do not change

**Waits for** `29-agents:03-changes-and-problems`.

**Spec.** As `29-agents:02-attach-and-outline`, §8, §11, §13.4.

**Status.** Not started.

## 29-agents:08-probes — What an application offers an agent

An application names state an agent may read, and commands and marks an
agent may use, with no UI for them.

**Grounding** (at `46e0842`). `zui_reflect` builds editors from a
struct's fields at comptime (`core/zui_reflect/zui_reflect.zig:70`);
`zui_app` finds an application's optional declarations by name and
checks each one's type (`core/zui_app/zui_app.zig:1160`).

**Plan.** An optional `zuiAgent` declaration: named state, read through
`zui_reflect`'s view of its fields; named commands with typed parameters
("seed the fixtures", "reset"); marks the application records.
`describe` lists them; a wrong declaration is a compile error with its
message. `30-assist`'s actions are declared the same way.

**Done when.**

- [ ] the tour offers its port's state and a reset, an agent reads the
  state, resets and finds the first screen again
- [ ] a probe of an unsupported type is a compile error pinned by a case

**Waits for** `29-agents:02-attach-and-outline`.

**Spec.** As `29-agents:02-attach-and-outline`, §19.3, §19.5.

**Status.** Not started.

## 29-agents:09-audit — The audit, with shrunk scripts

`zui-agent audit` visits the states an application reaches and reports
each defect with the shortest script that shows it.

**Grounding** (at `46e0842`). `zui_design.audit` checks a frame's
contrast, target sizes, text cut short and overlapping controls
(`core/zui_design/audit.zig:173`); `Frame.sweep` checks invariants
(`core/src/context.zig:631`); a replay is exact, so a session can be
shortened and run again.

**Plan.** A breadth-first walk over the semantic actions of each state,
bounded in states and frames, in each environment asked for (sizes,
zoom, light, dark, contrast, the pseudo-locale, right to left); at each
state: problems, sweeps, focus that reaches every control by Tab and is
not trapped, controls with no semantics, a frame that never stops asking
for the next, a replay that differs, an allocation after `init`; each
finding shrunk by removing steps while it still shows, and written as a
script. Random input under the same checks.

**Done when.**

- [ ] the test card's injected defects are each found with a script of
  at most the steps that reach them
- [ ] the tour's audit, in its default environment, runs within ten
  minutes and its findings are triaged into items or fixed

**Waits for** `29-agents:06-scripts`.

**Spec.** As `29-agents:02-attach-and-outline`, §18.4, §20.1.

**Status.** Not started.

## 29-agents:10-mcp-and-skill — MCP tools, the skill and the template

An agent reaches all of it as tools, and a new project tells its agent
how.

**Grounding** (at `46e0842`). The template project is a package of its
own (`examples/template/`); `zui-profile`'s JSON report and queries are
written for an agent (`26-profile:05-analyzer`).

**Plan.** `zui-agent mcp`, the protocol's requests as MCP tools; a
Claude Code skill in the repository that runs, observes and scripts an
application; the template's own agent instructions and its `agent` step.

**Done when.**

- [ ] the stage's *Done when* passes through the MCP tools alone
- [ ] the template, copied out, is driven by an agent from its own
  instructions with no other reading

**Waits for** `29-agents:06-scripts`.

**Spec.** As `29-agents:02-attach-and-outline`.

**Status.** Not started.

## 29-agents:11-the-web — Agents on the web host

An agent uses an application running in a browser as it does a native
one.

**Grounding** (at `46e0842`). The web host runs an application in a
worker and writes the page's input as records
(`hosts/web/src/record_stream.zig`); its checks already drive the page
from Node (`hosts/web/web/`).

**Plan.** The protocol over a WebSocket from the page, opened only when
the page is served for development; `zui-agent attach ws://…`.

**Done when.**

- [ ] the stage's *Done when* passes against the tour in headless
  Chromium

**Waits for** `29-agents:06-scripts`, `22-web:01-one-way-to-run`.

**Spec.** As `29-agents:02-attach-and-outline`, §19.6.

**Status.** Not started.

## 29-agents:12-time-travel — Going back, branching and bisecting

An agent returns to any frame of a session, looks at it, acts from
there, and finds the frame where something began.

**Grounding** (at `46e0842`). A frame is a pure function of the records
before it (SPEC.md §6.8), and `Driver.replay` replays one
(`core/zui_testing/zui_testing.zig:350`); an application's own state is
not in the records, which is why a replay starts from a fresh
application.

**Plan.** `goto <frame>`, by replaying into a fresh application;
`branch`, a new session from that frame; `bisect <condition>`, the first
frame where it holds; `watch <selector>`, a report whenever its value or
bounds change.

**Done when.**

- [ ] a toast's first frame is found by `bisect` in a session of 600
  frames, and a branch from the frame before it takes another action

**Waits for** `29-agents:06-scripts`.

**Spec.** As `29-agents:02-attach-and-outline`, §6.8.

**Status.** Not started.
