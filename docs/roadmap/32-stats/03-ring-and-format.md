## 32-stats:03-ring-and-format — The ring and its format

`zui_stats` holds a sample's layout, the ring's header, the writer an
application runs and the reader a viewer runs, over memory it is handed.

**Grounding** (at `7c29140`).

- No module holds statistics; the tour's `Perf` keeps 120 samples of
  floats in microseconds, computed as it records
  (`apps/tour/src/perf.zig`), and sorts them to summarize
  (`Perf.summarize`).
- `zui_profile`'s clock (`core/zui_profile/clock.zig`) reads the
  processor's counter and calibrates it against the monotonic clock, and
  is private to `zui_profile`.
- A module imports only its own directory, `zui` and the modules the
  graph in `core/build.zig` names for it (SPEC.md §3.3).

**Plan.**

- `core/zui_stats/zui_stats.zig` and its tests, entered as a module
  everywhere CLAUDE.md's row for a module lists.
- The sample at each level, and the header, as `extern` structs whose
  layout the tests pin; the version in the header, and a reader that
  refuses another version, as `zui_wire` does.
- The writer: one slot per frame, its sample, then its sequence number
  published with release ordering; the head on a cache line of its own;
  a heartbeat, `Control.wakes`, stored once a turn of the loop.
- The reader: reads the newest slots since its last, checks each slot's
  number before and after, discards a slot written while it read, and
  counts gaps as lost.
- The clock, shared with `zui_profile` rather than copied: where it
  lives follows the module graph, and the spec says where.
- Tests: a writer and a reader on two threads with the writer far ahead,
  torn slots detected and counted, the header's version refused, and
  `zig build check` for `wasm32-freestanding`.

**Done when.**

- [ ] a reader on another thread reads every slot the writer finished,
  or counts it lost, and never returns a torn one, under
  `-Dzui-sanitize-thread=true`
- [ ] writing a sample costs no more than the spec's budget, measured by
  a benchmark scenario in `core/bench/`
- [ ] the module compiles for `wasm32-freestanding`

**Waits for** `32-stats:01-stats-in-spec`.

**Spec.** The section on `zui_stats`; §3.3.

**Status.** Not started.
