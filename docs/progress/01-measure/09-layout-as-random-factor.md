## 01-measure:09-layout-as-random-factor — Code and memory layout as a random factor

**Grounding.** In `06-text-and-layout:06-line-break-segmentation`, warm
text ran the same instructions as `c5b0401`, with the same simulated
misses, and measured +7.8%: Mytkowicz et al.'s layout bias, which one
build per commit treats as the truth.

**Plan.** Seeds that move the stack, the `Context`'s memory and the
code, with the rounds taking turns over several. **Done when:** a change
that only moves code is reported as within noise.

`ZUI_BENCH_LAYOUT_SEED` moves the stack down by up to 4 KiB in steps of
64 bytes and starts each `Context` at a multiple of 128 bytes inside an
allocation 4 KiB larger. `-Dbench-layout-seed` moves every function by
up to 4080 bytes in steps of 16, through module assembly LLVM emits
before any function (`nm`: exactly +48 and +1040 bytes).
`bench-compare --layouts <k>` (3) picks fresh seeds per comparison,
builds each side once per layout, all builds at once, and on Linux adds
0 to 4 KiB of environment padding; the bootstrap resamples layouts, then
rounds.

`06-text-and-layout:06-line-break-segmentation`'s variant was never
committed, so the case was built: a commit that only pads the code by
864 bytes. Run directly, four code shifts moved static-styled boxes from
103.9 to 107.8 µs, against 1.3% between repeats. With `--layouts 1`,
`bench-compare` called eight changes, static-styled boxes +2.6% (+2.5%
to +2.7%); with 3 layouts it called none (−1.0%, −2.7% to +2.7%), in 364
s with twelve builds. A commit against itself over 3 layouts calls
nothing, its intervals 0.52% wide on average. The price is honest width:
in the layout-sensitive scenes, a real change under about 2% is no
longer called.

**Spec.** §20.3.
