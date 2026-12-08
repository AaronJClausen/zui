## 33-adaptive:02-device-facts — Device facts and the idiom

Each host reports what it knows of the device, and an application knows
how it is expected to behave.

**Grounding** (at `cd746798`).

- No host reports pointing, insets or a device today;
  `20-input:04-hosts-adopt` brings those SPEC.md §7.2 already lists.
- The web cannot always tell: iPadOS Safari presents itself as a Mac.

**Plan.** The facts of `33-adaptive:01-adaptive-in-spec` from the native
hosts, the web and the terminal; the device as a guess that only sets
defaults; the idiom resolved from them, from the idioms the build
includes and from the user's choice, offered as a setting beside the
others (`zui_design.settings`). The idiom changes only on a deliberate
event.

**Done when.**

- [ ] each host's conformance suite checks every fact it can report
- [ ] a recorded session that resizes a window from 2000 to 300 units,
  zooms it to 400% and taps it once keeps its idiom throughout
- [ ] a build with one idiom holds no code for choosing one, shown by
  its instruction counts
- [ ] the user's override is kept over every fact

**Waits for** `33-adaptive:01-adaptive-in-spec`,
`20-input:04-hosts-adopt`.

**Spec.** §7.2, §16.3, §18.10; the section on `zui_adaptive`.

**Status.** Not started.
