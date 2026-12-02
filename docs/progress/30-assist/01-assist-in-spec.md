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
