## 29-agents:04-time — Steps, settling and waiting on a condition

An agent never sleeps: it steps frames, advances the clock, settles, or
waits for a condition, each with a bound.

**Grounding** (at `46e0842`). A record carries its instant, and
`nextFrame` says when the next frame is needed (SPEC.md §6.6); the web
host steps the tour on an `Io` of its own
(`hosts/web/src/stepped_io.zig`). `zui_app`'s loop changes in
`19-present:02-the-app-loop`.

**Plan.** In an attached run the clock is the agent's: `step`,
`advance <duration>`, `settle` and `until <condition>`, each bounded,
answered with what changed and, when the bound runs out, with what was
there instead. A run with its window may keep the wall clock, and says
so.

**Done when.**

- [ ] a tween on the tour finishes under `advance` in as many frames as
  it would at 60 Hz, with no wall-clock time passing
- [ ] `settle` after a source's delivery returns once the frame that
  shows it is drawn
- [ ] an `until` that never holds returns at its bound with the nearest
  match

**Waits for** `29-agents:02-attach-and-outline`,
`19-present:02-the-app-loop`.

**Spec.** As `29-agents:02-attach-and-outline`, §6.6.

**Status.** Not started.
