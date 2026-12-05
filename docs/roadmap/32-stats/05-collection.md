## 32-stats:05-collection — Collecting in `zui_app`

`zui_app` writes a sample of each frame into the ring, in builds that
declare statistics, and generates nothing in builds that do not.

**Grounding** (at `7c29140`).

- `zui_app` runs every phase in `frameWindow`
  (`core/zui_app/zui_app.zig:1155`) and submits in `submit` (`:1436`),
  on a render task when it has one; it decides each window's frame in
  `isDue` (`:1078`).
- It already chooses code at compile time from what the application,
  host and renderer declare (`@hasDecl(App, "zuiObserve")`,
  `ServicesOf`).
- `zui_profile.frameTimes()` gives the calling thread's last frame's
  zone times when the profiler is on, and `zui_debug.ZoneTimer` when it
  is in the tracer chain (`core/zui_debug/zui_debug.zig:32`).
- The tour reads the renderer's `submitMicroseconds`, `glyphOverflows`
  and `layer_overflows` by name (`apps/tour/src/root.zig:242`).

**Plan.**

- The `-Dzui-stats` option through every package on core, passed as
  CLAUDE.md's *Packages and the build* requires.
- In `zui_app`, behind a constant known at compile time: the clock read
  at each phase's edge, the submit's ticks stored from the thread that
  submits by a relaxed atomic, and one sample written after each frame
  with its reason, its next frame, its counts, its `Diagnostics` and, at
  `detailed`, its zones and the renderer's `zuiStats`.
- The renderer's `zuiStats` in the renderers that count, replacing the
  names the tour reads.
- `zui_app.Options` for the clock and the ring's length.
- A window's samples carry its id, for an application with many.

**Done when.**

- [ ] `zig build counts -- --compare` shows identical instruction counts
  with statistics off
- [ ] the tour's frame time with statistics on, by `bench-compare` in
  benchmarking mode, is within the spec's budget
- [ ] a test reads the ring of a `zui_testing` run and finds every
  frame's sample, reason and diagnostics
- [ ] the tour, idle, wakes no more often with statistics on than off,
  by `--measure-idle`

**Waits for** `32-stats:03-ring-and-format`,
`32-stats:04-shared-memory`.

**Spec.** The section on `zui_stats`; §19.5.

**Status.** Not started.
