## 16-defects:01-core-limits — The limits the core does not yet keep

Every limit keeps what fits and never corrupts, as SPEC.md §17.2 says.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-25: Differences the core already knows and has not queued.**
  ARCHITECTURE.md §7 lists two with "not yet queued": past
  `max_render_commands` the emitter drops a `clip_end` whose
  `clip_begin` it kept, so the sweep panics (`core/src/emission.zig`),
  and the tour's Break It caps its load below the limit; a pinch that
  begins on an element with a custom recognizer never zooms, since
  `startZoom` runs only on `pointer_down` and a declined pointer only
  pans (`core/src/context.zig`).

**Plan.** Keep room in the command buffer for the clip ends still open.
Arbitrate a declined pointer for zoom as it is for a pan.

**Done when.**

- [ ] a frame past `max_render_commands` sweeps clean, and the tour's
  Break It no longer caps its load
- [ ] a pinch that starts on an element with a custom recognizer zooms
  once the recognizer declines
- [ ] both rows leave ARCHITECTURE.md §7

**Waits for** nothing.

**Spec.** §11.4, §13.2, §17.2.

**Status.** Done (`00c2c96`, landed with its roadmap status). Past
`max_render_commands`, a frame that dropped commands ends every clip and
transform still open: the last commands kept make way for the ends,
appended in their beginnings' layers, so the sweep stays clean; the walk
itself keeps no count, since one cost `endFrame` up to 2.56%. Break It
loads past the limit. A declined pointer and its partner start a zoom
with all the motion since each press. Instruction counts against
`c2ab306`: every `endFrame` +2 instructions a frame (+0.00% to +0.01%),
every `declare` within ±2 instructions, `read` unchanged. Against
`c2986de`, `bench-compare` in benchmarking mode (100 rounds, 3 layouts)
called no change: every scenario's median within −0.4% to +0.4%, every
interval inside the 2% band.
