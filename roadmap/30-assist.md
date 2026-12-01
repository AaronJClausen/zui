# 30-assist: Agents for an application's users

Stage 30 of SPEC.md §21, added at the owner's request of 2026-11-29: an
API through which an application released on zui lets its users bring
their own agent to do tasks in it, and offers actions of its own that an
agent does for them. It stands on `29-agents`'s protocol, views and
scripts, behind a gate that a person controls:

- **Nothing without a grant.** An application declares what an agent may
  see and do; the user grants some of it, for once, for a session, or
  until revoked; what is not granted is not seen and not done.
- **A plan, once approved, is a script.** An agent that wants to act
  outside its grant, or an action that changes anything, builds a plan:
  its steps, each with what must hold before it, shown to the user. On
  approval it runs exactly as shown, and a step whose precondition no
  longer holds stops the plan there and asks. Nothing in an approved
  plan can change after the user saw it.
- **A person always comes first.** Confirmations are drawn where an
  agent can neither see nor act; while an agent works the user sees that
  it does, can pause or stop it at any moment, and takes over by simply
  using the application.
- **Every run can be undone, for days.** Agent work is journaled: a run
  is undone whole, or the user takes back any piece of the state from
  before it while keeping the rest, for a retention the application sets
  and the user sees. What cannot be undone says so and is asked for
  every time.

zui ships no model and makes no request to a network itself: a user's
agent attaches from outside, and an application that offers actions
supplies its model through a contract.

**Done when:** a sample application, with a recording model in place of
a real one, shows each of these: the user pairs an agent of their own,
grants it one area, and it does a task there while an element the
application marked private never appears in its views and an input on
anything outside its grant is refused; a built-in action drafts a plan,
the user approves it, and it runs to the same commands as the plan
shown, while the same plan, after the data under one step changes, stops
at that step; the user pauses a run by the stop key, by touching the
application and from the indicator; an irreversible step asks for its
own confirmation, which no input of the agent's can give; and seven
simulated days later the user takes one item back from before a run and
keeps the run's other changes.

**Status.** In progress: `30-assist:01-assist-in-spec` is done, and
SPEC.md §19.15 states the stage; `30-assist:08-models` is done, and
`core/zui_assist/` holds the model contract; the rest wait for stage 29
and the second breaking change.

## Items

| Item | Status |
|---|---|
| `30-assist:01-assist-in-spec` Agents for users, in the spec | done |
| `30-assist:02-grants` What an agent may see and do, and the user's grants | not started |
| `30-assist:03-a-person-first` Confirmations an agent cannot reach, and interrupts | not started |
| `30-assist:04-plans` Plans, approved and run as scripts | not started |
| `30-assist:05-journal` The journal: undoing a run and taking a piece back | done, but for the grant half of its third fact, with `30-assist:02-grants` |
| `30-assist:06-retention` Keeping the journal for days | not started |
| `30-assist:07-history` The user's history of agent work | not started |
| `30-assist:08-models` The model contract | done |
| `30-assist:09-actions` Actions an application offers | not started |
| `30-assist:10-bring-your-own-agent` A user's own agent | not started |
| `30-assist:11-sample` The sample | not started |

How the pieces divide:

- **`zui_assist`,** a module on the public API in `core/zui_assist/`, on
  `zui_agent` in the module graph: grants, plans, the journal, the
  history and the model contract. An application that does not declare
  it compiles none of it; one that does carries it in release builds,
  where `zui_agent` is reached only through it.
- **The core** keeps an agent's input apart from a person's by each
  event's origin, which `20-input:01-contract` gives the record, and
  draws what only a person answers in a layer an agent's views leave
  out.
- **Hosts** keep the journal through a storage service and tell the user
  an agent is working where the system can (a tray, a badge).
- **The application** says what is private, what each action does and
  how its state is taken back.

What it does not cover: a platform's accessibility API is open to any
assistive technology the user runs, and must stay so; an agent that
drives the application through it is the platform's, and `zui_assist`
neither gates nor journals it.

---

## 30-assist:01-assist-in-spec — Agents for users, in the spec

SPEC.md states grants, plans, confirmations and interrupts, the journal
and its retention, the model contract and actions, and what each costs.

**Grounding** (at `5f2a5c6`).

- The only channel into a running application today that is not its
  host's input is the Windows host's accessibility bridge, through which
  a client in another process toggles, sets, expands, selects, scrolls
  and invokes any control, with no grant
  (`hosts/native/windows/accessibility.zig:906`).
- An event does not say where it came from: a host's events and the
  application's own, appended in `zuiRecord`, are one list
  (`core/zui_app/zui_app.zig:798`).
- zui never holds an application's state: an element's state is the
  application's, declared each frame (SPEC.md §12 holds only what zui
  keeps for an id). `zui_reflect` reads a struct's fields at comptime
  (`core/zui_reflect/zui_reflect.zig:70`), which covers state made of
  plain data and not handles, pointers or what lies outside the process.
- The host's services are the clipboard, notifications, file dialogs,
  opening URLs and menus (`core/src/services.zig:12`); none keeps data
  between runs.
- Floating layers draw above an application, as the inspector's panel
  does (`core/zui_debug/zui_debug.zig:480`).

**Plan.** Write SPEC.md §19's section for `zui_assist`:

- **Exposure and grants.** `Semantics.agent` (`hidden`, `read`, `act`),
  inherited by the elements inside, with text fields that hide their
  text `hidden` by default; areas the application names; the grants a
  user gives (an area, an action, read or act) and how long each lasts.
  An agent's views leave out what it is not granted, and an input
  outside its grant is refused and reported to it.
- **Plans.** A plan is a script of `29-agents`'s format whose every step
  names its target by id and by role and label, and carries what must
  hold before it; it is shown to the user with its effects in words and
  its reversibility, sealed by a hash the approval binds; it runs
  through the same path as a script, and halts on any precondition that
  fails, an input of the user's, or a step outside the approval.
  Re-planning needs a new approval.
- **A person first.** Confirmations and the indicator in the layer
  agents do not see, taking input of the host's origin alone; the stop
  key; the user's own input pausing a run.
- **The journal contract.** An application declares its state's domains,
  each taken and restored by `zui_reflect` for plain data or by the
  domain's own `zuiSnapshot` and `zuiRestore`, and the items within a
  domain by key, so a single item can be taken back. Each action
  declares that it is reversible (restored from the journal),
  compensable (it names its inverse), or irreversible (sending, paying,
  deleting outside the application), which is never inside a grant and
  is asked for on every run.
- **Retention.** Days, set by the application and shown to the user;
  kept by the host's storage within a size fixed at `init`; the oldest
  run dropped first, and a run that would not fit told to the user
  before it starts (SPEC.md §17.2).
- **Models.** The model contract: a conversation, the tools the agent is
  granted, and its answers as text or tool calls, streamed; any provider
  an application chooses; a recording model for tests.
- **Actions.** Named, with typed parameters, declared as
  `29-agents:08-probes`'s are: scripted, a plan the developer wrote, or
  drafted by the model and approved by the user.
- **What an agent reads is data.** Text an agent reads from the
  application never widens a grant or approves a plan; only the user's
  input does.

Add the stage to ARCHITECTURE.md §6 and `zui_assist` to the module
graph; `20-input:01-contract` carries the origin of an event.

**Done when.**

- [x] SPEC.md has the section, with every API, the plan's format and the
  journal's, and an example of each
- [x] the threats are listed with what stops each: an agent approving
  its own plan, text in the application asking for more, a plan changed
  after it was shown, input sent to a confirmation, a run that cannot be
  undone
- [x] SPEC.md §21 and ARCHITECTURE.md §6 list the stage, and
  `roadmap/decisions.md` records what was settled

**Waits for** `29-agents:01-agents-in-spec`.

**Spec.** §19, §21, which this item writes.

**Status.** Done. SPEC.md §19.15 states `zui_assist`: what a build
contains, and that a release build reaches an agent only by its grants;
exposure by node, inherited, with areas and concealed text; grants and
their lengths, the views they filter and the input they refuse, with the
errors; person-only subtrees in the core, the layer of pages, the
indicator, the stop key and pausing; plans, their format, seal, page,
approval, run and halts; actions of three kinds and their effects; the
journal contract, runs, undoing and taking back; retention, the storage
service, the journal's format and the history; the model contract and
the recording model; pairing a user's own agent; what an agent reads
being data; fifteen threats with what stops each; and its limits,
compile errors and costs, each with an example. §3.3 names
`zui_assist`'s edges in the module graph; §19.14 gains the `#=<hash>`
selector and a plan's `plan` and `says` lines; §16.3 lists the planned
`zuiStorage` and `zuiActivity` services; §13.5 the two fields of
`Semantics`; §1 a non-goal, a model or a request to a network.
ARCHITECTURE.md §6's row for stage 30 says where each part lives,
`20-input:01-contract` carries the semantics' new fields beside the
origin, and `roadmap/decisions.md` records the retention as made, with
what the section settled. SPEC.md §21 already listed the stage. No build
option was needed. Documents only; nothing was measured.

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
`29-agents:03-changes-and-problems`,
`20-input:02-core-and-modules-adopt`.

**Spec.** §19.15.1 to §19.15.3, §13.5.

**Status.** Not started.

## 30-assist:03-a-person-first — Confirmations an agent cannot reach, and interrupts

What only a person may answer is out of an agent's reach, and a person
can stop an agent at any moment.

**Grounding** (at `46e0842`). Floating layers and their hit regions
(SPEC.md §8.4, §13.4).

**Plan.** The confirmation layer: drawn above the application, left out
of every view an agent has, and taking input only of the host's origin;
an indicator while an agent works, with pause and stop; the stop key;
any input of the user's pausing the run until the user resumes it.

**Done when.**

- [ ] every input an agent can send, at every position, leaves a
  confirmation unanswered
- [ ] a run is paused by each of the stop key, the indicator and a click
  of the user's, within one frame

**Waits for** `30-assist:02-grants`.

**Spec.** §19.15.4, §8.4, §16.3's `zuiActivity`.

**Status.** Not started.

## 30-assist:04-plans — Plans, approved and run as scripts

A plan the user approved runs exactly as it was shown, or stops.

**Grounding** (at `46e0842`). `29-agents:06-scripts` runs a script with
no decision left in it; a replay is exact (SPEC.md §6.8).

**Plan.** A plan built from steps and preconditions; its page in the
confirmation layer, each step in words with its reversibility; the hash
the approval binds; the run, halting as the spec says, and its outcome
written to the journal.

**Done when.**

- [ ] a plan approved and run produces the same commands as its script
  run headlessly
- [ ] a plan changed by one byte after it was shown is refused
- [ ] a precondition that no longer holds halts the plan at its step and
  offers to undo the steps before it

**Waits for** `30-assist:03-a-person-first`, `29-agents:06-scripts`.

**Spec.** §19.15.5, §19.14.9.

**Status.** Not started.

## 30-assist:05-journal — The journal: undoing a run and taking a piece back

A run is undone whole, or any piece of the state from before it is taken
back alone.

**Grounding** (at `d2cd78e`). `zui_reflect` is the inspector: it reads a
struct's fields at comptime to draw editors through `zui_widgets`
(`core/zui_reflect/zui_reflect.zig:70`), and writes no bytes. `zui_wire`
writes a value by position (`core/zui_wire/zui_wire.zig:688`), so a run
taken by an earlier build would not restore into a type whose fields
changed. Neither takes a domain by name.

**Plan.** The journal contract's check, with its compile errors; plain
data written as a schema once and positional values, restored by name; a
domain's state taken before a run's first step that changes it, and
after its last; undoing a run; taking back one domain or one item by
key; compensating actions run in reverse; all in memory fixed at `init`.

**Done when.**

- [x] a run that changed three items is undone whole, and in another
  session only one of them is taken back while the others keep the run's
  values
- [x] a domain of a pointer without `zuiSnapshot` is a compile error
  pinned by a case
- [ ] an irreversible action is never part of a grant, and its step asks
  on every run

**Waits for** `30-assist:01-assist-in-spec`.

**Spec.** §19.15.7, §19.15.8's format, §19.15.13, §19.15.14.

**Status.** Done but for the grant half of its third fact, which
`30-assist:02-grants` checks. `zui_assist.Journal(App, config)` in
`core/zui_assist/journal.zig`, the contract's check and the snapshot
pair in `snapshot.zig`, and plain data in `plain_data.zig`, which
`zui_assist` writes itself, by the owner's decision of 2026-12-01: its
schema once at the head of a domain's whole part, then values without
names, fixed-width and little-endian, read back through tables resolved
by name once and checked whole before any value is read, so a type that
gained and lost fields restores what it still has and reports the rest.
A run is kept in §19.15.8's format, which this item settled: a `DOMB`
and a `DOMA` section per domain, a `STEP` section per step carrying a
compensated step's inverse and parameters, `RUN` with whether the run
can be undone and what it ran, `BACK` after `END`. `zui_assist`'s tests
went from 26 to 47, in shard 1 and on `x86-linux`: the three-items run
undone whole, and in another session, a second `Journal` opening the
same bytes storage would keep, one item taken back while the others keep
the run's values; added and removed rows; a domain of its own pair taken
back by key; a plain domain of one item; an item changed since the run,
listed with its three values and taken back only when confirmed; an item
taken back once not taken back again, across a reopening; inverses
called newest first, before the domains, once; irreversible steps
listed, never undone, and `needsConfirmation` true for them on every
run; the taking back journaled as the person's run and undone in turn;
steps past `max_run_steps` and a domain past `run_bytes` kept and
reported; a run of an earlier build's type. 14 compile-error cases
`assist_journal_*`, `assist_run_bytes`, `assist_max_run_steps`,
`assist_max_run_items` and `assist_max_schema_entries`. Left for others:
no runner calls `touch` and `recordStep` (`30-assist:04-plans`,
`30-assist:09-actions`, which also make inverses actions instead of the
`Compensator` the caller hands `takeBack`); the journal's capacities are
`JournalConfig`'s until `Config` exists (`30-assist:02-grants`), which
also checks that an irreversible action is never part of a grant; the
messages of §19.15.14 that need areas or actions come with
`30-assist:02-grants` and `30-assist:09-actions`; storage,
`30-assist:06-retention`; the history, `30-assist:07-history`.

## 30-assist:06-retention — Keeping the journal for days

The journal outlives the run that made it, for the retention the
application sets.

**Grounding** (at `46e0842`). No host service keeps data between runs
(`core/src/services.zig:12`).

**Plan.** A storage service: a file in the application's data directory
on native hosts, IndexedDB on the web; the journal written there by run,
expired by the retention, and bounded as the spec says.

**Done when.**

- [ ] a run journaled, the application closed and opened again with the
  clock seven days on, is taken back; at the retention's end it is gone
  and the history says so
- [ ] a journal at its size drops its oldest run and reports it

**Waits for** `30-assist:05-journal`.

**Spec.** §19.15.8, §16.3's `zuiStorage`.

**Status.** Not started.

## 30-assist:07-history — The user's history of agent work

The user sees every run and what it changed, and takes back what they
pick.

**Grounding** (at `46e0842`). `zui_widgets_data` holds the table, the
tree and the property grid (ARCHITECTURE.md §6).

**Plan.** A component listing runs, each with its plan, its steps, what
it changed by domain and item, and buttons to undo it or take back what
the user picks; open from the indicator.

**Done when.**

- [ ] the sample's history shows each run's changes and takes back what
  is picked, and passes `zui_design.audit` in every design

**Waits for** `30-assist:06-retention`.

**Spec.** §19.15.8's history, §19.2.1.

**Status.** Not started.

## 30-assist:08-models — The model contract

An application supplies the model its actions use, from any provider.

**Grounding** (at `46e0842`). Outside data reaches a frame only through
sources (SPEC.md §14), so a model's answer arrives as one.

**Plan.** The contract, checked as every contract is (SPEC.md §16.1),
each message pinned by a compile-error case; a recording model that
answers from a file; the conversation and its tools from the grant.

**Done when.**

- [x] the recording model passes the contract's conformance suite, and a
  model answering out of its tools is refused

**Waits for** `30-assist:01-assist-in-spec`.

**Spec.** §19.15.9, §14, §16.1.

**Status.** Done. `core/zui_assist/`, the `zui_assist` module, naming
only `zui` (and `zui_testing` in its tests), tested in shard 1 of the
unit tests, 26 tests: the vocabulary of §19.15.9 and
`conversation.hash()`, the first 32 bits of SHA-256 over an encoding
SPEC.md §19.15.9 now states, changing with each part it covers and not
with the turn; `Answers(answer_bytes)`, the source a model's
`AnswerSink` publishes into, which passes
`zui_testing.expectSourceConforms` over 1,000 pieces and keeps a text
past `answer_bytes` up to what fits, cut between characters, ending the
turn `.cut_short` and reporting the refusal; `ToolCallChecker`, the
check of a tool call, with a JSON Schema validator for `type`,
`properties`, `required`, `additionalProperties`, `items` and `enum`,
which refuses every call of a schema using any other keyword;
`DraftBudget`, counting `max_model_turns` and `max_refused_calls` for
the runner of an action; `RecordingModel`, which takes its recording's
bytes at `init` and fails, as the spec words it, on a recording made for
another conversation, and whose `writeTurn` writes the lines it reads;
and `testing.expectModelConforms`, which `RecordingModel` passes from
`core/zui_assist/testdata/conformance.jsonl` and fails with
`AnsweredOutsideTools` on a recording that calls a tool outside the
conversation. `zui.checkModel` in `core/src/contracts.zig` checks the
contract, and nine compile-error cases pin its messages and the ranges
of `answer_bytes`, `max_model_turns` and `max_refused_calls`
(`core/tests/compile_errors/assist_*.zig`). `zig build check` compiles
`core/zui_assist/instantiate.zig`, so CI's check for
`wasm32-freestanding` covers the module. Recording a real model with
`ZUI_ASSIST_RECORD` set waits for `30-assist:09-actions`, whose runner
is what runs a model.

## 30-assist:09-actions — Actions an application offers

A developer offers tasks an agent does for the user, each run as a plan
the user approves.

**Grounding** (at `46e0842`). The application's declarations, as
`29-agents:08-probes` adds them.

**Plan.** Scripted actions, plans of the developer's, run on the user's
approval; drafted actions, a prompt and a model making a plan, then the
same approval.

**Done when.**

- [ ] the sample offers one of each, and each runs only after its plan
  is approved

**Waits for** `30-assist:04-plans`, `30-assist:08-models`,
`29-agents:08-probes`.

**Spec.** §19.15.6, §19.14.13.

**Status.** Not started.

## 30-assist:10-bring-your-own-agent — A user's own agent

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

## 30-assist:11-sample — The sample

One application shows every case of the stage.

**Grounding** (at `46e0842`). Samples are built and tested from
`examples/build.zig` (`11-polish:10-samples`).

**Plan.** A sample, `examples/samples/assist/`, with the stage's every
case, its headless test on the recording model and its script.

**Done when.**

- [ ] the stage's *Done when*

**Waits for** `30-assist:07-history`, `30-assist:09-actions`,
`30-assist:10-bring-your-own-agent`, `11-polish:10-samples`.

**Spec.** §19.15, all of it.

**Status.** Not started.
