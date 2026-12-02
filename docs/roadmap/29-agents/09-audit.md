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
