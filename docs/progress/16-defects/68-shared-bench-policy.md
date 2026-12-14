## 16-defects:68-shared-bench-policy — Core and draw measure by one policy

The two Callgrind gates are copies, draw takes p95 another way than
core, and the bench and the profiler read `/sys` differently, the bench
panicking on a malformed range.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
findings 6 and 7: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's findings 6 and 7.

**Plan.** Items 16 to 18 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, in their
order, each a commit.

**Done when.**

- [ ] one module holds the Callgrind gate, and `counts -- --compare`
  gives the same counts in `core/` and `draw/`
- [ ] draw's benchmarks use `zui_bench_statistics`; the bench reads
  `/sys` through `zui_profile`'s parsers (the owner's decision of
  2026-12-13), which have tests

**Waits for** `16-defects:66-shared-build-helpers`.

**Spec.** §20.2.

**Status.** Done 2026-12-14, plan items 16 to 18 of
`SEAM-PLAN-2026-12-13-a61d5d3a.md`. `zig build counts -- --compare`
against counts taken at `504726f` passes in `core/` and `draw/`, every
instruction count +0.00% (`4096 boxes, depth 8, build` 176,876,
`1000 texts, warm caches, build` 1,110,741); `zig build bench` runs in
both, and the machine report reads this machine's 20 CPUs, 10 cores and
32 KiB, 256 KiB and 20 MiB caches. Opened 2026-12-13. Plan item 16 is
built: `core/bench/callgrind_counts.zig`, the module
`zui_bench_callgrind_counts`, holds the Callgrind gate's frames,
tolerance, cache geometry, the count under Callgrind, the JSON writer,
the comparison and a `main` generic over a package's scenarios and
phases, with unit tests in `test-unit-1`; core's and draw's `counts.zig`
keep only their scenarios, phases and `runCounted`, and both name the
gating count `can_fail_compare`. Plan item 17 is built: `Spread` is in
`zui_bench_statistics`, and draw's bench takes its fastest, median and
p95 from it, so its p95 is core's percentile; `pinAndRaisePriority` and
the `--core` argument are in `core/bench/machine.zig` for both
benchmarks; `report.zig`'s and `compare.zig`'s counter suffixes are
derived from `counters.Event`, with a test in `test-unit-1`. Plan item
18 is built: `zui_profile.machine` exports pure parsers of `/sys` text
and of CPUID's brand (`parsePresentCpus`, `parseCacheSize`,
`isFirstSibling`, `CacheSizes.include`, `brandFromCpuidLeaves`), tested
on literal text in `test-unit-1`; profile's readers and the bench's
Linux reader both use them, the bench counting cores and caches as
profile does, its own `cpuid` and `linuxPresentCpus` gone. A reversed
range such as `5-3` now reads as unknown in both, where profile gave 1
and the bench panicked. Baseline (item 01 of the plan, 2026-12-13, at
`e924cd7`): `zig build counts -- --json` in `core/` and `draw/`; after
items 02 to 09 landed, `--compare` against it was +0.00% on every
scenario (`4096 boxes, depth 8, build` 176,875 and
`1000 texts, warm caches, build` 1,110,741 in draw).
