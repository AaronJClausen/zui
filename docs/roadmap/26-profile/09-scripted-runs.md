## 26-profile:09-scripted-runs — Scripted runs

A run can be the same every time: a recorded or written session replayed
through the application, its results compared between builds.

**Grounding** (at `9647de6`). `zui_testing.Recording` records a session
and `Driver.replay` replays a record
(`core/zui_testing/zui_testing.zig:338`, `:364`); the test card makes
its own input (`11-polish:42-scripted-input`). The record's shape and
the wire's version change once in `20-input:02-core-modules-adopt`, so a
session recorded before it would not replay after it.

**Plan.** `zui-profile record` saves a session from a real run;
`zui-profile run --script <session>` replays it in the real host and
renderer at its recorded times, or as fast as frames come, with the
collector on; a script may also be written as a list of steps, in
`29-agents:06-scripts`' format (*One script format* under *Made* in
`docs/roadmap/decisions.md`). Each run is named by its commit, so
`--compare` judges a change by the same session on both.

**Done when.**

- [ ] a recorded session of the tour replays under the profiler to the
  same commands, and two replays compared call nothing
- [ ] a replay on a build with an injected slowdown is called

**Waits for** `26-profile:05-analyzer`,
`20-input:02-core-modules-adopt`.

**Spec.** The profiler's section of §19, §19.6.

**Status.** Not started.
