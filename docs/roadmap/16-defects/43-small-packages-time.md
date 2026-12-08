## 16-defects:43-small-packages-time — The small packages' CI job fits its ten minutes cold

**Grounding** (at `14311a04`). CI run 47958531169, the first of its UTC
day, so with a cold cache, cancelled `packages-small` (`ci.yml:307`) at
its limit, 616 s in. It ran `text/truetype`, `gpu`, `gpu/webgl`,
`themes`, `examples`, `renderers/webgl`, `profile` and `apps/profile`:
`test-all` from 00:59:47 to 01:04:46 (299 s), `check-all` 10 s,
`check-all -Dtarget=x86_64-windows` 261 s, and the macOS check was cut
off after 35 s. With a warm cache and fewer packages the job took 64 s
the same day.

**Measured.** On this machine, Debug, `taskset -c 0-3` for four cores,
the global cache empty and each package's `.zig-cache` deleted before
its first step, in seconds. A package's steps ran one after another, as
a job's do; native `check` follows `test` and so mostly reuses its
compile.

| Package | `test` | `check` | `check` Windows | `check` macOS | Sum |
|---|---|---|---|---|---|
| `text/glyphs` | 4.5 | 0.3 | 4.5 | 4.8 | 14 |
| `text/fonts` | 1.6 | 0.1 | 2.1 | 2.1 | 6 |
| `text/truetype` | 4.4 | 0.4 | 3.0 | 3.1 | 11 |
| `gpu` | 6.0 | 3.5 | 6.0 | 6.2 | 22 |
| `gpu/webgl` | 3.4 | 3.5 | 2.9 | 3.0 | 13 |
| `themes` | 167 | 0 | 167 | 167 to 234 | 500 to 570 |
| `examples` | 8.3 | 0.1 | 6.0 | 6.5 | 21 |
| `renderers/webgl` | 27.6 | 4.6 | 8.1 | 8.7 | 49 |
| `profile` | 24.6 | 2.8 | 25.7 | 18.8 | 72 |
| `apps/profile` | 15.0 | 2.5 | 17.6 | 13.8 | 49 |

`themes` is the whole of it: its `design_tests` (`src/tests.zig`)
compile on one thread for about 160 s, the same for each target, while
every other package of the job costs under a minute, and the nine
together 257 s in a row. The runner's times against these, from the
cancelled run: `test-all` 299 s against 167 s, the Windows check 261 s
against 167 s, so a factor of 1.6 to 1.8. The other nine packages run
side by side from the root, and as one job, on four cores, took
`test-all` 25 s, `check-all` 5 s and the two cross checks 17 s and 19 s.

Left in one job, `themes` alone is three compiles of 167 s each, 500 s
here and about 850 s on the runner. Its tests and its two cross checks
share nothing, so run at once on four cores they took 188 s here, with
the three builds sharing one root and one `themes/.zig-cache`, all
passing.

**Plan.** `themes` leaves `packages-small` for a job of its own,
`packages-themes`, whose list `changes` gives it. That job runs
`test-all` and the two cross `check-all` steps side by side, waits for
each and fails if any did, then runs the native `check-all`, which the
tests' compile already holds. `docs/development.md` and CLAUDE.md's CI
row count four jobs of the pure packages. The faster fix is in
`themes/`, in what `design_tests` evaluates; it was not made here, since
`themes/` is outside this item.

**Done when.**

- [x] every package `packages-small` held is tested and checked for
  Linux, Windows and macOS by exactly one job, and `.github/scripts`'
  tests pass
- [x] `local_ci.py --all --list` reads the workflow and lists the new
  job
- [x] cold, each job is estimated at 7 minutes or less: the small
  packages 66 s here, about 2 minutes on the runner with its setup;
  `themes` 188 s here, about 340 s on the runner, with its setup and
  `check-all` about 6.5 minutes
- [ ] a cold run on GitHub, the first of a UTC day, has both jobs under
  10 minutes

**Waits for** nothing.

**Spec.** None.

**Status.** Built and measured here; waiting on CI for its last box. In
run 47981155978, on 2026-12-08, `themes: tests and checks` started with
no cache and took 6 minutes 4 s; the small packages took 1 minute 58 s,
but with a cache, so a cold run of theirs is still to be read. Read the
first run of a UTC day: `themes: tests and checks` is the one near its
limit, estimated at 6.5 minutes, and if the runner's three side-by-side
compiles slow each other past 10, the remedy is `themes/`' compile time,
or one job for each of its three builds.

The out-of-scope job `apps/tour: tests and checks`, 505 s in the same
run, measured the same way (`test-all` 143 s, native `check-all` 36 s,
Windows 77 s, macOS 90 s, 346 s in all, a factor of 1.5 to the runner):
`test-all` is mostly a Debug test binary running at full CPU for about
100 s, not compiling. A cheap partial fix is to run the two cross
`check-all` steps side by side as `packages-themes` does, which takes
about 80 s here, 120 s on the runner, out of the job; a larger one is in
what the tour's tests run.
