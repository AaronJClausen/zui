# 26-profile: Profiling

Stage 26 of SPEC.md §21, added after the platform plan at the owner's
request of 2026-11-27: a profiler any application on zui runs with one
build option, which measures the application's code and zui's with as
little disturbance as can be had, keeps the raw trace, analyzes it after
the run into a report for a person and one for an agent, and opens a zui
window to explore it. It covers frames, hot code, cache behavior, I/O
and waits, startup and closing, in scripted runs and in real use, and
helps put the machine into a steady state for measuring and back.

**Done when:** an application built with `-Dzui-profile=true` and run as
usual writes a raw trace, a report and a JSON report, and opens the
viewer when it exits; the collector's own cost per zone is measured and
stated in the report; an injected slow function, a blocking read on the
UI thread, a cache-hostile loop and a slow close are each named, with
their source location, at the top of the report and of the JSON; and a
scripted run and a guided run of the tour each produce the same kinds of
findings.

**Status.** In progress: 01, 02, 03 and 04 done.

## Items

| Item | Status |
|---|---|
| `26-profile:01-profiler-in-spec` The profiler, in the spec | done |
| `26-profile:02-collector` The collector and the raw trace | done |
| `26-profile:03-io-and-waits` I/O and waits | done |
| `26-profile:04-counters-and-sampling` Hardware counters, sampling and hot paths | done |
| `26-profile:05-analyzer` The analyzer and its two reports | built; the slow close waiting on `26-profile:08-startup-and-close` |
| `26-profile:06-machine-setup` A steady machine, and back | done: Linux and Windows restored as they were |
| `26-profile:07-viewer` The viewer | not started |
| `26-profile:08-startup-and-close` Startup and closing | not started |
| `26-profile:09-scripted-runs` Scripted runs | not started |
| `26-profile:10-guided-runs` Guided runs | not started |

How the pieces divide:

- **`zui_profile`,** a module on the public API, collects: zones, I/O,
  waits and counters, into fixed buffers made at `init`. It is a tracer
  of the tracer contract, so zui's own zones arrive through it, and it
  offers the application zones of its own. Off, it is `void` and
  generates no code, as every tracer is.
- **The analyzer,** `zui-profile`, a native program in `profile/`, a
  package of its own, reads a raw trace and writes the reports, and
  answers queries over the trace.
- **The viewer,** `apps/profile/`, is an application on zui like the
  tour, generic over host, renderer and font system, that reads a trace
  and its analysis.

---

## 26-profile:01-profiler-in-spec — The profiler, in the spec

SPEC.md states what the profiler collects, what it costs, what it writes
and how an application turns it on.

**Grounding** (at `9647de6`).

- The tracer contract is `zuiBegin(comptime zone)` and `zuiEnd(span)`
  (SPEC.md §16.5; `core/src/trace.zig:3`, `TraceZone`;
  `core/src/contracts.zig:388`, `checkTracer`). Its zones are the core's
  alone: `TraceZone` is a closed enum of `beginFrame`'s and `endFrame`'s
  steps, so an application's code has no zone.
- `zui_tracy` has no API for an application's own zones, so the
  profiling guide declares Tracy's C API itself (`roadmap/11-polish.md`,
  `11-polish:11-profiling-guide`'s Status).
- `zui_debug.ZoneTimer` times zones with
  `std.Io.Timestamp.now(io, .awake)`
  (`core/zui_debug/zui_debug.zig:65`), a system call per timestamp where
  the virtual DSO cannot answer it, and keeps only the last frame's
  totals.
- `core/bench/` already measures with care: `machine.zig` reads Turbo
  Boost and the governor (`:302`, `:307`), `counters.zig` opens hardware
  counters (`:95`), `statistics.zig` gives intervals. None of it is
  reachable by an application.

**Plan.** Write SPEC.md §19's section for `zui_profile`: the build
option and what it compiles; the zone API for an application
(`zui_profile.zone(@src())`, its name and source location fixed at
comptime); the collector's budget per zone and how its cost is measured
and subtracted; the raw trace's format, versioned and self-describing,
recording the machine, the commit, the build mode and the machine's
state; the two reports' contents and the JSON's schema, versioned; the
analyzer's queries; how a run starts and stops at run time; and which of
it each platform can give (counters and sampling on Linux first, ETW on
Windows, timers alone in a browser), each said plainly in the report
where it is missing. Add the stage to ARCHITECTURE.md §6's layers and
`zui_profile` to the module graph.

**Done when.**

- [x] SPEC.md has the section, with every API, the format and the JSON
  schema, and each limit failing as SPEC.md §17.2 says
- [x] the collector's cost per zone has a budget in SPEC.md §20.2
- [x] ARCHITECTURE.md §6 names where each part lives

**To settle.** Whether `zui_profile` replaces `zui_debug.ZoneTimer` as
the inspector's source of zone times; default: the inspector reads
`zui_profile` when it is on and `ZoneTimer` otherwise.

**Waits for** nothing.

**Spec.** §16.5, §19, §20.2; the profiler's section is to be written by
this item.

**Status.** Done. SPEC.md §19.12 states `zui_profile`'s build option
(`-Dzui-profile`, in §3.4), its API with signatures, the 16-byte record
and the ring that drops and counts, the clock and its calibration, the
self-measured cost, the raw trace's sections, I/O and waits, counters
and sampling, the analyzer's commands, both reports, the JSON schema
(version 1) and the queries, the machine's setup, every capacity and its
failure, the compile errors' messages, and what each platform gives.
§20.2 has the budget, under 20 ns a zone with its begin and end
recorded. The *To settle* took its default: the inspector reads
`zui_profile` when it is on and `ZoneTimer` otherwise
(`roadmap/decisions.md`).

## 26-profile:02-collector — The collector and the raw trace

`zui_profile` records zones from zui and from the application, and
writes them to a raw trace without disturbing the frames it measures.

**Grounding** (at `9647de6`). As `26-profile:01-profiler-in-spec`'s.
`std.Io` is an interface whose calls go through `vtable` (Zig 0.16's
`lib/std/Io.zig:26`), so a background writer needs no OS code of
`zui_profile`'s own.

**Plan.** A ring buffer for each thread, made at `init`, of 16-byte
records: the zone, the kind (begin, end, mark, counter), and a reading
of the processor's timestamp counter (`rdtsc` on x86, `cntvct_el0` on
ARM, the monotonic clock elsewhere), calibrated against the monotonic
clock once at start and once at the end. Recording takes no lock, makes
no system call and formats nothing; a writer thread copies full rings to
the trace through the application's `Io`, and a ring the writer has not
emptied in time counts the records it drops rather than waiting. The
application's zones come from `zui_profile.zone(@src())`, each a static
entry naming its function, file and line, with a count of calls kept
beside it. `zui_profile.Tracer` passes the core's zones through the same
rings. At start the collector times a thousand empty zones and records
their cost, which the analyzer subtracts and the report states. Marks
(`zui_profile.mark("opened settings")`) let an application or a script
label an instant.

**Done when.**

- [x] a run of the tour with the profiler writes a trace the analyzer
  reads, with zui's zones and the tour's own (read and reported, with
  its I/O, samples and loads)
- [x] an empty zone costs within the budget of SPEC.md §20.2, measured
  in benchmarking mode
- [x] `zig build counts` without the profiler is unchanged, and nothing
  is allocated after `init` with it
- [x] a writer held back by a test drops records and counts them, and
  the frame never waits

**Waits for** `26-profile:01-profiler-in-spec`.

**Spec.** The profiler's section of §19, §16.5.

**Status.** Done. `zui_profile`, in `core/zui_profile/`, records zui's
zones through `TracerOver(Inner)`, and the application's `zone(@src())`,
`mark`, `region` and each limit's high-water mark through `observe`,
into a ring for each thread. Its clock is `rdtsc` where `cpuid` reports
it invariant, `cntvct_el0` on ARM and the monotonic clock elsewhere. A
writer on the `Io`'s concurrency, or `flush`, copies the rings to the
raw trace of SPEC.md §19.12.5, whose types and reader are
`zui_profile.format`. `zui_app` writes `zui-profile.trace`, every
package on core takes `-Dzui-profile`, and each message of §19.12.11 has
its compile-error case. Each ring keeps the calls of every id in the
zone table for its own thread, summed at `deinit`: an atomic add per
call made a zone cost 87 ticks, 23.7 ns, against 51 ticks, 13.7 ns,
without it. A zone, its begin and end recorded, costs 13.7 ns in normal
mode (`zig build profile-zone-cost` on the i9-10900K, Turbo Boost on,
the `powersave` governor). In benchmarking mode (Turbo Boost off, the
`performance` governor on every core), the median of five runs is 68.6
ticks, 18.57 ns (18.31 to 18.63), within the budget of under 20 ns:
without Turbo Boost the core runs nearer the counter's 3.7 GHz, so a
zone takes more ticks. `zig build counts` is unchanged, every one of its
175 rows +0.00%. `RUN` gives no instant the process was created. The
owner set aside the inspector's reading of `frameTimes()`, which
`zui_profile` gives.

The owner first chose to prove the first *Done when* with a test
application in `core/zui_profile/tests.zig`, whose trace the reader
parses with zui's zones and its own by name and source location, and
then allowed editing `apps/tour/` for the run of the tour itself: its
`Kit` chains `zui_profile.TracerOver(ZoneTimer)`, which is `ZoneTimer`
itself in a build without `-Dzui-profile`, and `zuiDeclare` and
`zuiLoader` each declare a `zone(@src())`, which compiles to nothing
there. A profiled run of the tour on the terminal renderer
(`--cycle 5 --frames 300`, on a pseudo-terminal) wrote a trace that
`zui-profile report` reads: 300 frames in 1276 ms; on the UI thread 14
zones besides the clock read, 12 of them zui's (`begin_frame`,
`measure_text`, `wrap_text`, `fit_widths`, `fit_heights`,
`distribute_widths`, `distribute_heights`, `position`, `evict_state`,
`emit`, `end_frame` and `swap_sources`, each counted 300 times) and the
tour's `zuiDeclare` and `zuiLoader`; the I/O of 63 sleeps, 5 futex waits
and 10223 clock reads; 295 sampled loads that missed; the limits'
high-water marks; and, among its findings, the collector's own, 706
records dropped past `max_threads` (16, which the tour's task threads
pass) and 3 past `wait_frames`. Counters are empty, as the tour declares
no `profile` config. The tour's `check` also compiles its tests under
`-Dzui-profile=true`. A build without the option generates the same
code: the terminal tour in ReleaseFast is 17890736 bytes before and
after, and the disassembly of the two differs in no instruction.

## 26-profile:03-io-and-waits — I/O and waits

Every read, write, sleep and wait an application makes is in the trace,
and so is every moment the UI thread stood still waiting for work that
was meant to be asynchronous.

**Grounding** (at `9647de6`). `std.Io`'s calls all go through its
`vtable` (Zig 0.16's `lib/std/Io.zig:26`, `:51`), so an `Io` that wraps
another sees each operation. zui's sources and `zui_async` deliver
outside work to a frame (SPEC.md §14); `beginFrame`'s `wait_for_frame`
zone is the only wait the core makes (SPEC.md §16.5).

**Plan.** `zui_profile.Io(inner)`, an `Io` the application passes where
it passed its own, records each operation's kind, its bytes, the thread
and task it ran on, and when it began and ended. An await that finds its
future unfinished records a wait on the thread that awaited, with the
call site, so blocking is shown however asynchronous the code meant to
be. On Linux the scheduler's switches (`perf_event_open`'s
`context-switches` with call stacks) add the time a thread spent off the
processor and why. The analyzer joins them: each frame's waits on the UI
thread, the I/O each frame waited for, and work that ran in series
though nothing made it depend on the work before.

**Done when.**

- [x] a test application whose frame awaits a slow read shows the wait,
  its call site and the read in the trace, and the report names it
- [x] two reads started one after the other with no dependency are
  reported as able to overlap
- [x] with the wrapper, an application's results are unchanged

**Waits for** `26-profile:02-collector`.

**Spec.** The profiler's section of §19, §14.

**Status.** Done. `zui_profile.Io(inner)` wraps up to `max_wrapped_ios`
`Io`s, each a slot holding the inner `Io` behind one static
`std.Io.VTable`, and records every field of it, named by the field, as
`io_begin` and `io_end` with the task, the result and the bytes; the
same `inner` wrapped again, as `zui_app` does each frame, gives the same
`Io`. `async`, `concurrent`, `groupAsync` and `groupConcurrent` record a
`spawn` and copy the task's arguments behind a header into a stack
buffer of the nearest of eight sizes, 64 bytes to 1 MiB, so the task
records `task_begin` and `task_end` where it runs. An await finds its
task in a table from the inner `Io`'s future to the task id, added to
the spec with this item as `Config.max_pending_tasks`, row 9 of
§19.12.10, since `await` and `cancel` are given nothing else to name it
by; `groupAwait` and `groupCancel` are awaits of task 0. Each await
keeps up to `wait_frames` return addresses from a walk of frame
pointers, which Zig 0.16 keeps on x86-64 Linux in Debug, ReleaseSafe and
ReleaseFast alike, so the tests find the awaiting function's call site
in all three. On x86-64 Windows the frame pointer sits at an offset into
its frame rather than at the saved one, so the frames do not chain: CI
found the walk empty there, and an await there keeps no frames and is
counted as cut short. On Linux each thread opens `perf_event_open`'s
software `context-switches` with switch records as it claims its ring
(`core/zui_profile/perf_events.zig`), and the writer copies them into
`SAMP` sections of kinds 1 and 2, their times converted to the clock's
ticks. With `perf_event_paranoid` at 2 the kernel refuses a sample in
the kernel, so a switch off the processor has no call stack there; at 1
or below it is a sample with the thread's user stack. Eight tests in
`core/zui_profile/io_tests.zig` read the trace back: the wait on a slow
read with its spawn, task, read and call site; two reads in series on
one thread with no task or await between; the same bytes and errors
through the wrapper; `max_wrapped_ios` and `max_pending_tasks` counted;
a group followed; `Io(inner)` is `inner` without a run and without the
profiler; and a sleeping thread's switches. `zig build test` went from
895 to 903 tests. `zig build counts` is unchanged, every one of its 175
rows +0.00%. With the switches open on the calibrating thread, a zone
measured 13.8 ns in most runs of `zig build profile-zone-cost` and 15.1
to 17.7 ns in the rest, against 13.7 ns in every run before (normal
mode); opening the event and closing it again before calibrating
measured 13.8 ns every time, so the cost comes with the event open, and
the calibration, taken with it open, is the one the run pays.
`26-profile:05-analyzer`'s reports name the wait with the awaiting
function's call site and the read it waited for, and two reads in series
as able to overlap, which `profile/src/analyzer_tests.zig` checks.

## 26-profile:04-counters-and-sampling — Hardware counters, sampling and hot paths

The trace says where time went in code nobody marked, which code runs
most often, and which code misses the caches.

**Grounding** (at `9647de6`). `core/bench/counters.zig` opens a group of
hardware counters with `perf_event_open`, in user mode only (`:88`,
`:95`); `zig build counts` simulates cache misses under Valgrind
(`01-measure:10-simulated-misses`). Neither is reachable by an
application, nor tied to a zone.

**Plan.** Counters read at zone boundaries, through `rdpmc` where the
kernel allows it and a read of the group otherwise: instructions,
cycles, cache references and misses at L1 and the last level, and branch
misses, so each zone has misses per thousand instructions and
instructions per cycle. Sampling with call stacks for the code no zone
covers, on Linux by `perf_event_open`'s sampling into its ring and on
Windows by ETW where the user may start a session, with symbols read
from the executable's debug information after the run. On Intel, precise
sampling of loads that miss gives the address they read, which the
analyzer maps to the allocation or the array it falls in. Call counts
come from zones; a function sampled often and called often is reported
as a hot path, with whether its loop is a candidate for SIMD (no call
inside, a fixed stride).

**Done when.**

- [x] a loop that strides across a large array is reported with its miss
  rate and the array it reads, and the same loop over a packed array is
  not
- [x] a function the application never marked appears with its share of
  time, its callers and its source location
- [x] where the platform gives no counters or sampling, the report says
  so and the rest of it stands

**Waits for** `26-profile:02-collector`.

**Spec.** The profiler's section of §19.

**Status.** Done. Counters are asked for: on the owner's decision of
2026-11-28, `default_counters` is empty and `suggested_counters` names
the five Intel's and AMD's processors count at once, and SPEC.md §20.2's
budget is a zone's without counters, the cost with them stated in both
reports with no budget. On Linux, each thread opens `Config.counters` as
one pinned group in user mode as it claims its ring, led by its sampled
cycles when it samples, and reads it by `rdpmc` under each event's
sequence lock, or by a read of the group where the kernel does not allow
`rdpmc`, which `CAPS` states. A set the processor cannot count at once
is refused at `init`, never multiplexed: "counters: the processor cannot
count cycles, …, branch_misses at once". Each zone's begin and end write
a `counter` record for each counter after the boundary's own record,
with a `counter_high` before one whose high half changed. Each thread's
cycles are sampled at `sampling.frequency_hz` with their user call
stacks; on Intel, `mem-loads`, read from
`/sys/bus/event_source/devices/cpu`, samples loads of
`load_latency_cycles` or more with their address, latency and data
source wherever the pinned group leaves a counter free, which with the
default `Config` it does here; the writer copies both into `SAMP`,
counting lost samples and stacks cut short. `MODS` names each file
mapped executable in `/proc/self/maps` with its ELF build id, at `init`
and at `deinit`. `CAPS` gives the reason for each capability missing, on
Windows that an ETW session is not built yet. `COST` times a second
thousand zones with the counters. Measured on the i9-10900K in normal
mode, medians of five runs of `zig build profile-zone-cost`: a zone with
the default `Config` 13.8 ns (13.5 to 15.2), with `suggested_counters`
by `rdpmc` 162 ns (159 to 163), with one counter alone about 45 ns, and
with `suggested_counters` by a read of the group 754 ns (735 to 771);
`zig build counts` +0.00% with the profiler off. Of *Done when*, the
trace holds what the first two need, in `counters_tests.zig`: the
strided loop's misses per thousand instructions far above the packed
loop's, with its sampled loads in its region, and the unmarked
function's samples beneath its caller, and the third's reasons are in
`CAPS`. `26-profile:05-analyzer`'s reports now name the strided loop
with its last-level misses per thousand instructions and the region its
loads fell in, and not the same loop over a packed array; list the
unmarked function with its share, its callers and its source location;
and say at their top what a run lacked, the rest standing; so all three
boxes are ticked, each checked by `profile/src/analyzer_tests.zig`.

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

## 26-profile:06-machine-setup — A steady machine, and back

`zui-profile setup` puts the machine in a state where measurements
repeat, and `zui-profile restore` puts it back as it was.

**Grounding** (at `9647de6`). `core/bench/machine.zig` reads Turbo Boost
from `intel_pstate/no_turbo` or `cpufreq/boost` and the governor
(`:302`, `:307`), and on Windows `PERFBOOSTMODE` and the processor's cap
(`:405`, `:409`); `docs/benchmarking.md` gives the commands that change
them. On this machine the owner switches with a command of their own,
`turbo`, which needs sudo.

**Plan.** `setup` reads the state, says what it would change and why
(Turbo Boost, the governor on every core, the power plan, on a laptop
whether it runs on battery), writes the values it found to a restore
file, and changes them only when the user confirms, through `sudo` or an
elevated prompt it names; it never changes anything silently. `restore`
writes the saved values back, and `setup` refuses to run twice over an
unrestored file. A run records the state it ran in, and the report says
when it was not steady. It also lists what it cannot fix and should be
closed or paused: other heavy processes, a compositor's effects, thermal
limits reached during the run.

**Done when.**

- [x] on Linux and Windows, `setup` then `restore` leaves every value as
  it was, checked by reading each before and after
- [x] a run in an unsteady state is flagged in both reports

**Waits for** `26-profile:01-profiler-in-spec`.

**Spec.** The profiler's section of §19.

**Status.** Done on Linux and Windows. `profile/` is a package of its
own, not on core, whose `zui-profile` dispatches commands, `setup` and
`restore` for now, each in a file of its own. `setup` reads Turbo Boost
(`intel_pstate/no_turbo` or `cpufreq/boost`), each core's governor and
the power source on Linux, leaving out a peripheral's battery, and the
active plan, `PERFBOOSTMODE` and `PROCTHROTTLEMAX` through `powercfg` on
Windows; prints what it would change, why, and the commands it would
run; writes the restore file before asking, and removes it when the
answer is anything but yes, so a declined `setup` leaves nothing behind;
writes through `sudo tee` or an elevated copy of itself; and reads every
value again after writing. It refuses over an unrestored file, and
`restore` without one says so, each in §19.12.9's words. It then lists
the processes over a twentieth of a core in a one-second watch, the
compositor by its process, thermal zones within ten degrees of a slowing
trip point, and throttling since boot; on Windows it does not yet watch
processes or thermal limits. Every path is under a root directory and
the elevation is a command it is given, so 25 tests set up and restore a
directory laid out like `/sys` and `/proc`, written with `tee` in place
of `sudo tee`: declined, confirmed then restored (every value read
before and after), twice, without a file, on `cpufreq/boost`, already
steady, and on battery; Windows' parsing is tested on captured
`powercfg` output, an English and a German list. On this machine,
`setup` declined printed the real state (Turbo Boost on, `powersave` on
cpu0-19, mains, Hyprland, 330 throttling events since boot) and changed
nothing. `MachineState` and its `steadiness()` and `steadinessOfRun()`
are what `26-profile:05-analyzer` flags an unsteady run with, in both
reports, which is the second box, now ticked: the reports read the state
`MACH` holds at `init`, the only reading a trace has, so throttling
during a run is not yet one of their reasons.

On Windows 11 on 2026-12-01, on mains under the High performance plan,
`setup` read Turbo Boost on, boost mode 3 and a cap of 100%, proposed
`PERFBOOSTMODE` 0 on mains and battery, and set it through the consent
prompt; `restore` wrote back 3 on mains and 2 on battery and removed its
file. Read again with `powercfg /qh` after `restore`: the same plan,
`PERFBOOSTMODE` 3 and 2, `PROCTHROTTLEMAX` 100 and 100, as before
`setup`.

On the i9-10900K under Omarchy on 2026-12-01, on mains, `setup` read
Turbo Boost on and `powersave` on cpu0-19, wrote `no_turbo` 1 and
`performance` on every core through `sudo tee` once confirmed, and
listed Hyprland as what it could not change; `bench-compare` then read
turbo off, the `performance` governor and 3,699 to 3,700 MHz over every
run. `restore` wrote back `no_turbo` 0 and `powersave` and removed its
file. All 21 values, read before `setup` and after `restore`, were the
same.

## 26-profile:07-viewer — The viewer

A zui application opens when a profiled run ends, and lets the developer
see and drill into the run.

**Grounding** (at `9647de6`). `zui_widgets_data` has tables, trees,
split panes and a property grid; `zui_widgets_views`
(`11-polish:34-zui-widgets-views`, not started) is to have charts, a
timeline, a sparkline and a minimap (ARCHITECTURE.md §6). The tour is
the model of an application generic over host, renderer and font system
(`apps/tour/`).

**Plan.** `apps/profile/`: the findings first, as the report ranks them;
a timeline of frames and threads with zones nested as a flame chart, I/O
and waits on their threads, and marks; tables of zones and functions,
sortable by time, count and misses; a frame's detail, what
`--explain-frame` says, drawn; the distribution of frame times against
the display's budget; and the limits' high-water marks. A finding links
to its source location. `zui_profile` starts it with the trace when the
application exits, or the developer opens one with `zui-profile view`.
It never runs inside the measured application.

**Done when.**

- [ ] the viewer opens after a profiled run of the tour and shows each
  of its parts, with every screen's diagnostics ok
- [ ] a trace of ten minutes opens within a second, with nothing
  allocated after `init`

**Waits for** `26-profile:05-analyzer`,
`11-polish:34-zui-widgets-views`.

**Spec.** The profiler's section of §19.

**Status.** Not started.

## 26-profile:08-startup-and-close — Startup and closing

The report shows how long the application took to show its first frame
and to go away, and what of it could be done later or sooner.

**Grounding** (at `9647de6`). `01-measure:02-startup-benchmarks`
measures the core's `init`; stage 3 timed the demo's first frame at 288
ms after the process started (ROADMAP.md, *Where we are*). The record
carries no instant a frame is shown until D-10
(`19-present:01-contract`), and a host keeps time only from
`19-present:03-hosts-keep-time`. Closing is the `Lifecycle` terminate
request (`core/src/input.zig:267`).

**Plan.** Startup from the process's creation (`/proc/self/stat`,
`GetProcessTimes`) to the instant the first frame is shown, in phases:
before `main`, the host and renderer's `init`, the application's `init`,
the first record, the first frame, and its presentation. Work on the UI
thread before the first frame that the first frame does not read (a load
whose result is first delivered later) is reported as a candidate for
after the window opens or for the background, and work the first frame
waits on as what to start earliest. The application may name phases of
its own. Closing from the close request to the process's end: the last
frame, each `deinit`, flushes, and I/O, with what could be done after
the window is hidden, and what should be done before the user asks to
close.

**Done when.**

- [ ] a test application that loads a file it shows only later has the
  load reported as able to wait, and its startup time with and without
  it compared
- [ ] a test application that writes a large file at close is reported
  with the time after its window could have been hidden

**Waits for** `26-profile:05-analyzer`, `19-present:03-hosts-keep-time`.

**Spec.** The profiler's section of §19, §6.2, §7.1.

**Status.** Not started.

## 26-profile:09-scripted-runs — Scripted runs

A run can be the same every time: a recorded or written session replayed
through the application, its results compared between builds.

**Grounding** (at `9647de6`). `zui_testing.Recording` records a session
and `Driver.replay` replays a record
(`core/zui_testing/zui_testing.zig:338`, `:364`); the test card makes
its own input (`11-polish:42-scripted-input`). The record's shape and
the wire's version change once in `20-input:02-core-and-modules-adopt`,
so a session recorded before it would not replay after it.

**Plan.** `zui-profile record` saves a session from a real run;
`zui-profile run --script <session>` replays it in the real host and
renderer at its recorded times, or as fast as frames come, with the
collector on; a script may also be written as a list of steps, in
`29-agents:06-scripts`' format (*One script format* under *Made* in
`roadmap/decisions.md`). Each run is named by its commit, so `--compare`
judges a change by the same session on both.

**Done when.**

- [ ] a recorded session of the tour replays under the profiler to the
  same commands, and two replays compared call nothing
- [ ] a replay on a build with an injected slowdown is called

**Waits for** `26-profile:05-analyzer`,
`20-input:02-core-and-modules-adopt`.

**Spec.** The profiler's section of §19, §19.6.

**Status.** Not started.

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
