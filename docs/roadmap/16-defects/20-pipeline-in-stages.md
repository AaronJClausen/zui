## 16-defects:20-pipeline-in-stages — A pipeline that runs each check once, at the stage that can catch it

A push is checked in minutes, and nothing is checked twice: each check
runs at the cheapest stage that can catch what it exists to catch, the
check before a push fits its own limit, and no workflow or document
names what the code can list.

**Grounding** (at `c93dd25`, from `PIPELINE-AUDIT-2026-11-29-c93dd25.md`
§3 and §4, an audit that read the workflows, the hooks, every build
file, GitHub's record of the last 40 runs and local CI's logs, and ran
nothing).

- **F-01, F-02: every check, everywhere, on every push.** A push that
  reaches core starts 96 jobs (`.github/workflows/ci.yml`), 50 nine days
  before, and uses 108 to 220 runner-minutes. GitHub runs 20 at once, so
  the run takes 8 to 15 minutes, and a job waits 159 to 274 s on average
  before it starts. Core's 19 test binaries are compiled 16 times in one
  run, and the 256 compile-error cases run 4 times.
- **F-03, F-04: the check before a push is CI again, and does not fit.**
  `.githooks/pre-push:21` runs `tools/ci/local_ci.py` under
  `timeout 600`; after a core change it needs about 1,100 s, and on
  2026-11-29 it was stopped at the limit with about 15 legs never
  started. It runs no test of a Windows or macOS leg, and seven of the
  nine failed runs failed there.
- **F-05, F-06: checks that have drifted from the code.** `ci.yml:431`
  screenshots `overview`, which `f866997` removed, so the next push
  fails. The tour's runs that "visit every screen" show 12 of 13 screens
  on raylib and 10 of 13 or 14 on the native host (`ci.yml:427`,
  `:569`). The tour's run reported its last frame's diagnostics alone,
  and exited 0 whatever they were; it now gathers every frame's
  (`apps/tour/src/root.zig:349`) and fails with `error.TourRunNotClean`
  (`:562`).
- **F-07, F-08: work done twice within a run.** Legs that share a cache
  key save one cache between them (`ci.yml:105`, `:304`). Five of
  `hosts/web`'s legs, and four pairs of jobs, each build one package
  twice.
- **F-09: four descriptions, and no tests.** The pipeline is written in
  `ci.yml`, in `docs/development.md`, in CLAUDE.md's *Verifying*, and
  again in `tools/ci/local_ci.py`'s own reading of the workflow. Neither
  that program nor `.github/scripts/affected_packages.py`, which decides
  which jobs run, has a test.

It carries "The pipeline in stages", under *Made* in
`docs/roadmap/decisions.md`.

**Plan.** The audit's §6: ten packages in four waves, each written to be
handed whole to a worker, with the files it owns, its steps, its checks
and its commits.

- **Wave A,** four side by side: A1, the workflows' first pass and
  `full.yml`; A2, runs of the tour and the test card that count every
  frame and fail by exit code; A3, `test-unit-tracy` and `-Dpackages`;
  A4, the script that picks the jobs, with tests.
- **Wave B,** four side by side: B1 to B3, a `smoke` step in
  `hosts/native/`, `renderers/terminal/` and `examples/template/`; B4,
  `zig build gate` and the `pre-push` hook on it.
- **Wave C:** C1, the workflows call what waves A and B added.
- **Wave D:** D1, CLAUDE.md's *Verifying*, the documents and the
  measurements.

An orchestrated run follows the audit's §2. A package that finds a
failure in code it did not write stops and reports it, and what it found
becomes an item of this group.

**Done when.**

- [ ] `ci.yml` is the audit's §5.2: a change to core starts 28 jobs, and
  `tools/ci/local_ci.py --all --list` prints 20 `container` lines, from
  72; `full.yml` holds every leg that left, and runs each night `main`
  has moved, on demand and on a tag
- [ ] the tour's and the test card's runs count every frame, the tour's
  shows every screen it is offered, and each exits with an error when a
  frame was not clean; no workflow or document names a screen or a count
  of frames for them
- [ ] `zig build gate`, after a one-line edit to `core/src/id.zig`,
  passes in under 5 minutes here, and the `pre-push` hook runs it
- [ ] `affected_packages.py` has tests, CI runs them, and one of them
  fails when a package has no job
- [ ] CLAUDE.md's *Verifying* names stages and steps, and repeats no
  command a step holds
- [ ] on GitHub, each of the first two runs that reach core starts at
  most 30 jobs, uses under 140 runner-minutes and ends within 10
  minutes, and no cache fails to save; the full matrix has run once, and
  each failure in it is an item

**Waits for** nothing. The last box waits on a push, which is the
owner's.

**Spec.** None. Every test of SPEC.md §20.1 still runs, the terminal's
on Linux, Windows and macOS on every push. CLAUDE.md's *Verifying* is
rewritten by the item's last package.

**Status.** All ten packages of the audit's §6 have landed (A1 to D1,
`442e81f..5f104cc`). `ci.yml` is §5.2's 28 jobs, calling steps, and
`full.yml` runs the rest of the matrix each night `main` has moved, by
hand and on a tag. The tour and the test card fail by exit code and go
through every screen and scene; `zig build smoke` runs the windowed
checks of `hosts/native/`, `renderers/terminal/` and
`examples/template/`; `affected_packages.py` lists what a change
reaches, with 19 tests; `zig build gate` is the `pre-push` check; and
CLAUDE.md and `docs/development.md` describe the pipeline by stages and
steps. Measured here: the gate after a one-line change to
`core/src/id.zig` passes in 391 s, warm, against 600 s (about 1,100 s
for the old check), `test-all` 176 s of it; `local_ci.py --all --list`
prints 20 `container` legs, from 72; the small packages' leg passes in
125 s in its container. Found along the way: three of `profile`'s timing
tests fail when other builds load the machine (`16-defects:21`), so
`test-all` runs its packages one at a time; `hosts/native`'s X11 INCR
clipboard test failed once under a full `test-all` here and passed three
times after (`16-defects:22`); raylib's review step in `ci.yml` still
greps `diagnostics ok` (`16-defects:23`). Waiting on CI: for the first
two runs that reach core, at most 30 jobs, under 140 runner-minutes,
under 10 minutes from start to end, no log with "Unable to reserve
cache", and no new failure (F-04's Windows failures excepted); then one
`gh workflow run full.yml`, read the same way; and the first push
reaching `hosts/web/` still publishes Pages, its first job saying
`publish=true`. Record the numbers here.
