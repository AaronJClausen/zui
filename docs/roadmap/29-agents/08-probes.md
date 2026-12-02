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
