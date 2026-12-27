## 16-defects:116-ci-job-headroom — CI's jobs fit their ten minutes with room to spare

A push that changes core, and the nightly full matrix, finish without a
job being stopped at its limit.

**Grounding** (read on 2026-12-27; times are whole jobs, whose limit is
600 s).

- Stopped at the limit, all of them while running core's tests but the
  last: `core: unit tests ReleaseSafe, shard 2 of 2 (ubuntu-latest)` in
  the push run 52168206030, and `core: tests (windows-latest)` in the
  push run 52003032663; in the nightly run 52104574968, ReleaseSafe's
  shard 2 on macOS and shard 1 on Windows; in 51586504542, ReleaseFast's
  shard 2 on macOS, ReleaseSafe's shard 2 on Windows, and
  `hosts/native: test ReleaseSafe, and the tour idle`, whose Weston
  session alone took 374 s to set up.
- Which shard is stopped changes from night to night, since many are
  close: in 52104574968 four more of core's jobs passed in 569 to 593 s.
- The same jobs on a push took 403 s (ReleaseSafe's shard 2) and 369 s
  (Windows) in run 51277260914.
- The full matrix runs with `use-cache: false`, so it compiles
  everything; `core/build.zig:461` splits the tests into two shards by
  hand.
- No failing test was found in these jobs. Others were "not acquired by
  Runner", GitHub having no macOS machine free, which no change here
  mends.

**Plan.**

- Measure first: each shard's compile and run times for each module, on
  each OS, from the build's own summary.
- Weigh a third shard, or shards balanced by what was measured, against
  what a release build of a test compiles twice; find why Weston's setup
  took 374 s, and cache what it installs.
- A job GitHub never started should read apart from one that failed.
- No limit is raised, and nothing leaves the matrix.

**Done when.**

- [ ] every job of three full-matrix runs that did run took under 480 s
- [ ] so did every job of a push that changes core

**Waits for** nothing. `16-defects:30-windows-runner-exit`, which needs
three full-matrix runs that pass core's Windows shards, gains from it.

**Spec.** None.

**Status.** Not started.
