## 29-agents:06-scripts — Scripts, and a session exported

Whatever an agent did can be run again with no decision left in it.

**Grounding** (at `46e0842`). `Recording` keeps a session's records
(`core/zui_testing/zui_testing.zig:376`); `zui_wire` writes them
(`core/zui_wire/zui_wire.zig:1`); the test card's script is data
(`apps/test_card/src/script.zig:50`); `26-profile:09-scripted-runs`
replays a session under the profiler.

**Plan.** The script format: one step a line, actions, waits and
expectations (a node, a value, no problems, a snapshot of a region);
`zui-agent run <script>`, which prints a pass or the failing step with
what changed instead; every attached session recorded; exports as a
script, as a `zui_testing` test on `Driver`, and as a wire recording. A
script runs in the real host and GPU renderer as well as headless, and a
step writes the presented frame to a PNG, so a state the CPU renderer
cannot draw (a backdrop blur over a live stream) is captured in one
command; the capability test of 2026-12-16
(`zui-effect-capability-test`, `notes/zui-friction.md`) drove the
compositor with `wtype` and captured with `grim` to see it.

**Done when.**

- [ ] a session on the tour exported three ways replays the same: the
  script passes, the test passes, and the recording replays to the same
  commands
- [ ] a widget changed to ignore its press fails the script at that step
- [ ] a script that focuses a field in a native window writes the
  presented GPU frame to a PNG

**Waits for** `29-agents:03-changes-and-problems`,
`29-agents:05-every-input`.

**Spec.** As `29-agents:02-attach-and-outline`, §19.4.

**Status.** Not started.
