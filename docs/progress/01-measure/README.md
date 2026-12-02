# 01-measure: Measure

Stage 1 of SPEC.md §21: instruction counts in CI, with simulated cache
and branch misses; the tracer contract; comparisons of two commits
pinned, one scenario at a time in a shuffled order, over several code
and memory layouts, judged by confidence intervals against a calibrated
noise band; hardware counters; results that record their machine.

**Done when:** counts repeat exactly between runners; an off tracer
leaves them unchanged; a commit compared with itself calls nothing, and
a change that only moves code is not called.

**Status.** Done. `01-measure:01-bench-compare` and
`01-measure:02-startup-benchmarks` landed in release 0.6, before stage 1
was named; `01-measure:03-instruction-counts-in-ci` and
`01-measure:04-tracer-contract` were stage 1. The rest came after stage
7: `08-effects:01-gradients-shadows-glow`'s first slice (`80db29e`, on
`wip/g1-gradients-shadows-and-glow`) passed every test but ran 5.5% more
instructions in the box tree's declaration and 7.7% more in the wide
tree's, scenes that draw no effect. Rather than build stage 8 on that,
the work turned to the measurements and the code under it: benchmarks
that could judge a change of a few percent (`01-measure:05-pinned-runs`
to `01-measure:11-across-systems-and-hardware`, planned in
`docs/plans/benchmarking.md` as B1 to B8) and the data-oriented design
audit's findings (`06-text-and-layout:14-layer-sort` to
`06-text-and-layout:20-text-commands-point-at-style`). With these done,
stage 8 resumed.

## Items

| Item | Status |
|---|---|
| `01-measure:01-bench-compare` `zig build bench-compare -- <ref>` | done |
| `01-measure:02-startup-benchmarks` Startup benchmarks | done |
| `01-measure:03-instruction-counts-in-ci` Instruction counts in CI | done |
| `01-measure:04-tracer-contract` The tracer contract | done |
| `01-measure:05-pinned-runs` Pinned runs, with the machine's state recorded | done |
| `01-measure:06-confidence-intervals` Confidence intervals and a measured noise floor | done |
| `01-measure:07-shuffled-scenarios` Each scenario on its own, in a shuffled order | done |
| `01-measure:08-hardware-counters` Hardware counters per phase | done |
| `01-measure:09-layout-as-random-factor` Code and memory layout as a random factor | done |
| `01-measure:10-simulated-misses` Simulated cache and branch misses in `counts` | done |
| `01-measure:11-across-systems-and-hardware` Measuring across operating systems and hardware | done |
