# Plan: benchmarks that can be trusted

Why zui's benchmarks were rebuilt after stage 7 (2026-12). The plan's
steps B1 to B7 are items in `docs/progress/01-measure/README.md`, where
their measurements are recorded. B8 is
`13-later:02-dedicated-benchmark-machine`, still open.

## Where error got in at `db4ea4d`

- **The machine was not controlled.** Nothing set affinity, priority,
  the power plan or turbo. The i9-10900K boosts with its temperature.
- **Layout bias was seen but not handled.** Warm text measured +7.8% on
  the same instructions as `c5b0401`
  (`06-text-and-layout:06-line-break-segmentation`), and aligning one
  function moved another scenario by 2.8%. Mytkowicz et al. measured the
  same effect. `bench-compare` measured one layout per commit.
- **Nothing sat between instructions and nanoseconds.** Instruction
  counts cannot show memory or vectorization changes. Hardware counters
  can.
- **The statistics were thin.**
  - The "middle half" of 10 rounds is not a confidence interval.
  - The 2% threshold was calibrated by hand, once.
  - `bench --compare` judged one run against a 10% tolerance.
  - Scenarios ran in a fixed order, and most scenes repeated identical
    frames.
  - The Windows clock resolves 0.1 µs, 0.7% of a 15 µs declaration.
- **Results did not say where they came from.** No OS, CPU, clock speed
  or power setting was recorded with a number.

## Goals

- A commit compared with itself calls nothing faster or slower, with a
  noise band small enough to see a 1% change in the main scenarios.
- A change whose only effect is code layout is reported as within noise.
- Each result records the machine it came from, so results from Windows,
  Linux and macOS, and from x86-64 and ARM, can be compared.
- Memory and vectorization work is measured by cycles and misses, not
  only instructions.
- Every command, test and CI job still finishes within 10 minutes.

## Sources

- [Google Benchmark: Reducing Variance](https://chromium.googlesource.com/external/github.com/google/benchmark/+/7d8c59a/docs/reducing_variance.md)
- [LLVM: Benchmarking tips](https://llvm.googlesource.com/llvm/+/refs/heads/master/docs/Benchmarking.rst)
- [Mytkowicz et al., Producing Wrong Data Without Doing Anything Obviously Wrong! (ASPLOS 2009)](https://huang.isis.vanderbilt.edu/cs8395/readings/producing-wrong-data.pdf)
- [Curtsinger and Berger, STABILIZER: Statistically Sound Performance Evaluation (ASPLOS 2013)](https://people.cs.umass.edu/~emery/pubs/stabilizer-asplos13.pdf)
- [Chen, Revels and Edelman, Robust benchmarking in noisy environments](https://arxiv.org/pdf/1608.04295)
- [Kalibera and Jones, Rigorous Benchmarking in Reasonable Time](https://kar.kent.ac.uk/id/document/3127886),
  and
  [Quantifying Performance Changes with Effect Size Confidence Intervals](https://pdf.arxiv.org/pdf/2007.10899)
- [poop](https://raw.githubusercontent.com/andrewrk/poop/main/README.md),
  and [its macOS fork](https://codeberg.org/kubkon/poop)
- [CodSpeed: CPU simulation and regression causes](https://codspeed.io/docs/instruments/cpu/regression-causes)
- [Hardware counters under WSL2 and Hyper-V](https://github.com/rr-debugger/rr/issues/2506),
  and
  [Microsoft: Hyper-V performance monitoring hardware](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/manage/performance-monitoring-hardware)
