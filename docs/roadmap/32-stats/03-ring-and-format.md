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
- [x] writing a sample costs no more than the spec's budget, measured by
  a benchmark scenario in `core/bench/`
- [x] the module compiles for `wasm32-freestanding`

**Waits for** `32-stats:01-stats-in-spec`.

**Spec.** The section on `zui_stats`; §3.3.

**Status.** Built; waiting on CI for ThreadSanitizer alone, the first
box, which the nightly full matrix runs on Linux, or by hand:
`zig build test-unit-1 -Dzui-sanitize-thread=true -Dtest-filter=zui_stats`
in `core/`, on Linux.

- `zui_clock` holds the clock and `zui_profile` imports it, its trace
  unchanged. It also exports `cpuid`, which `detect` needs and
  `zui_profile` names the processor by.
- `zui_stats` holds the samples, the ring, `Writer`, `Reader` and
  `ZoneTimer`, each layout and enum order pinned by a test, so a new
  `zui.Limit`, `zui.TraceZone`, `zui.OptionalCommand` or
  `zui.CornerShape` fails one until `format_version` is considered.
- On two threads a reader got or counted each of 50,000 samples at each
  level, none torn, in Debug and in ReleaseFast on Windows.
- The heartbeat is `Writer.woke`, which nothing calls yet, as nothing
  outside the module uses it. `-Dzui-stats` is an option of `core/`
  alone: the packages pass it on with `32-stats:05-collection`.
- One sample costs 19 ns at `basic` and 28 ns at `detailed` at the
  fastest, 25 ns and 33 ns at the median, against the 320 ns and 480 ns
  the budget gives a slot
  (`zig build bench -- --scenario "stats samples, basic"`, and
  `detailed`). This is an indication: an i9-10900K on Windows with other
  builds running and not in benchmarking mode, and the benchmark's rings
  fit the last-level cache, where the budget takes each line from
  memory. `32-stats:05-collection` judges the whole.
