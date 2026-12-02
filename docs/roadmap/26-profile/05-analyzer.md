## 26-profile:05-analyzer — The analyzer and its two reports

After a run, `zui-profile` turns the raw trace into findings a person
can act on and an agent can use without writing a script.

**Grounding** (at `9647de6`). `core/bench/statistics.zig` and
`report.zig` give intervals and a report for benchmarks; nothing
analyzes an application's run. `Diagnostics` counts what did not fit in
each limit (SPEC.md §17.2), but nothing records how near a run came to a
limit.

**Plan.** The raw trace is kept beside its analysis. `report.md` leads
with the findings ranked by their cost to the user: time on the UI
thread's path to a frame, times how often, against the display's frame
budget, with the evidence behind each and an estimate of what fixing it
would save; then frame times as a distribution (median, 95th and 99th
percentiles, and frames that missed their display frame), zones and
functions by total and by count, I/O and waits, cache behavior, and the
limits' high-water marks (`max_elements`, `max_text_bytes`,
`max_render_commands` and the rest, each against its value). Every
finding names its source location and the frames it happened in.
`report.json` holds the same, in a versioned schema, each finding with a
stable id, its evidence and its location, small enough to read whole.
`zui-profile query` answers what an agent would otherwise script:
`--top time|count|misses|io|waits`, `--zone <name>`,
`--frames <from>-<to>`, `--explain-frame <n>` (everything that frame
did, in order), `--compare <trace>` (another run's, by the statistics of
`bench-compare`), each as text or JSON.

**Done when.**

- [ ] the four injected problems of the stage's *Done when* lead both
  reports (three of four: the slow function, the blocking read on the UI
  thread and the cache-hostile loop each lead both reports with their
  source location; the slow close waits on
  `26-profile:08-startup-and-close`)
- [x] an agent's questions in the item's test list (the slowest frame
  and why, the busiest function, the waits on the UI thread) are each
  one query
- [x] two runs of the same build compared call nothing, and a run with
  an injected slowdown is called

**Waits for** `26-profile:03-io-and-waits`,
`26-profile:04-counters-and-sampling`.

**Spec.** The profiler's section of §19.

**Status.** Built; the slow close of the first box waits on
`26-profile:08-startup-and-close`. `profile/` builds on core, by
`.path`, for `zui_profile.format`'s reader and `bench-compare`'s
statistics, which core exposes as `zui_bench_statistics`, and still
fetches nothing. `zui-profile report <trace> [--out <dir>]` reads the
trace, names addresses from the DWARF beside each ELF `MODS` names,
refusing a module rebuilt since the run, and writes `report.md` and
`report.json` (schema 1) from the same values: the run, a warning for an
early end, an unsteady machine and each capability missing, then the
findings ranked by their time on the UI thread, frame times, zones and
functions, I/O and waits, cache behavior, limits and the collector, its
cost subtracted. The findings are `slow_zone`, `ui_thread_wait`,
`cache_misses`, `hot_function`, `serial_io`, `limit_near`,
`limit_exceeded` and `collector_dropped`, each with its id, evidence,
frames and an estimate of what fixing it saves; `profile/README.md`
gives each one's rule. `tests/injected.zig` is a small application on
zui built with the collector, run by the tests with a problem injected:
a slow function, a blocking read on the UI thread and a cache-hostile
loop each lead both reports with their source location, two reads in
series are a `serial_io` finding, a frame near `max_elements` is
`limit_near`, and a run with nothing injected leads with none of them,
in Debug, ReleaseSafe and ReleaseFast.
`zui-profile query <trace> <query> [--json]` answers
`--top time|count|misses|io|waits`, `--zone`, `--frames`,
`--explain-frame` and `--compare`, as text or in the report's shapes.
The agent's three questions are each one query: the slowest frame and
why, `--explain-frame slowest`, which this item added to SPEC.md
§19.12.8 since a frame's number is otherwise known only from the report;
the busiest function, `--top count`; the UI thread's waits,
`--top waits`. `--compare` pairs frames by number and each zone's calls
in order and judges them by `bench-compare`'s statistics, through
`zui_bench_statistics`: two runs of the fixture's build, 200 frames
each, called no change in the frames or any zone they judged in each of
16 runs of the tests across the three modes, at a median ratio of 1.000
(1.000 to 1.000), and the slow function made 30% slower was called
slower, at 1.300 (1.300 to 1.300); the frames, whose median frame is
untouched, stayed at 1.000. A profiled run of the tour on the terminal
renderer was read, reported and queried. `zig build test` in `profile/`
went from 25 to 48 tests, in about 7 s in Debug and 3 s in the release
modes.
