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

**Status.** Not started. Opened 2026-12-13.
