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
