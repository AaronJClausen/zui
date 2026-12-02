## 01-measure:08-hardware-counters — Hardware counters per phase

**Plan.** Cycles, instructions, branch misses, L1D read misses and
last-level misses for each phase, through `perf_event_open`. **Done
when:** on bare-metal Linux, cycles compared with themselves give a
noise band well under nanoseconds'.

`bench --counters` opens one group of the five events, user mode only,
refuses multiplexed counts, and keeps each event's fewest per frame
under keys beside the times;
`bench-compare --metric cycles|instructions` compares them. The box
tree's declaration: 440,424 instructions in 216,504 cycles, 58.5 µs at
3.7 GHz against 58.7 µs timed.

Closed by the owner without the gain the *Done when* expected. With
turbo off, cycles and nanoseconds are one measurement. With turbo on
(`abd12ce` against itself, 100 rounds over 3 layouts), the intervals
reached a median 0.30% from no change in both: each time is a pinned
run's fastest frame, which runs at the top clock either way. The
counters stay for explaining a change, since instructions against cycles
tells more work from more waiting, and nanoseconds stay the default.

Not built: reading the counters through `rdpmc`, which matters less than
planned, since user-mode counting already leaves the `ioctl`s out.

**Spec.** §20.3.
