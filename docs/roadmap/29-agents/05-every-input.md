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
