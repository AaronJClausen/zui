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
| `30-assist:02-grants` What an agent may see and do, and the user's grants | not started |
| `30-assist:03-a-person-first` Confirmations an agent cannot reach, and interrupts | not started |
| `30-assist:04-plans` Plans, approved and run as scripts | not started |
| `30-assist:06-retention` Keeping the journal for days | not started |
| `30-assist:07-history` The user's history of agent work | not started |
| `30-assist:09-actions` Actions an application offers | not started |
| `30-assist:10-users-own-agent` A user's own agent | not started |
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
