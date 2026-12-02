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
