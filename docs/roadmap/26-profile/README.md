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
| `26-profile:05-analyzer` The analyzer and its two reports | built; the slow close waiting on `26-profile:08-startup-and-close` |
| `26-profile:07-viewer` The viewer | in progress: the app, its native target and `zui-profile view` built; next the measurements |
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
