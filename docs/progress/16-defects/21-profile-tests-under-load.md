## 16-defects:21-profile-tests-under-load — profile's tests judge timings of their own, not the machine's

`profile`'s tests pass on a machine as busy as `test-all` side by side
makes it, so `test-all` need not run its packages one at a time for
them.

**Grounding** (at `2a76469`). The tests run the fixture,
`profile/tests/injected.zig`, under the collector and analyze the trace
it wrote. The fixture spins on the wall clock (`spinFor`,
`injected.zig:136-139`), and the collector stamps zones with the real
clock (`core/zui_profile/clock.zig:11`, `rdtsc` or monotonic), so a 500
µs `planBerths` spin pre-empted on a loaded machine is recorded as
several ms and reported. Three tests failed when `test-all` ran packages
side by side: `analyzer_tests.zig:127`, which printed "a clean run found
slow_zone:planBerths@injected.zig:142"; `:181`, whose packed loop must
count under 20 last-level misses per thousand instructions (`:189`); and
`query_tests.zig:80`, which wants the slowest frame to be one of
`chartCourse`'s. Others judge timings the same way: `chartCourse`'s 11
to 20 ms (`analyzer_tests.zig:149`) and median (`query_tests.zig:150`),
`--compare`'s ratios (`:177`, `:202`), the lead of every test that
expects an injected problem to rank first, which a slow `planBerths`
outranks, and the rebuilt module's lead (`analyzer_tests.zig:360`).
Reproduced here before the fix, with two busy loops a core:
`--explain-frame slowest` failed 1 run in 3.

**Plan.** A test whose verdict rests on time retimes the recorded trace
onto a clock it sets before analyzing it, rather than judging the
machine's. Each thread's records keep their order, and across threads
the order the run gave them; every zone and read the test names takes
what it is charged, every other record a step of 1 µs after its thread's
last, and a thread never stamps behind another's latest record, so a
wait spans what it waited for. The collector's measured cost and the
calibration are rewritten to match. Where a verdict rests on hardware
counters as well, the clock charges them too. The fixture's runs stay
real for what they check of the recording: zones, source locations,
capabilities, call stacks, samples and I/O.

**Done when.**

- [x] no test of `profile` judges a duration or a count it did not
  choose, and none was skipped or had a bound widened
- [x] `zig build test` in `profile/` passes 3 runs in 3 with every core
  busy, in Debug, and once in ReleaseSafe
- [x] `test-all` runs its packages side by side, and `zig build gate`
  passes so three times in a row

**Waits for** nothing.

**Spec.** None.

**Status.** Done, with `16-defects:29-sampled-loads-under-load`, which
fixed the last test to fail side by side: `test-all` runs its packages
side by side, and the gate passed three times in a row, its times under
that item. `profile/src/test_clock.zig` retimes a trace onto a `Clock`,
charging the fixture's zones and reads what they spin or read for
(`planBerths` 500 µs, `chartCourse` 12 ms, `sumTideTable` 200 µs, each
`fileReadPositional` 2 ms). The clean run, the slow function, the
blocking read, the cache-hostile loop, the run without counters, the
serial reads, the rebuilt module, `--explain-frame`, `--top time`,
`--zone` and `--compare` are judged on it; the slow function now costs
exactly 12 ms a call, and its median exactly 12,000 µs. The packed
loop's test is now "a loop counted just under 20 last-level misses per
thousand instructions is no finding", on counters the clock charges
(19.99), and its zone's rate shows the collector recorded counters at
the zone's ends. `--compare` judges runs whose charges vary by 1% from
seeds of their own, the slower `chartCourse` charged 30% more, so the
fixture's `--slowdown-percent` is gone. The cache-hostile loop keeps the
counters it read, which load only raises. Measured here: 48 tests in 3
runs of 3 with 40 busy loops on 20 cores, which failed 1 run in 3
before; ReleaseSafe once. The side-by-side `test-all` trial failed, so
`test-all` still runs one package at a time. With `core/src/id.zig`
changed so the gate reaches every package, the gate passed in 384 s one
package at a time, `test-all` 169 s of it, after a warm run of 386 s.
Side by side, its first run failed in 317 s, `test-all` 103 s, in
`hosts/native`: `x11_conformance`'s "on X11 an owner's INCR transfer is
read in chunks, and one past the bound is cut at a character, the rest
counted as left out" got an empty reply in place of the 20,001
characters (`hosts/native/linux/x11_conformance.zig:819`), the flake
under load found by `16-defects:20-pipeline-in-stages`. `profile` and
the other 15 packages passed. Retried side by side once
`16-defects:22-x11-incr-clipboard-race` had landed: two runs passed, in
323 s with `test-all` 104 s and in 317 s with `test-all` 103 s, and the
third failed in 319 s, `test-all` 104 s, in `core`: `zui_profile`'s "a
loop striding across a large array misses the last-level cache far more
often than the same loads from a packed one"
(`core/zui_profile/counters_tests.zig:219`, `:245`) sampled no loads at
all, "0 in the large array, 0 in the packed one". `profile`,
`hosts/native` and the other 14 packages passed.
