## 16-defects:60-shared-counting-allocator — One counting allocator for every benchmark and test

Five files define the same allocator that counts allocations, to check
that nothing allocates after `init`.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `CountingAllocator` is declared in `core/bench/bench.zig:242`,
  `draw/bench/bench.zig:74`, `draw/bench/reference.zig:119`,
  `draw/bench/vector.zig:242` and `apps/profile/src/tests.zig:52`.

**Plan.** First compare the five: confirm they count the same things.
Then export one from `zui_testing`, which every one of these packages
can import, and delete the copies, keeping any difference a caller needs
as an option.

**Done when.**

- [ ] one `CountingAllocator` is declared in the repository
- [ ] `zig build bench` in core and draw, `bench-vector` and
  `bench-reference` in draw, and `zig build test` in `apps/profile/`
  still fail on an allocation after `init` and pass without one

**Waits for** nothing.

**Spec.** §20.2.

**Status.** Done: the five copies, and a sixth in
`hosts/native/examples/profile_viewer.zig`, counted the same things,
allocations, resizes and remaps; one `zui_testing.CountingAllocator`
(`allocations`, `bytes_allocated`) replaces them, imported by the
benchmarks at ReleaseFast, and a test in `core/zui_testing/tests.zig`
pins what it counts. `zig build bench` in core and draw, `bench-vector`
and `bench-reference` in draw, and `zig build test` in `apps/profile/`
pass with nothing allocated after `init`.
