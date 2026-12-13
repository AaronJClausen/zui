# zui-profile

`zui-profile` is the profiler's native program. It reads the raw trace
`zui_profile` writes after a run and turns it into a report for a person
and one for an agent, answers queries over it, and puts the machine in a
state where measurements repeat and back.

```sh
zui-profile report zui-profile.trace   # write report.md and report.json beside the trace
zui-profile query zui-profile.trace --explain-frame slowest   # what the slowest frame did, in order
zui-profile view zui-profile.trace     # write both reports and open the viewer on the trace
zui-profile setup                      # say what it would change, and change it once you say yes
zui-profile restore                    # put back what setup changed
```

A command it does not know prints the list of commands and exits with
status 2. `record` and `run` are listed and not built yet: each names
the item that builds it (`26-profile:09-scripted-runs`) and exits with
status 2.

## `report`

`zui-profile report <trace> [--out <dir>]` reads the trace and writes
`report.md` and `report.json` beside it, or in `<dir>`, which it makes
if need be; the trace is kept. A file that is not a trace, or a trace of
a format version it does not read, is refused, with exit status 1:

```text
zui-profile: harbor.trace is not a zui_profile trace
zui-profile: harbor.trace is format version 2; this zui-profile reads versions 1 to 1
```

A trace without its `END ` section, from a run that stopped before
`zui_profile.deinit`, is read as far as its last whole section, and both
reports say so.

Both reports hold the same values: `report.md` is written from
`report.json`'s, so they never disagree. `report.md` begins with the run
in three lines (the application and its commit, each with where it came
from or why it is unknown, the build mode, the target and OS; the
machine; when the run started, its length and its frames) and a warning
for each thing that leaves the rest less sure: a run that ended early, a
machine that was not steady, with each reason, and each capability the
run lacked, with its reason. Then, in order:

1. **Findings**, ranked by their cost to the user, each with its kind,
   its source location, its cost on the UI thread, how often it
   happened, the frames it happened in and how many of them missed their
   display frame, an estimate of what fixing it saves, its evidence and
   its id.
2. **Frame times**: the median, the 95th and 99th percentiles and the
   slowest of the frames' work, the frames that missed the display
   frame, and the five slowest frames.
3. **Zones and functions**: the zones by total time and by count, each
   with its own time, its distribution and, with counters, its
   instructions per cycle and misses per thousand instructions; then the
   functions the cycles' samples found, with their share, their callers,
   their count where a zone covers them, and whether they are a hot path
   or a candidate for SIMD.
4. **I/O and waits**: each kind of operation through the wrapped `Io`,
   with its count, bytes and time; each wait with its call site, its
   thread, what it waited for and the frames it held; reads that could
   have overlapped.
5. **Cache behavior**: the zones with the most misses per thousand
   instructions, and where the sampled loads that missed fell: a
   `region`, a global variable, or neither.
6. **Limits**: each `zui.Limit`'s high-water mark against its value, and
   each of the collector's capacities with what it dropped.
7. **The collector**: what a zone costs it, without counters and with
   them, which is subtracted from the zones around it; its clock and the
   clock's rate; what it dropped; and each thread with its role, records
   and drops.

`report.json` is schema version 2 of SPEC.md §19.12.8, every field in
the order the spec lists them. Times are milliseconds unless a name says
otherwise, and a value the run could not measure is `null`. `zones`
holds the 40 with the most time, `functions` the 30 most sampled,
`misses_by_target` the 10 most sampled targets, and a finding's `frames`
its first 20 frames, with `frames_count` all of them.

### How it reads a run

- **The UI thread** is the one that ran `begin_frame` most. A frame runs
  from one `begin_frame` to the next. Its work is that span less its
  `wait_for_frame`, the collector's own zones at its top level, and the
  operations the UI thread made outside every zone after the frame's
  `end_frame`, where a host waits for the next frame: those of the
  wrapped `Io`, and `wait_for_events`, which `zui_app` records around
  the host's `zuiWait`.
- **A ring another thread took over** has a second `THRD`; the zones,
  I/O and awaits the thread before left open end there, so no call spans
  two threads. It missed its display frame when its work is longer than
  the display's frame interval. The trace does not record
  `Config.frame_interval_ns`, so the interval is its default, 16.667 ms.
- **Zone times** are the collector's cost subtracted: a zone's time
  loses the cost of each zone recorded inside it, and its own time also
  loses its children's time and its waits. The cost is the median of
  `COST`'s batches, with counters when the run read them.
- **Symbols** are read from the DWARF beside each ELF `MODS` names, by
  Zig's standard library, once per module. A module whose build id is
  not the one the run recorded was rebuilt since, and is refused: its
  addresses stay unnamed, and the report says why. An instruction in
  code inlined into a function counts for both: for the inlined
  function, as its own, and for the function compiled around it, at that
  function's last line before the inlined code. So a wait whose return
  address is the standard library's code inlined into the application's
  is named by the application's function. Source files under the working
  directory are named relative to it, and the standard library's from
  `std/`.

### The findings

Each finding's id is `<kind>:<function>@<file>:<line>`, so the same
finding has the same id in another run of code that did not move.
Findings are ranked by their time on the UI thread; the ones that cost
it nothing (limits, drops, loads in a region with no zone around them)
follow, in the order of the kinds below.

| Kind | Found when | Its cost, and what fixing it saves |
|---|---|---|
| `slow_zone` | a zone on the UI thread whose slowest call takes a quarter of the frame interval, or whose calls take a tenth of each frame on average | its own time; the time its calls spent beyond its median call, or half its time when every call is slow |
| `ui_thread_wait` | the UI thread awaited a task that ended after the await began, more than a hundredth of a frame in all; one finding for each call site, the first frame of the await's stack that is neither the standard library's nor the collector's | the time it waited; all of it |
| `cache_misses` | a zone whose own code, over a million instructions or more, misses the last-level cache 20 times per thousand instructions (with only L1 counted, 100), named with the region its sampled loads fell in most; or, with no zone, a region or global holding a quarter of the sampled loads, ten or more | the zone's own time on the UI thread; half of it |
| `hot_function` | a function with a twentieth of the samples itself, whose zone (one named as it is) runs four times a frame or more, and which no other finding's zone explains | its share of the UI thread's samples of its frames' work; half of it |
| `serial_io` | two reads on one thread, one after the other in one frame (a file opened, read and closed, then another), with no task started, run or awaited between them | the shorter of each pair, on the UI thread; the same |
| `limit_exceeded` | a `zui.Limit` a frame needed more of than its value | none |
| `limit_near` | a `zui.Limit`'s, or a collector's capacity's, high-water mark at nine tenths of its value or more | none |
| `collector_dropped` | a capacity of the collector that dropped anything | none |

A hot path is named a candidate for SIMD when it called nothing in any
sample of it, and the sampled loads it made came from at most two of its
instructions and stepped through memory by a common stride of 8 bytes or
more (the greatest common divisor of the distances between them).
Without precise loads, nothing is named a candidate.

## `query`

`zui-profile query <trace> <query> [--json]` answers one question over
the trace, as text or, with `--json`, in `report.json`'s shapes, so an
agent asks it rather than writing a script. Each query reads the trace
and analyzes it as `report` does.

| Query | Answers | JSON |
|---|---|---|
| `--top time [--limit <n>]` | the zones by total time and the functions by samples | `{"zones": [zone…], "functions": [function…]}` |
| `--top count [--limit <n>]` | the zones and functions by their calls | as `--top time` |
| `--top misses [--limit <n>]` | the zones by misses per thousand instructions, and where the sampled loads fell | `{"zones": [zone…], "misses_by_target": [target…]}` |
| `--top io [--limit <n>]` | the `Io`'s operations by time | `{"operations": [operation…]}` |
| `--top waits [--limit <n>]` | the waits by time, each with its call site and thread | `{"waits": [wait…]}` |
| `--zone <name>` | one zone or function: the distribution of its times, what calls it and what it calls (by its zones, or by the samples where no zone covers it), its counters | `{"name", "zones", "distribution", "callers", "calls", "function"}` |
| `--frames <from>-<to>` | each frame in the range: its work, whether it missed, its three slowest zones and its waits | `{"frames": [{"frame", "ms", "missed", "slowest_zones", "waits"}…]}` |
| `--explain-frame <n>` or `slowest` | everything frame `<n>`, or the slowest, did, in order: zones nested, I/O, waits, marks and samples, on every thread | `{"frame", "ms", "missed", "events": [{"at_ms", "kind", "thread", "name", "depth", "ms", "bytes", "location"}…]}` |
| `--compare <trace>` | this run against another: frame times and each zone, by `bench-compare`'s statistics | `{"against", "frames", "zones": [{"name", "thread", "pairs", "median_ratio", "lower", "upper", "change"}…], "not_judged"}` |

`--limit` is ten unless given. The questions an agent asks most are each
one query: the slowest frame and why, `--explain-frame slowest`; the
busiest function, `--top count`; the waits on the UI thread,
`--top waits`.

`--compare` pairs the two runs' frames by their number and each zone's
calls in their order, so it judges two runs of the same work, such as
one script replayed on two builds. For each it takes the median of the
ratios, this run's over the other's, with a bootstrap 95% confidence
interval of 10,000 resamples and a fixed seed, by `bench-compare`'s own
code, and calls a change only when the whole interval lies more than 2%
past 1: `slower`, `faster` or `none`. A zone with fewer than ten calls
in either run, or with less than a hundredth of the frames' work in
both, is listed as not judged, since a zone of a few microseconds moves
by more than the collector's error.

A query it does not know is refused with exit status 2:

```text
zui-profile: unknown query --slowest; the queries are --top, --zone, --frames, --explain-frame and --compare
```

and a trace it cannot read, with the messages of `report` and exit
status 1, as is a frame or a zone the trace does not have.

## `view`

`zui-profile view <trace>` writes `report.md` and `report.json` beside
the trace, as `report` does, then starts
`zui-profile-viewer <trace> <report.json>`, the
[profile viewer](../apps/profile/README.md) on the native host, and
exits with its status once it closes. It looks for the viewer beside its
own executable first, then on the `PATH`. Without it, it says so, with
the command to run once it is built (`zig build profile-viewer` in
`hosts/native/`), and exits with status 1.

An application built with `-Dzui-profile=true` starts `zui-profile view`
on its trace from `zui_profile.deinit` without waiting for it, when
`zui-profile` is on the `PATH`; otherwise it prints the command.

## `setup`

`setup` reads the machine's state and prints it:

- on Linux, Turbo Boost, from
  `/sys/devices/system/cpu/intel_pstate/no_turbo` or, without Intel's
  driver, `/sys/devices/system/cpu/cpufreq/boost`; each core's governor;
  and the power source, from `/sys/class/power_supply`, where a
  peripheral's battery, such as a wireless mouse's, does not count;
- on Windows, the active power plan, its boost mode (`PERFBOOSTMODE`)
  and its processor cap (`PROCTHROTTLEMAX`), through `powercfg`, and the
  power source.

Then it says what it would change and why: Turbo Boost off and the
`performance` governor on every core on Linux; on Windows, the High
performance plan made active, where the machine has it (the active plan
is changed where it does not), with boost off and the cap at 100%. On
battery, it says to run on mains, which it cannot switch itself. It
prints the commands it would run, `echo <value> | sudo tee <file>…` on
Linux, and the `powercfg` commands an elevated copy of `zui-profile`
would run on Windows, through Windows' consent prompt.

Before it asks, it writes the values it found to its restore file,
`$XDG_STATE_HOME/zui-profile/restore.json` (`~/.local/state` when unset)
or `%LOCALAPPDATA%\zui-profile\restore.json`. It changes nothing until
you answer `y` or `yes` at its prompt; any other answer, or the end of
its input, removes the file and changes nothing, and no option skips the
prompt. Once it has written, it reads every value again and says if one
did not take.

A machine already steady is left alone, with no restore file. Over an
unrestored file it refuses:

```text
zui-profile: the machine was set up on 2026-11-28 at 06:00 and not restored; run zui-profile restore first
```

The date and time are UTC, as the file records them.

It does not shield a core, take a hyperthread sibling offline or turn
address randomization off (`setarch -R`); those stay with you, as
[*Quieting the machine*](../docs/benchmarking.md#quieting-the-machine)
says.

Last, it lists what it cannot change and should be closed or paused:
each process that used more than a twentieth of a core while it watched
for a second, the compositor (Hyprland, KWin, Mutter, Weston, Sway and
others, by their process), each thermal zone within ten degrees of a
trip point that slows or stops the machine, and the CPU's thermal
throttling events since boot.

## `restore`

`restore` writes the saved values back through the same elevation, reads
each again, and removes the restore file once every one is back;
otherwise it keeps the file and names each value that differs. Without a
file it prints `zui-profile: nothing to restore` and exits with status
0\.

## The state, for the analyzer

`MachineState` in `src/machine_state.zig` is the state as a trace
records it. `MachineState.read(io, arena, root)` reads it, and
`steadiness()` gives each reason it is not steady: Turbo Boost on or
unknown, a governor other than `performance`, a battery;
`steadinessOfRun(at_start, at_end)` adds throttling during a run.
`report` flags a run from the state `MACH` recorded at `init`, the only
reading a trace holds, so throttling during the run is not yet one of
its reasons.

## Limits

- `report` reads symbols only from DWARF beside an ELF; on Windows it
  compiles and says the PDB is not read yet, and every address stays
  unnamed. Its reports there name the trace's zones, but no function,
  call site or global variable, and the tests that need a function's
  name skip there. A wait's call stack is recorded there, as it is on
  Linux, through Windows' own unwinding, so its call sites are
  addresses, unnamed until the PDB is read.
- The frame interval is the default 16.667 ms, since the trace does not
  record `Config.frame_interval_ns`.
- A global variable is named from the ELF's symbol table; a
  `threadlocal` is not named, since the trace does not record each
  thread's TLS block.
- `slow_close`, `slow_startup` and `deferrable_startup_work` come with
  `26-profile:08-startup-and-close`.
- On Windows it does not yet watch the processes or the thermal limits.
- A setting it cannot read, such as the governor of a core without
  cpufreq or Turbo Boost in a virtual machine, it cannot change; it says
  Turbo Boost is unknown, which leaves a run unsteady.
- The Windows path is checked by its parsing of `powercfg`'s output, on
  captured samples, and by one round trip on a Windows 11 machine.

## Development

Run from `profile/`:

| Command | What it does |
|---|---|
| `zig build` | build `zui-profile` into `zig-out/bin` |
| `zig build run -- report <trace>` | build and run it with the arguments after `--` |
| `zig build test` | run the tests: they run `tests/injected.zig`, a small application on zui built with the collector, under the profiler with a problem injected (a slow function, a blocking read on the UI thread, a cache-hostile loop, two reads in series, a frame near a limit) and check that each leads both reports with its source location, that the slowest frame, the busiest function and the UI thread's waits are each one query, and that `--compare` calls nothing between two runs of one build and calls the slow function made 30% slower. A test whose verdict rests on how long something took first retimes the fixture's trace onto a clock of its own (`src/test_clock.zig`), on which each of the fixture's zones and reads takes what the test charges it, so a loaded machine cannot change a verdict; the tests also set up and restore a directory laid out like a Linux machine's `/sys` and `/proc`, writing it with `tee` in place of `sudo tee`, and parse `powercfg`'s output |
| `zig build check` | compile `zui-profile`, the injected fixture and the tests without running them; add `-Dtarget=x86_64-windows` or `-Dtarget=aarch64-windows` to check Windows |
| `zig build fmt`, `zig build fmt-check` | format the sources, or fail if one is not formatted |

The package builds on core, by `.path`, for `zui_profile.format`, which
reads the trace, and for `bench-compare`'s statistics, so it takes
core's options (`-Dzui-debug`, `-Dzui-sanitize-thread`, `-Dzui-tracy`,
`-Dzui-profile`) and passes on each one given. The fixture uses
`zui_profile.Collector(true)`, so it records whether or not
`-Dzui-profile` is given. The tests that need what a machine may refuse
(counters, a wrapped `Io`'s concurrency) are skipped where the run lacks
it.
