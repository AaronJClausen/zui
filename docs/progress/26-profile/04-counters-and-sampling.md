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
