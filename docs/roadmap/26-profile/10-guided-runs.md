## 26-profile:10-guided-runs — Guided runs

An optional overlay asks the developer to do one thing at a time with
their own devices, and the analysis looks at each of those moments apart
from the rest.

**Grounding** (at `9647de6`). zui draws floating layers above an
application (SPEC.md §8), and the inspector is such an overlay
(`core/zui_debug/zui_debug.zig:470`). Nothing marks a stretch of a run
as a task.

**Plan.** A guide is a list of steps (`"Open the settings panel"`,
`"Scroll the list to its end"`), each with how it ends: a key the
developer presses, a mark the application records, or a time. The
overlay is a small floating layer, its own zones tagged so the analysis
leaves them out, showing the step and its countdown. Each step is a
window of the trace with its start and end marked, analyzed by itself
and against the run's idle stretches, and repeated steps are compared by
their spread. The guide's file is the application's, kept beside its
code.

**Done when.**

- [ ] a guided run of the tour with three steps gives each step's
  findings apart, and the overlay's own cost is reported and left out
- [ ] a step repeated five times reports its spread

**Waits for** `26-profile:07-viewer`, `20-input:04-hosts-adopt`.

**Spec.** The profiler's section of §19, §8.

**Status.** Not started.
