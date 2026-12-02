## 26-profile:11-field-fixes — The profiler's field defects

The owner profiled the tour in real use, idle and in use, and found
three defects the injected fixture had not shown.

**Grounding** (at `b9dc79b`). The host's wait for its next event,
`zuiWait`, is a system call of its own, which no wrapped `Io` sees, so
`zui-profile` counted it as the frame's work
(`profile/src/analysis.zig`, `findFrames`): an idle tour reported 2,000
ms frames and missed frames. A thread claimed a ring on its first record
and kept it until the run's end (`core/zui_profile/collector.zig`,
`claimRing`), so an `Io`'s pool whose threads came and go used up
`max_threads`; the owner's run had 433 threads and dropped 15,164 calls.
`RUN` carried only `Config.name` and `Config.commit`, empty unless the
application set them, so the report read "unnamed, commit unknown"; and
the core set `Diagnostics.needed` for `state_slots`,
`measure_cache_entries` and `string_cache_entries` only on overflow, so
their Limits rows read 0.

**Plan.**

- `zui_profile.waitForEvents()` records the host's wait as the operation
  `wait_for_events` of the zone table, on the UI thread, and `zui_app`
  calls it around `zuiWait`; off, it is zero-sized. The analyzer and the
  viewer already leave the UI thread's operations after `end_frame` out
  of a frame's work.
- A thread that claims a ring inside a wrapped task gives it back when
  the task ends and takes it back at its next record; a thread finding
  every ring claimed takes over one given back, the writer copying its
  records first and writing its `THRD` again. The analyzer closes what
  the thread before left open at that `THRD`. No allocation after
  `init`.
- `RUN` adds where the name and the commit came from, or why there is
  none: `Config.name`, else the executable's name; `Config.commit`, else
  the commit git gave the build of `-Dzui-profile=true`. `report.json`'s
  schema 2 adds `application_source` and `commit_source`.
- A context with a `Tracer` sets `needed` for the state slots and both
  text caches to what each holds at the frame's end; one without pays
  nothing.

**Done when.**

- [x] an app idling across a long wait gets no slow or missed-frame
  finding, and its frame times leave the wait out
- [x] many more short-lived threads than rings record, and nothing is
  dropped
- [x] the report names the application and its commit with where each
  came from, or says why not; the Limits rows of the state slots and the
  text caches read their high-water marks, in the reports and the viewer
- [x] a profiled tour, idle and in use, re-measured before and after

**Waits for** `26-profile:07-viewer`.

**Spec.** §19.12.2, §19.12.3, §19.12.5, §19.12.7, §19.12.8, §19.12.10.

**Status.** Done. Measured on this machine (i9-10900K, Hyprland,
ReleaseFast, the tour built with `-Dzui-profile=true`), before at
`b9dc79b` and after:

- idle, `--measure-idle` (15.1 s): before, 34 frames, 12 missed, median
  6.954 ms, 95th 1,999.998 ms, 99th 2,000.009 ms, slowest 2,000.089 ms;
  after, 12 frames, none missed, median 0.383 ms, 95th and 99th 4.348
  ms, slowest 6.521 ms, with 12 waits in `wait_for_events` of 14,984 ms
  in all. No finding but the collector's sampling depth in either.
- in use, `--visit-every-screen 30` (420 frames): before, median 6.943
  ms, 99th 7.095 ms, slowest 13.889 ms; after, median 0.236 ms, 99th
  1.987 ms, slowest 9.667 ms, none missed in either, the 6.7 ms of each
  frame's wait for the display now left out. `max_threads`'s high-water
  mark fell from 39 threads claiming rings to 17 holding them at once.
  Records dropped past `max_threads` went from 248 to 288: this run
  starts some 30 tasks that sleep at once on a pool of about as many
  threads, more than 16 rings can hold at once whatever is given back,
  and the `collector_dropped` finding says so. The tour now declares
  `max_threads = 96` in its `profile`: its `--visit-every-screen 20` run
  reached 53 rings at once and dropped nothing.
- the name and commit read "zui-host-tour (the executable's name),
  commit b9dc79b24978-dirty (git, at build time)", before "unnamed,
  commit unknown".
- Limits, in use: `state_slots` 112 of 4,096, `measure_cache_entries`
  1,377 of 8,192, `string_cache_entries` 880 of 4,096, each 0 before.
- 24 threads, each made for one task of its own `std.Io.Threaded` and
  ended after it, against 3 rings, dropped nothing in
  `core/zui_profile/io_tests.zig`; 40 against 16 in the injected
  fixture's `pool_threads` run.

`zig build counts` against `b9dc79b`: every scenario's instructions and
misses unchanged, +0.00%, since the benchmarks' contexts have no
`Tracer`.
