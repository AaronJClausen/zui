## 16-defects:116-ci-job-headroom — CI's jobs fit their ten minutes with room to spare

A push that changes core, and the nightly full matrix, finish without a
job being stopped at its limit.

**Grounding** (read on 2026-12-27; times are whole jobs, whose limit is
600 s).

- Stopped at the limit, all of them while building or running core's
  tests but the last:
  `core: unit tests ReleaseSafe, shard 2 of 2 (ubuntu-latest)` in the
  push run 52168206030, and `core: tests (windows-latest)` in the push
  run 52003032663; in the nightly run 52104574968, ReleaseSafe's shard 2
  on macOS and shard 1 on Windows; in 51586504542, ReleaseFast's shard 2
  on macOS, ReleaseSafe's shard 2 on Windows, and
  `hosts/native: test ReleaseSafe, and the tour idle`, whose Weston
  session alone took 374 s to set up.
- Which shard is stopped changes from night to night, since many are
  close: in 52104574968 four more of core's jobs passed in 569 to 593 s.
- The same jobs on a push took 403 s (ReleaseSafe's shard 2) and 369 s
  (Windows) in run 51277260914.
- The full matrix runs with `use-cache: false`, so it compiles
  everything; `unit_test_shards` in `core/build.zig` split the tests
  into two shards by hand.
- No failing test was found in these jobs. Others were "not acquired by
  Runner", GitHub having no macOS machine free, which no change here
  mends: one job in each of the pushes 52168206030 and 52003032663, and
  three in the nightly run 51586504542.
- The logs hold no time for a module: `zig build` prints a summary only
  when asked. The times below are each compiler's CPU seconds, taken on
  the owner's machine from an empty cache on 2026-12-27.
- Running the tests is a few seconds of a shard; the rest is compiling,
  one thread for each binary. In ReleaseSafe, then ReleaseFast: zui 239
  and 226, `zui_widgets` 182 and 179, `zui_widgets_data` 108 and 111,
  `zui_testing` 98 and 100, `zui_app` 94 and 89, `zui_design` 61 and 63,
  `zui_debug` 52 and 55, `zui_wire` 43 and 65, `zui_widgets_views` 42
  and 43, `zui_appearance` 38 and 41, `zui_async` 32 and 32,
  `zui_reflect` 28 and 27, `zui_profile` 25 and 26, and the other
  thirteen 12 to 20 each. The two old shards were 550 and 696, and 540
  and 718.
- In Debug, cross-compiled: for macOS 491 in all, of which zui 97,
  `zui_widgets` 81, `zui_design` 54 and `zui_widgets_data` 43; for
  Windows 308, of which 62, 56, 34 and 28.
- `zig build` starts the binaries in random order. When zui's or
  `zui_widgets`' starts last, the job waits for it alone, which with the
  runners' own differences may be why ReleaseSafe's shard 1 on macOS
  built and ran in 261 s one night and 540 s another.
- zui's binary takes 5 GB to compile and `zui_widgets`' 4 GB, which side
  by side may not fit a macOS runner's memory.
- Weston's 374 s: Ubuntu's mirror served 72 MB of packages at 0.2 MB/s,
  over five minutes, where run 52104574968 fetched them in 3 s; the
  other sessions read took 23 to 37 s in all.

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

**Status.** Built, and waiting on CI. Neither box can be ticked before
the owner pushes.

*The shards.* There are three, chosen by a simulation of each shard's
binaries started in random order on a runner's cores, scaled by the jobs
in the five runs read. zui's binary is with four small ones,
`zui_widgets`' with small ones, and the rest are together. Moving a
binary between shards compiles nothing twice, so a shard costs only its
job's setup, 10 to 35 s. Two shards could be no better balanced: each
would keep one of the two long binaries and half of the rest. A fourth
would add two macOS jobs a night, of which GitHub already leaves some
unstarted, and save about 10 s on the longest job, since zui's binary
alone sets it. Core's Debug tests on Windows and macOS, and
ThreadSanitizer, run in two jobs each: shards 1 and 2, and shard 3 with
what else the job ran.

The time expected of each whole job, in seconds, at the average speed of
the runners seen:

| Job | Shard 1 | Shard 2 | Shard 3 |
|---|---|---|---|
| ReleaseSafe, Linux | 380 | 370 | 355 |
| ReleaseSafe, Windows | 440 | 425 | 405 |
| ReleaseSafe, macOS | 440 | 390 | 380 |
| ReleaseFast, Linux | 350 | 355 | 355 |
| ReleaseFast, 32-bit Linux | 390 | 395 | 390 |
| ReleaseFast, Windows | 380 | 380 | 380 |
| ReleaseFast, macOS | 465 | 430 | 435 |

| Job | Shards 1 and 2 | Shard 3 and the rest |
|---|---|---|
| Debug, Windows | 290 | 230 |
| Debug, macOS | 330 | 280 |
| ThreadSanitizer | 260 | 270 |

They are estimates. On the slowest runner seen, the same simulation puts
shard 1 at 500 to 560 s in ReleaseSafe and on macOS, and the other
ReleaseSafe shards at up to 505 s: under the limit, but over 480 s. If
CI shows that, the next step is to split zui's own test binary, which no
choice of shards shortens.

*Weston.* `.github/actions/wayland-session` keeps the packages in
`actions/cache`, by the runner's image, and installs them without the
mirror. The first job after GitHub changes the image still fetches them.
A restored package that does not install falls back to the mirror.

*Never started.* No workflow can show it without a job of its own:
GitHub gives a job stopped at its limit and one it never started the
same conclusion, `cancelled`, so `needs` cannot tell them apart. Such a
job would have to name every other and ask GitHub's API, to repeat what
the run's page and `gh run view` already say in the job's annotation.
`docs/development.md` says how to read it.

*Checked here.* The three shards run the same 1616 tests as the two did.
`apps/tour` in ReleaseSafe (488 s) and `draw` in ReleaseFast (490 s)
were over 480 s in 51586504542, and 387 and 308 s in 52104574968;
nothing here changes them.

*What remains.* The owner's look, a push, and then to check:

- that each whole job of the push, and of three full-matrix runs, took
  under 480 s, but for those annotated "not acquired by Runner";
- in a second run on the same runner image, that "Install the restored
  packages" ran and succeeded in the Weston jobs, and the step that
  names Wayland was skipped.
