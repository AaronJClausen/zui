## 16-defects:32-windows-profile-tests — profile's tests that name functions fail on Windows

**Grounding** (at `0f14247`). On Windows 11, `zig build test` in
`profile/` passes 32 tests, skips 13 and fails 3: "a blocking read on
the UI thread leads both reports with the call site of its await"
(`profile/src/analyzer_tests.zig:169`), "a module rebuilt since the run
is refused, and the reports say why" (`:342`) and "the waits on the UI
thread are one query: --top waits" (`profile/src/query_tests.zig:135`,
failing at `:144`, which expects `awaitTideReport`). `report` reads
symbols only from DWARF beside an ELF, and on Windows says the PDB is
not read yet (`profile/README.md`, *Limits*), so every address stays
unnamed and each test's expected name is missing. CI runs `profile`'s
tests on Linux alone, so nothing caught it.

**Plan.** Either read the PDB's public symbols and line table, so
`report` names functions on Windows as it does on Linux, or until then
have each test that needs a name skip on Windows with the reason, as the
tests of counters and sampling skip, and say so in the README's
*Limits*. Which comes first is the item's to settle with the owner.

**Done when.**

- [ ] `zig build test` in `profile/` passes on Windows, every test that
  cannot run there skipped with its reason
- [x] `profile/README.md`'s *Limits* says what Windows' reports name

**Waits for** nothing.

**Spec.** The profiler's section of §19.

**Status.** Opened 2026-12-01 from the hand-run gate on Windows. The
owner chose to skip, not to read the PDB. The three tests that failed
and the test of a function no zone marks skip where `symbols.supported`
is false, which is also what makes `report` refuse with "the PDB is not
read yet"; the README's *Limits* says what Windows' reports name.
Linux's count of passing tests is unchanged. What remains is a run of
`zig build test` in `profile/` on Windows.
