## 01-measure:05-pinned-runs — Pinned runs, with the machine's state recorded

**Plan.** `bench --core <n>` pins to one core at a raised priority and
`--machine-json` records the machine; `bench-compare` builds unpinned,
then pins itself, records the state before every run, and warns when it
changes. **Done when:** a commit compared with itself, pinned and with
turbo off, is narrower than unpinned.

`core/bench/machine.zig` reads the power plan, `PROCTHROTTLEMAX`,
`PERFBOOSTMODE` and the clock on Windows, and the governor, turbo, the
core's siblings and `randomize_va_space` on Linux. `--require-quiet`
refuses to run with turbo on or another governor. README's *Quieting the
machine* gives the setup. On the i9-10900K under bare-metal Linux with
turbo off, `f099fd1` against itself over 10 rounds: intervals 1.74% wide
on average pinned (median 0.80%), against 10.65% unpinned (median 5.25%,
widest 78.7%); the clock read 3699 to 3700 MHz pinned. Windows reports
the base clock as the current one, so it cannot show boosting.

**Spec.** §20.3.
