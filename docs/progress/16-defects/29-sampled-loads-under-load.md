## 16-defects:29-sampled-loads-under-load — core's sampled-loads test holds on a loaded machine

`test-all` runs its packages side by side only once no test's verdict
depends on the machine being otherwise idle.

**Grounding** (at `60b33ed`, found by `16-defects:21`'s trial). Of three
runs of `zig build gate -- --base HEAD` after a one-line change to
`core/src/id.zig`, with `test-all` set to `.side_by_side`, two passed
(323 s and 317 s, `test-all` 104 s and 103 s, against 384 s and 169 s
one package at a time) and the third failed in `core`'s `test-unit-1`:
"a loop striding across a large array misses the last-level cache far
more often than the same loads from a packed one"
(`core/zui_profile/counters_tests.zig:167-220`) printed
`loads sampled: 0 in the large array, 0 in the packed one` and failed in
`expectLoadsInTheLargeArray` (`:224-251`), which asks for at least one
precise load sample in the large array, and more there than in the
packed one. With the other packages' tests running beside it, the run
recorded no load sample at all.

**Plan.** Find why the run sampled no load under load: the sampling
period against the loop's length, samples dropped or throttled by the
kernel when other processes count too, or the sampling window ending
before the loop's loads are read back. Make the test's verdict hold
under any load without loosening its bounds (a loop long enough for the
sampling period at any load, a bounded wait for the samples, or a
verdict on samples the test feeds), then retry `16-defects:21`'s trial:
three side-by-side gate runs, each under `timeout 600`.

**Done when.**

- [x] the test passes 3 runs in 3 with every core busy, and its bounds
  are unchanged
- [x] three side-by-side gate runs pass, and `test-all` runs its
  packages side by side, its description, `PackagesRun`'s doc comment
  and `docs/development.md` saying so

**Waits for** nothing.

**Spec.** None.

**Status.** Done. Neither the loop's length nor the sampling period was
the cause, and no sample was lost: the loads ring held no `LOST`,
`LOST_SAMPLES` or `THROTTLE` record, and the test's thread opened its
events unrefused. On this machine (kernel 7.2, an i9-10900K, Comet Lake)
the precise-loads event, on the processor all the time it was enabled,
counted no load at all, read back as a count of 0 over runs of 60 to 180
ms, and fresh events in new runs counted none for up to 5 s, while other
processes' collectors and compiles loaded the machine; busy loops alone
never did it (40 of 40 runs, then 10 of 10, passed with 40 on 20 cores),
nor did `perf record` of the same event beside them. Reproduced with 16
loops of the test's own binary and 20 busy loops: 3 failures in 15, 4 in
12\. The collector now says so: at `deinit` it reads each thread's
precise loads but the writer's, and when they ran and counted no load,
`CAPS` is written again before `END `, `precise_loads` lacking "the
processor counted no load slower than 30 cycles", as when the kernel
refuses the event (`perf_events.LoadsTally`, with a test of its own;
`zui-profile` already reads the last `CAPS`). The two sampled-loads
tests record their run again for up to 1 s while no load was sampled in
either array, then judge the last run on bounds unchanged, or print
"precise loads not checked" with the reason. Measured here under the
same contention: 40 runs in 40 passed, 6 of them not checking precise
loads; 3 in 3 with 40 busy loops and 3 in 3 idle, each checked.
`test-all` runs its packages side by side. With `core/src/id.zig`
changed so the gate reached all 17 packages, three gates passed in a
row: 346 s with `test-all` 107 s, its checks compiled afresh, then 103 s
and 104 s, warm, with `test-all` 102 s and 103 s, against 384 s and 169
s one package at a time.
