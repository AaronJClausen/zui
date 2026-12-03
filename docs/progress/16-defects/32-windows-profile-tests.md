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

- [x] `zig build test` in `profile/` passes on Windows, every test that
  cannot run there skipped with its reason
- [x] `profile/README.md`'s *Limits* says what Windows' reports name

**Waits for** nothing.

**Spec.** The profiler's section of §19.

**Status.** Done 2026-12-03. Opened 2026-12-01 from the hand-run gate on Windows. The
owner chose to skip, not to read the PDB. The three tests that failed
and the test of a function no zone marks skip where `symbols.supported`
is false, which is also what makes `report` refuse with "the PDB is not
read yet"; the README's *Limits* says what Windows' reports name.
Linux's count of passing tests is unchanged. Running it on Windows then
showed a fourth failure, "threads of an Io's pool that come and go, many
more than the rings, all record, and nothing is dropped"
(`profile/src/analyzer_tests.zig:192`): "collector dropped 40 past
wait_frames", every one of its 40 awaits. Windows on x86-64 keeps its
frame pointer at an offset into the frame, so the collector did not walk
a wait's stack there and counted each wait as cut short, which its limit
row reports as a drop, though nothing was deeper than `wait_frames`. The
owner chose to fix the collector, not skip the test. `recordCallStack`
now captures a wait's stack on Windows (x86-64 and aarch64) with
`RtlCaptureStackBackTrace` into a stack buffer of 41 entries, and keeps
from the wrapped function's return address outward, which
`beginAwait` now takes beside the frame address (the walk of frame
pointers on other targets is unchanged), so the same records are written
on every system whatever the recorder's inlining. A platform that cannot
walk frames no longer counts its waits as cut short, and
`Collector.can_walk_frames` is the one public definition, which
`io_tests.zig` and `counters_tests.zig` use. Two tests are new: one
pins a wait's first address to where the wrapped await returns to, and
one that a wait deeper than `wait_frames` is counted as cut short. On
Windows, `zig build test` in `profile/` passes 35 and skips 16, none
fails (it passed 34, skipped 16 and failed 1 before this); core's
`test-unit-1` passes in Debug, and the `await` and `wait` tests in
ReleaseFast and ReleaseSafe, and `zig build check` passes for
x86_64-windows, aarch64-windows, x86-windows, x86_64-linux and
aarch64-macos. The Linux counts are not run here.

**Changes.** The plan widened from skipping the tests that need a name to
walking a wait's stack on Windows as well, at the owner's choice: the
fourth failure was not a missing name but the collector's own accounting
(an unwalkable platform counted as a drop), so skipping the test would
have hidden a defect in `core/zui_profile/`, which the item now edits.
The reports on Windows still name no function until the PDB is read.
