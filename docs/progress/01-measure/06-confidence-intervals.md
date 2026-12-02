## 01-measure:06-confidence-intervals — Confidence intervals and a measured noise floor

**Grounding.** `01-measure:01-bench-compare`'s middle half of 10 ratios
is no confidence interval, and its 2% threshold was set by hand once.

**Plan.** A bootstrap interval of the median ratio, a noise band
measured per machine, rounds until the interval is narrow enough. **Done
when:** a commit compared with itself gives intervals that all contain
zero, and `01-measure:01-bench-compare`'s store-forwarding stall is
still called faster.

`core/bench/statistics.zig` holds the bootstrap (a fixed seed, 10,000
resamples, two-stage for `01-measure:09-layout-as-random-factor`'s
layouts) and a test for two clusters of frames, which `bench` warns
about, beside each phase's p95. `bench-compare --calibrate` compares a
commit with itself and saves each time's band by machine fingerprint;
without one, a band is 2%. A change is called only when its whole
interval lies beyond its band. Rounds continue until each interval is
under `--target-width` (1%) or `--time-budget` (420 s) is spent.
`bench --compare` is removed.

`--calibrate` at `468ffc8` (61 rounds, turbo on, pinned) called nothing,
with bands of 0.5% to 0.9%; 29 of 30 intervals contained zero.
`946405e~1` to `946405e` is still called faster: the box tree's
declaration −27.4% (−27.5% to −27.4%). On Windows the 0.1 µs clock keeps
small scenes' intervals in whole steps, so rounds there rarely stop
early.

**Spec.** §20.3.
