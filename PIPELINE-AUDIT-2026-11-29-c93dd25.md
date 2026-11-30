# Pipeline Audit and Plan

| | |
|---|---|
| Repository | zui |
| Commit | `c93dd257e438ba4472c87eda9fcebb8093ca1b24` (`main`) |
| Working tree | clean |
| Date | 2026-11-29 |
| Method | Static reading of `.github/`, `tools/ci/`, `.githooks/`, every `build.zig` and `build.zig.zon`, CLAUDE.md and `docs/development.md`; GitHub's record of the last 40 runs of CI, read through `gh`; and the logs local CI had left in `.git/local-ci/runs/`. No test, build or workflow was run for it. A figure marked *est.* is inferred, not measured. Line numbers are as of this commit, and each package of work checks its ground before it starts. |
| Standing | The owner asked on 2026-11-29 for this plan to be written and worked first and alone. `16-defects:20-pipeline-in-stages`, in `roadmap/16-defects.md`, tracks it, and the decision is under *Made* in `roadmap/decisions.md`. |

## 1. Summary

zui's checks are thorough, and its pipeline is slow by design. Every
push runs nearly every check, in every optimize mode, on every operating
system, and runs the Linux half twice: in a container on this machine
before the push, then again on GitHub. Almost all of that time compiles
the same code again; little of it runs a test.

What that costs, from the records (§3):

- a push that reaches core starts 96 jobs and uses 110 to 220
  runner-minutes;
- GitHub runs 20 jobs at once, so such a run waits in a queue and takes
  8 to 15 minutes;
- the check before a push needs about 1,100 s after a core change,
  against a limit of 600 s, and on 2026-11-29 it was stopped at that
  limit with about 15 legs never started;
- what still fails on GitHub is what that check cannot run: Windows and
  macOS.

This plan deletes no check. It moves each one to the cheapest stage that
can catch what the check exists to catch:

| Stage | How it runs | What it holds | Meant to take |
|---|---|---|---|
| While working | by hand, as now | the narrowest Debug step, filtered | seconds |
| Before a push | `zig build gate`, natively, on the caches the work already warmed | formatting; `check` for this machine, Windows and macOS; the Debug tests of every package the change reaches | under 5 minutes after a core change *(est.)* |
| On each push | `ci.yml`, 28 jobs for a core change | every package in Debug on Linux; core in ReleaseSafe on Linux; Debug on Windows and macOS; the 32-bit tests; the cross-target checks; the instruction counts; the display and browser suites | 7 to 8 minutes and about 110 runner-minutes *(est.)* |
| Each night, on demand, and on a tag | `full.yml` | the rest of today's matrix: ReleaseFast, the release modes on Windows and macOS and in every other package, ThreadSanitizer, `zui-debug`, the idle measurements | not waited for |

Four defects the audit found are fixed on the way:

- CI screenshots a screen the tour no longer has, so the next push fails
  (F-05);
- the checks that "visit every screen" stop two to four screens short
  (F-05);
- the tour's run reports only its last frame's diagnostics, and exits 0
  whatever they were (F-06);
- legs that share a cache key save one cache between them (F-07).

## 2. How to use this document

**If you are orchestrating:**

- The work is ten packages in four waves (§6.1). The packages of one
  wave write different files, so each can go to a worker of its own, in
  a worktree of its own, at the same time.
- Give a worker §6.2 and its own package's section, whole and unchanged.
  Each section is written to be followed without the rest of this
  document.
- Start a wave only when every package it needs has landed on `main`.
- Land a wave's packages one at a time, by rebase or cherry-pick. Where
  two packages of one wave write the same document, they write different
  sections of it (§6.1 says which), so their changes do not meet.
- When a worker reports a failure in code it did not write, do not let
  it loosen the check. File what it found as an item of `16-defects`,
  and hold only the packages that need the held one.
- Pushing is the owner's. Nothing here needs a push until §7.
- After each wave, check its boxes in §6.1 and rewrite the **Status** of
  `16-defects:20-pipeline-in-stages`.

**If you are a worker:** read CLAUDE.md, then §6.2, then your package.
Do its steps in order, run its checks, commit as it says, and report as
§6.2 says. If a step does not match what you find in the code, stop and
report; do not improvise.

## 3. What the records show

| Measure | Value |
|---|---|
| Jobs in a run that reaches core | 96 on 2026-11-29; 50 on 2026-11-20 |
| How often that happens | 22 of the last 33 completed runs started more than 60 jobs |
| Runner time of such a run | 108 to 220 minutes |
| Its wall time | 8 to 15 minutes, and 18 once |
| Jobs running at once | 20 at most, and 5 on macOS, in every run sampled; such a run stays at 20 for 5 to 7 minutes |
| A job's wait before it starts | 159 s and 274 s on average in the two runs measured; 603 s at most |
| Setup, cache restore and cache save | 21 to 25 of a run's runner-minutes |
| The last 40 runs | 24 passed, 9 failed, 7 were cancelled by a newer push |
| The check before a push, after a core change | about 1,100 s at five legs at once, against the hook's `timeout 600` |
| That check on `3ee79ad`, at 17:13 on 2026-11-29 | stopped at 600 s: 70 legs had started, about 15 never did |
| Its caches | 36 GB under `.git/local-ci/` |
| Core's unit tests after a one-line edit, on this machine | 12 s in Debug; 40 s for all of `test`; 129 s for `test-unit` in ReleaseSafe (`16-defects:13-test-compile-time`) |

In one run, a core change compiles core's 19 test binaries 16 times: in
Debug on three operating systems, with `zui-debug`, with Tracy on three,
under ThreadSanitizer, for 32-bit x86 in Debug and in ReleaseFast, and
in two release modes on three operating systems. That is 304
compilations. It also runs the 256 compile-error cases four times.

## 4. Findings

**F-01: The matrix is a full cross product, and most of its cells repeat
another.**

- `core-release` (`.github/workflows/ci.yml:91`) is 3 operating systems
  × 2 release modes × 2 shards, 12 jobs of 250 to 450 s each on Windows
  and macOS. In the two latest failed runs, one Windows test failed in
  Debug, with Tracy, in ReleaseSafe and in ReleaseFast: five jobs
  reported one defect.
- The Tracy legs of `core` (`ci.yml:114`) run
  `test-unit -Dzui-tracy=true`, all 19 binaries, on three operating
  systems. The option changes one module, `zui_tracy` (`core/build.zig`,
  `linkTracy`), and no other module of core imports it.
- The `zui-debug` leg, and the `tests` legs on Windows and macOS, run
  the 256 compile-error cases again. Their messages name no operating
  system.
- `packages` (`ci.yml:284`) is 12 packages × 3 legs, 36 jobs.
  `text/fonts` has three tests, and runs them in three modes in three
  jobs.

**F-02: Wall time follows the sum of the jobs, not the longest one.**
GitHub runs 20 of this repository's jobs at once, and 5 on macOS. Every
sampled run that reached core sat at exactly those numbers. Past that, a
job split in two to keep each under ten minutes is two setups (6 to 30 s
each) and two cold compiles, and the run is slower for it.

**F-03: The check before a push is CI again, in a second set of caches,
and does not fit its own limit.** `.githooks/pre-push:21` runs
`tools/ci/local_ci.py` under `timeout 600`. It builds a worktree of its
own and caches of its own, in a container, so nothing the working tree
compiled is reused: a core change is compiled while working, again in
the container in every mode, and again on GitHub. CLAUDE.md asks for
more still: its *Every check* list run natively, and then `zig build ci`
(`CLAUDE.md:184`), so the Linux checks run twice on this machine.

**F-04: What fails on GitHub is what that check cannot run.** A Windows
or macOS leg becomes a cross-check here, which runs no test. Of the nine
failed runs, seven failed in a Windows or macOS job. Since the check was
added on 2026-11-22, five runs have failed: three on Windows alone, one
on macOS together with a browser check, and one in the runners' own
setup. `main` is red on Windows today: `io_tests`' "a frame that awaits
a slow read shows the spawn, the task's read, and the wait with its call
site" fails there in every mode, two tests of `hosts/native`'s
conformance fail, and one test runner stopped answering for a minute.
This plan does not fix those; §8 files them.

**F-05: Checks written as strings have drifted from the code.**

- `ci.yml:431` screenshots `overview`, and `CLAUDE.md:218` lists it.
  `f866997` removed that screen, so `zui_tour.Options.parse` returns
  `error.UnknownScreen` (`apps/tour/src/root.zig:146`). The log of the
  17:13 run shows it.
- "Visit every screen" does not. The tour offers 13 screens, and 14 to a
  renderer that draws transforms (`apps/tour/src/kit.zig:96`). raylib's
  `--frames 600 --cycle 50` (`ci.yml:427`, `CLAUDE.md:216`) shows 12.
  The native host's `--frames 300 --cycle 30` (`ci.yml:569`,
  `CLAUDE.md:248`) shows 10. The tour's own headless test computes the
  count from the list (`apps/tour/src/tests.zig:1443`); the commands do
  not.
- CLAUDE.md says `test-draw` needs a display, and that `hosts/web/`
  names `renderers/sokol/` for its reference (`CLAUDE.md:108`).
  `hosts/web/build.zig` draws the reference with `zui_draw` and says the
  step needs no display.

**F-06: The tour's run reports its last frame, and always exits 0.**
`Diagnostics` are a frame's own (`core/src/context.zig:802` resets
them). The tour stores each frame's over the last
(`apps/tour/src/root.zig:448`) and prints that one when the run ends
(`:284`), so "diagnostics ok: true" speaks for one frame of one screen.
The test card and the review keep a running answer
(`apps/test_card/src/root.zig:221`). Neither the tour nor the test card
fails its process on a bad answer, which is why the workflow greps the
line (`ci.yml:428`, `:570`).

**F-07: Legs that share a cache key save one cache between them.** The
two shards of a mode share a key (`ci.yml:105`), and so do a package's
three legs (`ci.yml:304`). A key ends in the run's id, so the first leg
to finish saves and the others fail with "Unable to reserve cache", as
two job logs of run 46307604123 show. Comparing a day's first run with
its second, at most one leg of each such group was faster.

**F-08: A job rebuilds what the job beside it built.** Five of
`hosts/web`'s legs (`ci.yml:614` to `:680`) each compile the client, the
tour's worker and its page, in jobs of their own. `raylib` and
`raylib-display`, `sokol` and `sokol-display`, `native-linux` and
`native-linux-targets`, and `bench` and `counts` are pairs that build
one package twice on one kind of machine.

**F-09: The pipeline is written down four times, and two of its programs
have no tests.** `ci.yml` is 680 lines. `docs/development.md`'s *CI*
section says it again in about 1,800 words, and CLAUDE.md's *Verifying*
a third time in about 1,700. `tools/ci/local_ci.py`, 632 lines, reads
the workflow a fourth time through its own evaluator of GitHub's
expressions and its own expansion of a matrix. Neither it nor
`.github/scripts/affected_packages.py`, which decides which jobs run,
has a test, and nothing checks that every package has a job.

**F-10: Smaller things.**

- Local CI runs the `ubuntu-24.04-arm` leg of `draw-exactness` on x86,
  under its ARM name.
- Pushing a tag or a new branch runs every job here
  (`.githooks/pre-push:17`).
- The two `--measure-idle` steps wait ten seconds each and can fail only
  by crashing.
- Five build files force LLVM on every Linux artifact for a linker fault
  of GCC 16's `crt1.o` (`linkThroughLlvmOnLinux`), which CI's Ubuntu may
  not have.

## 5. The design

### 5.1 The rules

1. **A check is a build step, named once.** A workflow sets a machine up
   and calls steps. A document names a step and says when it is needed;
   it does not repeat the step's command.
2. **A check that goes through a list reads the list from the code.** No
   workflow or document names a screen, a scene or a count of frames.
3. **A program run as a check fails by its exit code.** Nothing greps
   its output to learn whether it passed.
4. **A push runs each kind of coverage once:** every package in Debug on
   Linux; core in ReleaseSafe on Linux; Debug on Windows and macOS for
   what has code of its own there; the 32-bit tests; the cross-target
   checks; the instruction counts; the display and browser suites.
5. **Everything else of today's matrix runs each night,** on demand, and
   when a tag is pushed, in a workflow of its own. A failure there is at
   most a day old.
6. **A job does a package's whole work on one machine.** Under GitHub's
   limit of 20 jobs at once, fewer and larger jobs finish sooner than
   many small ones. Every job still fits ten minutes.
7. **The check before a push is native and in Debug,** on the working
   tree's own caches. It does not try to be CI. CI's Linux jobs in a
   container stay as a tool for reproducing one of them,
   `zig build ci -- --only <regex>`.

### 5.2 What a push runs

This table is what `.github/workflows/ci.yml` holds when package C1 has
landed. A core change starts all 28.

| # | Job | Machine | Runs when | What it runs |
|---|---|---|---|---|
| 1 | `changes` | Ubuntu | always | `.github/scripts/affected_packages.py` |
| 2 | `lint` | Ubuntu | always | `fmt-check`, `docs`, `check`, and the script's own tests |
| 3 | core: tests | Ubuntu | core or the root's build changed | `zig build test`, then `zig build test-unit-tracy -Dzui-tracy=true` |
| 4, 5 | core: unit tests | Windows, macOS | the same | `zig build test-unit check-bench-tools`, then `zig build test-unit-tracy -Dzui-tracy=true` |
| 6, 7 | core: unit tests ReleaseSafe, shards 1 and 2 | Ubuntu | the same | `zig build test-unit-<n> -Doptimize=ReleaseSafe` |
| 8 | core: 32-bit tests and other targets | Ubuntu | the same | `zig build test-unit -Dtarget=x86-linux`, then `check` for the six targets |
| 9 | core: benchmarks and instruction counts | Ubuntu | the same | `bench`, then `counts` of the base and of this commit |
| 10 | draw: benchmarks and instruction counts | Ubuntu | `draw` is reached | as today |
| 11, 12 | draw: exact pixels | Ubuntu; Ubuntu on ARM | `draw` is reached | x86-linux and wasm32-wasi in one job; aarch64-linux in the other |
| 13 | apps/tour: tests and checks | Ubuntu | `apps/tour` is reached | `test-all` and `check-all` with `-Dpackages`, `check-all` again for Windows and for macOS |
| 14 | the test card, the review and draw: tests and checks | Ubuntu | one of `apps/test_card`, `apps/review`, `draw` is reached | the same, for those of the three that are reached |
| 15 | the small packages: tests and checks | Ubuntu | one of `text/glyphs`, `text/fonts`, `text/truetype`, `gpu`, `themes`, `examples`, `renderers/webgl`, `profile` is reached | the same |
| 16, 17 | snapshots and the terminal | Windows, macOS | one of `apps/test_card`, `apps/review`, `renderers/terminal` is reached | the snapshots' tests; the terminal's `test`, `check` and `smoke` |
| 18, 19 | renderers/raylib and renderers/sokol: test and check | Windows, macOS | either is reached | each one's `test` and `check`, and sokol's `check -Dgl=true` on Windows |
| 20 | renderers/terminal | Ubuntu | it is reached | `test`, `check`, `smoke` |
| 21 | renderers/raylib | Ubuntu, Xvfb | it is reached | `test`, `check`, `check -Dzui-tracy=true`, `conformance`, the tour through every screen, a screenshot of every screen, the test card, its script, the review |
| 22 | renderers/sokol | Ubuntu, Xvfb | it is reached | `test`, `check`, `check` for wasm32-freestanding, `conformance` |
| 23 | hosts/native | Ubuntu, Weston and Xvfb | it is reached | `test` on Wayland, `test` on X11, `check`, `check` for aarch64-windows, `smoke`, the test card's script on X11 |
| 24 | hosts/native | Windows | it is reached | `test`, `check` |
| 25 | examples/template | Ubuntu, Weston | it is reached | `test`, `check` here and for Windows and macOS, `smoke` |
| 26 | hosts/web: tests and checks | Ubuntu | it is reached | `test`, `check` here and for Windows and macOS |
| 27 | hosts/web: the stream, input and drawing | Ubuntu | it is reached | `test-demo`, `test-input`, `test-draw`, one after another |
| 28 | hosts/web: the web host and the published page | Ubuntu | it is reached | `test-host`, `test-site`, one after another |

Package A1 gets most of the way with no new step: it leaves 41 jobs.
Until C1, rows 3 to 5 are still followed by three Tracy legs that run
all of `test-unit`, row 8 is still two legs, rows 13 to 15 are still
twelve jobs, and the display jobs still spell their commands out.

### 5.3 What the full matrix runs

`.github/workflows/full.yml` runs at 05:23 UTC each day when `main` has
moved since its last scheduled run, when it is started by hand, and when
a tag `v*` is pushed. It runs what left `ci.yml`, with the same
commands, and keeps no cache:

| Job | Machine | What it runs |
|---|---|---|
| core: unit tests, release | Windows and macOS in ReleaseSafe; all three in ReleaseFast; two shards each, 10 jobs | `zig build test-unit-<n> -Doptimize=<mode>` |
| core: tests | Windows, macOS | `zig build test`, compile errors included |
| core: `zui-debug` | Ubuntu | `zig build test -Dzui-debug=true` |
| core: ThreadSanitizer | Ubuntu | `sudo sysctl vm.mmap_rnd_bits=28 && zig build test-unit -Dzui-sanitize-thread=true` |
| core: unit tests x86-linux ReleaseFast, shards 1 and 2 | Ubuntu | `zig build test-unit-<n> -Dtarget=x86-linux -Doptimize=ReleaseFast` |
| each of the 12 pure packages, in ReleaseSafe and in ReleaseFast, 24 jobs | Ubuntu | `zig build test -Doptimize=<mode>` from the package |
| hosts/web | Ubuntu | `test` in ReleaseSafe and in ReleaseFast; `test-demo` in ReleaseSafe |
| hosts/native in ReleaseSafe | Ubuntu with Weston; Windows | `zig build test -Doptimize=ReleaseSafe`; on Ubuntu, then the tour's `--measure-idle` |
| examples/template in ReleaseSafe | Ubuntu with Weston | `zig build test -Doptimize=ReleaseSafe` |
| renderers/raylib, idle | Ubuntu, Xvfb | the tour's `--measure-idle` |

### 5.4 What the check before a push runs

`zig build gate` asks `affected_packages.py` which packages the change
reaches, and runs, in this order, stopping at the first failure:

1. `zig build fmt-check`
2. `zig build check`
3. when core is reached: `zig build check -Dtarget=wasm32-freestanding`
   and `zig build check -Dtarget=powerpc-linux`
4. `zig build check-all -Dpackages=<the packages reached>`
5. the same with `-Dtarget=x86_64-windows`
6. the same with `-Dtarget=aarch64-macos`, without the packages that
   cannot be checked for macOS from here
7. `zig build test-all -Dpackages=<the packages reached>`

Run by hand, it checks the working tree as it stands. Run by the
`pre-push` hook, it checks the commit being pushed: in the repository's
own tree when that tree is clean and at that commit, and otherwise in a
worktree it keeps for the purpose.

### 5.5 What does not change

- Which jobs a change starts: `changes` and `affected_packages.py`, by
  each package's `build.zig.zon`.
- The instruction counts on every push, failing on more than 2% growth.
- The compile-error cases on every push, on Linux.
- The conformance suites in CI, and the terminal's checks on Linux,
  Windows and macOS (SPEC.md §20.1). SPEC.md is not changed by this
  plan.
- Ten minutes as the limit of every job and every command.
- The `pre-commit` and `commit-msg` hooks.
- `zig build ci` and `tools/ci/local_ci.py`, kept to rerun one of CI's
  Linux legs in its container. The hook no longer calls them.

## 6. The work

### 6.1 Waves, packages and who owns which file

| Wave | Package | What it does | Needs | Owns |
|---|---|---|---|---|
| A | A1 | The workflows, first pass: what a push stops running, and the full matrix's workflow | nothing | `.github/workflows/`, `.github/actions/` |
| A | A2 | The tour's and the test card's runs count every frame, show every screen, and fail by exit code | nothing | `apps/tour/`, `apps/test_card/`, the tour's and the test card's example files in `renderers/raylib/`, `hosts/native/` and `renderers/terminal/` |
| A | A3 | Build steps: `test-unit-tracy`, and `-Dpackages` for `test-all` and `check-all` | nothing | `build.zig`, `core/build.zig` |
| A | A4 | `affected_packages.py` lists what a change reaches, and has tests | nothing | `.github/scripts/` |
| B | B1 | `zig build smoke` in `hosts/native/` | A2 | `hosts/native/build.zig`, `hosts/native/README.md` |
| B | B2 | `zig build smoke` in `renderers/terminal/` | A2 | `renderers/terminal/build.zig`, `renderers/terminal/examples/test_card.zig`, `renderers/terminal/README.md` |
| B | B3 | `zig build smoke` in `examples/template/` | nothing | `examples/template/build.zig`, `examples/template/README.md` |
| B | B4 | `zig build gate`, and the `pre-push` hook on it | A3, A4 | `tools/ci/gate.py`, `.githooks/pre-push`, `build.zig` |
| C | C1 | The workflows, second pass: they call what A2 to B4 added | all of A and B | `.github/` |
| D | D1 | The documents, and the proof | C1 | `CLAUDE.md`, `docs/`, `README.md` |

Wave A is four workers at once, and wave B four. A1 is the longest
package; wave B may start as soon as A2, A3 and A4 have landed, while A1
is still at work, since wave B writes no file of A1's.

Some documents are written by more than one package. Each package writes
only its own section:

| Document | Section | Written by |
|---|---|---|
| `docs/development.md` | the table under *The root's steps* | A3, then B4 |
| `docs/development.md` | *CI* | A1, then C1 |
| `docs/development.md` | *Git hooks* and *CI on this machine* | B4 |
| `CLAUDE.md` | lines 216 to 219, the raylib screens | A1 |
| `CLAUDE.md` | everything else | D1 |
| a package's `README.md` | all of it | the package of work that changes that package |
| `ROADMAP.md` and `roadmap/` | the item's **Status** and its rows | the orchestrator |

Check a package when it has landed on `main` and its report says every
check passed:

- [ ] A1, the workflows' first pass
- [ ] A2, runs that fail by themselves
- [ ] A3, the build steps
- [ ] A4, the script that picks the jobs
- [ ] B1, `smoke` on the native host, after A2
- [ ] B2, `smoke` in the terminal, after A2
- [ ] B3, `smoke` in the template
- [ ] B4, the gate, after A3 and A4
- [ ] C1, the workflows' second pass, after all of A and B
- [ ] D1, the documents and the proof, after C1
- [ ] §7, the first runs on GitHub, read by the owner or the next
  session

### 6.2 Rules for every package

1. **CLAUDE.md holds.** Read it first. This plan changes two things for
   its own packages: a shared document is written only by the package
   §6.1 gives it to, and a package's **Check** list is its whole
   verification. Do not run `zig build ci`, `test-all` or the release
   modes unless your list says so; D1 runs the wide checks once, at the
   end.

2. **Write only what you own.** If a step seems to need a change in a
   file you do not own, stop and report it.

3. **Check the ground first.** Open each `file:line` your package cites.
   If the text has moved, find it by its words. If the fact is no longer
   true, stop and report.

4. **Every command runs under `timeout 600`.** Never start a windowed
   program without `--frames`, `--check`, `--visit-every-screen`,
   `--screenshot`, `--script`, `--dump` or `--measure-idle`: its window
   stays open until someone closes it.

5. **Do not push, tag, or change git's configuration,** and never pass
   `--no-verify`. A refused commit is fixed and made again.

6. **A check that fails in code you did not write is a finding, not an
   obstacle.** Do not shorten, loosen or skip the check. Stop, and
   report the command, its output and the file you believe is at fault.

7. **In a workflow, use only what `ci.yml` already uses:** names,
   strings, `==`, `!=`, `&&`, `||`, `!` and `fromJSON`.
   `tools/ci/local_ci.py` reads `ci.yml` and knows nothing else, so
   `join`, `format`, `contains` and `hashFiles` break `zig build ci`. A
   cache key must not hold a comma: a leg whose name has one sets
   `cache-key` itself.

8. **After every change to a workflow,** run both of these, the second
   once the change is committed, since it reads the commit and not the
   working tree:

   ```sh
   uv run --quiet --with pyyaml python -c 'import sys, yaml; [yaml.safe_load(open(p)) for p in sys.argv[1:]]' .github/workflows/*.yml
   timeout 600 uv run --quiet --script tools/ci/local_ci.py --all --list
   ```

   The first prints nothing when every workflow parses. The second runs
   nothing: it prints one line for each leg local CI would run,
   `container` for a Linux leg and `here` for a cross-check, and fails
   when it cannot read `ci.yml`. Today it prints 72 `container` lines.

9. **In a worktree, make sure your tests ran.** Worktrees that share
   Zig's cache have been served another tree's binaries. After adding a
   test, run with `--summary all` and see the count of tests rise. If it
   does not, run again with `--cache-dir "$PWD/.zig-cache"`.

10. **Commit as the history does:** an imperative subject of at most 72
    characters with no prefix, a body that says what changed and why,
    one commit for each slice your package names. Run `zig build fmt`
    before committing Zig. Format a Markdown file you changed with
    `uvx --quiet --from tools/mdformat mdformat-zui <file>`.

11. **Report** when you finish or stop: each commit's hash and subject;
    each check you ran, with its last lines; each check you did not run,
    and why; and anything you found that this plan does not expect.

Two things about this machine that cost a first-time reader an hour
each:

- A link with Tracy's client fails natively here (`crt1.o`'s `.sframe`
  section). Add `-Dtarget=x86_64-linux-gnu` to any command with
  `-Dzui-tracy=true` or `-Dzui-sanitize-thread=true`.
- Links of `renderers/raylib/`, `renderers/sokol/` and `hosts/native/`
  print `warning(link): unexpected LLD stderr`, and sometimes a
  `failed command:` line, and still succeed. Judge by the exit code.

### 6.3 Wave A

#### A1 — The workflows, first pass

**Goal.** A push stops running what §5.3 lists, and `full.yml` runs it
instead. Jobs that build one package on one machine become one job.
Every command in this package already exists: nothing here waits for
another package.

**Needs.** Nothing.

**Owns.** `.github/workflows/`, `.github/actions/`, the section *CI* of
`docs/development.md`, and lines 216 to 219 of `CLAUDE.md`. Not
`.github/scripts/`, which is A4's.

**Ground.** `.github/workflows/ci.yml` is 680 lines, and its jobs start
at these lines: `changes` 32, `lint` 74, `core-release` 91, `core` 114,
`bench` 154, `counts` 174, `draw-bench` 211, `draw-exactness` 259,
`packages` 284, `test-card-snapshots` 313, `review-snapshots` 333,
`terminal` 351, `raylib` 381, `raylib-display` 408, `sokol` 454,
`sokol-display` 484, `native-windows` 503, `native-linux` 520,
`native-linux-targets` 546, `template` 589, `web` 614, `web-site` 642,
`web-draw` 657.

**Slices.** Each is one commit, in this order. In each commit, also
change the bullets of `docs/development.md`'s *CI* section that the
slice makes untrue. After each, run rule 8's two commands.

1. **A screen the tour still has.**

   - In `ci.yml:431`, remove `overview` from the list, leaving
     `dashboard schedule harbour_map vessels telemetry`.
   - In `CLAUDE.md:218`, remove `overview` from the same list.
   - In `ci.yml:440` and `ci.yml:575`, write "The tour, idle under"
     where the summary says "The tour's overview under".
   - Check: `rg -n overview .github/workflows CLAUDE.md` prints nothing.
   - Subject: `Screenshot only screens the tour still has`.

2. **The full matrix, in a workflow of its own.** Create
   `.github/workflows/full.yml`. Begin it with this, taking the
   `actions/checkout` line's pin from `ci.yml`:

   ```yaml
   name: Full matrix

   on:
     schedule:
       - cron: "23 5 * * *"
     push:
       tags: ["v*"]
     workflow_dispatch:

   permissions:
     contents: read
     actions: read

   concurrency:
     group: ${{ github.workflow }}-${{ github.ref }}
     cancel-in-progress: true

   env:
     ZIG_VERSION: 0.16.0

   jobs:
     fresh:
       name: Whether main has moved since the last scheduled run
       runs-on: ubuntu-latest
       timeout-minutes: 10
       outputs:
         run: ${{ steps.decide.outputs.run }}
       steps:
         - id: decide
           env:
             GH_TOKEN: ${{ github.token }}
             EVENT: ${{ github.event_name }}
           run: |
             run=true
             if [ "$EVENT" = schedule ]; then
               previous=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/full.yml/runs?event=schedule&status=completed&per_page=1" --jq '.workflow_runs[0].head_sha // ""')
               if [ "$previous" = "$GITHUB_SHA" ]; then run=false; fi
             fi
             echo "run=$run" | tee -a "$GITHUB_OUTPUT"
   ```

   Then move the jobs of §5.3's table into it. For each:

   - copy the job from `ci.yml` with its steps and commands unchanged;
   - give it `needs: fresh` and `if: needs.fresh.outputs.run == 'true'`
     in place of what it had;
   - pass `use-cache: false` to `./.github/actions/setup-zig`, since a
     nightly run is always cold;
   - where the job was a matrix over packages, write the twelve packages
     out as a list, the ones `ci.yml:72` passes to
     `--matrix pure-packages=`;
   - `full.yml` may use `exclude` in a matrix, since local CI does not
     read it: `core-release` there is all three operating systems × both
     modes × both shards, without Ubuntu in ReleaseSafe.

   Then remove from `ci.yml` exactly what moved:

   - `core-release`: keep only `ubuntu-latest` in ReleaseSafe, both
     shards;
   - `core`: remove the legs `zui-debug`, `ThreadSanitizer` and the two
     `x86-linux ReleaseFast` shards;
   - `packages`: remove the legs `tests ReleaseSafe` and
     `tests ReleaseFast`;
   - `web`: remove the legs `tests ReleaseSafe`, `tests ReleaseFast` and
     `test-demo ReleaseSafe (Node)`;
   - `native-windows`, `native-linux` and `template`: remove the step
     `zig build test -Doptimize=ReleaseSafe`;
   - `raylib-display` and `native-linux-targets`: remove the step that
     runs `--measure-idle`.

   `full.yml` also gains two legs that are new: `core`'s `tests` on
   `windows-latest` and on `macos-latest`, each `zig build test`, since
   slice 3 takes the compile-error cases off those machines on a push.

   - Subject:
     `Run the release modes and the sanitizer each night, not on a push`.

3. **Windows and macOS run core's unit tests on a push, not all of
   `test`.** In `ci.yml`'s `core` job, the `tests` legs on
   `windows-latest` and `macos-latest` run
   `zig build test-unit check-bench-tools`. The leg on `ubuntu-latest`
   still runs `zig build test`.

   - Subject: `Check the compile errors on Linux alone on a push`.

4. **A cache key of its own for each leg.** In `ci.yml`'s
   `core-release`, the key is
   `${{ matrix.optimize }} shard ${{ matrix.shard }}`. Delete the
   comment above it that says the shards share a cache. Then read every
   job left in `ci.yml` and confirm no two legs pass the same
   `cache-key`; `packages` now has one leg a package, so its key is
   already its own.

   - Subject: `Give each shard a cache of its own`.

5. **One job for a package on one machine.** One commit for each pair:

   - **raylib.** The `ubuntu-latest` leg of `raylib` and all of
     `raylib-display` become one job,
     `renderers/raylib: test, check, conformance and targets (ubuntu-latest, Xvfb)`:
     the longer of the two `apt-get install` lists, then `raylib`'s
     steps, then `raylib-display`'s. The Windows and macOS legs stay a
     matrix job until slice 6.
   - **sokol.** The same for `sokol`'s `ubuntu-latest` leg and
     `sokol-display`.
   - **The native host on Linux.** `native-linux-targets`'s steps follow
     `native-linux`'s in one job, which keeps `cache-size-limit: 4096`.
     `LIBGL_ALWAYS_SOFTWARE: "1"` was set for `native-linux-targets`
     alone: set it as `env` on each step that came from that job, not on
     the merged job.
   - **Core's benchmarks and counts.** `bench` and `counts` become
     `core: benchmarks and instruction counts`: `fetch-depth: 2`, the
     `valgrind` install, `bench`'s step, then `counts`' two steps.
   - **draw's exact pixels.** The legs `x86-linux` and
     `wasm32-wasi in Node` become one leg named
     `x86-linux and wasm32-wasi in Node` (no comma: rule 7), its `run`
     the two legs' commands joined by `&&`.
   - **The web's Node and Chrome checks.** The legs `test-demo (Node)`
     and `test-input (headless Chrome)` of `web`, and the job
     `web-draw`, become one job,
     `hosts/web: the stream, input and drawing (Node and headless Chrome)`,
     with a step for each of `zig build test-demo`,
     `zig build test-input -Dbrowser=google-chrome` and
     `zig build test-draw -Dbrowser=google-chrome`, in that order, and
     `web-draw`'s environment variable and its upload of failing frames.
     The leg `test-host (headless Chrome)` becomes a step of `web-site`,
     before `test-site`, and that job is renamed
     `hosts/web: the web host and the published page (headless Chrome)`.
     Put the same name in `.github/workflows/pages.yml:43`, where
     `site_check=` names the job Pages waits for. The steps of a job run
     one after another, so no two browsers run at once.
   - Check for the last: the name after `site_check=` in `pages.yml` and
     the `name:` of the job in `ci.yml` are the same string, character
     for character.
   - Subjects: `Build raylib once for its Linux checks`, and so on, one
     for each.

6. **One job on each of Windows and macOS for the small legs.**

   - `test-card-snapshots`, `review-snapshots` and the Windows and macOS
     legs of `terminal` become one job with
     `os: [windows-latest, macos-latest]`, named
     `snapshots and the terminal (${{ matrix.os }})`. It runs when any
     of the three packages is reached:
     `if: needs.changes.outputs.apps-test_card == 'true' || needs.changes.outputs.apps-review == 'true' || needs.changes.outputs.renderers-terminal == 'true'`.
     Each step keeps its command, names its package in
     `working-directory`, and has an `if` on its own package's output,
     so a change to one package runs that package's steps alone.
   - The Windows and macOS legs of `raylib` and `sokol` become one job
     the same way,
     `renderers/raylib and renderers/sokol: test and check (${{ matrix.os }})`.
     sokol's `zig build check -Dgl=true` keeps its
     `runner.os == 'Windows'` beside its package's condition.
   - `terminal` is left with its `ubuntu-latest` leg.
   - Subject: `Run the small Windows and macOS legs in two jobs each`.

**Check.**

- Rule 8's two commands after each slice. After the last, the second
  prints 31 lines that start with `container`.
- `rg -n "sanitize-thread|zui-debug|measure-idle" .github/workflows/ci.yml`
  prints nothing, and `rg -n ReleaseFast .github/workflows/ci.yml`
  prints only lines of `draw-exactness`, which keeps its two modes.
- Every command that was in `ci.yml` at `c93dd25` is in `ci.yml` or in
  `full.yml` now, but for the two this package changed on purpose
  (slices 1 and 3). Check it by reading
  `git diff c93dd25 -- .github/workflows/` from top to bottom.

**Report** also: the count of `container` lines after each slice, and
any job you were unsure where to put.

#### A2 — Runs that count every frame, show every screen, and fail by themselves

**Goal.** `zig build tour -- --visit-every-screen 30` shows every screen
the renderer is offered for 30 frames each, and its process exits with
an error when any frame's diagnostics were not ok or anything
overflowed. The test card's `--frames` run fails the same way.
`--list-screens` prints the screens a target is offered, one name a
line.

**Needs.** Nothing.

**Owns.** `apps/tour/src/root.zig`, `apps/tour/src/tests.zig`,
`apps/tour/README.md`, `apps/test_card/src/root.zig`,
`apps/test_card/src/tests.zig`, `apps/test_card/README.md`, and these
example files: `renderers/raylib/examples/tour.zig`,
`renderers/raylib/examples/test_card.zig`,
`hosts/native/examples/tour.zig`,
`renderers/terminal/examples/tour.zig`. No `build.zig` and no workflow.

**Ground.**

- `apps/tour/src/root.zig:122` is `Options`; `:138` its `parse`; `:246`
  `App.initWith`; `:279` `App.deinit`, which logs the summary line;
  `:328` `zuiObserve`; `:448` stores each frame's diagnostics over the
  last.
- `apps/test_card/src/root.zig:260` is `run`, which drives a
  `zui_app.Session` and returns `error.ScriptFailed`; `:221` keeps
  `diagnostics_ok` across frames; `:206` is `scriptOutcome`, which a
  target that wraps the card forwards
  (`renderers/raylib/examples/test_card.zig:61`). These are the models
  to copy.
- `apps/tour/src/kit.zig:96` is `offered_screens`.
- `apps/tour/src/tests.zig:1440` is the test "zui_app runs the tour
  through every screen it is offered, and stops at the frame limit".

**Steps.**

1. **The tour's options.** In `Options`, add
   `visit_every_screen: ?u32 = null`, parsed from
   `--visit-every-screen <frames>`, and `list_screens: bool = false`,
   parsed from `--list-screens`. `parse` returns
   `error.ConflictingArguments` when `--visit-every-screen` comes with
   `--frames` or `--cycle`. Add both flags to `usage` and to the list in
   the doc comment above `Options`.

2. **The frames such a run takes.** Add
   `pub fn framesToVisitEveryScreen(frames_on_each: u32, screen_count: usize) u64`
   to `apps/tour/src/root.zig`, returning their product. In `initWith`,
   when `options.visit_every_screen` is set, set `app.tour.cycle_every`
   to it and `app.options.frame_limit` to
   `framesToVisitEveryScreen(it, kit.offered_screens.len)`.

3. **Every frame counts.** Add a field `every_frame_ok: bool = true` to
   `App`. In `zuiObserve`, set
   `app.every_frame_ok = app.every_frame_ok and frame.diagnostics.ok();`,
   as the test card does. In `deinit`, print `app.every_frame_ok` where
   the two log lines print `tour_perf.diagnostics.ok()`. Keep the lines'
   words as they are: the workflows read them until C1.

4. **Whether the run was clean.** Add a field
   `run_was_clean: bool = true`. In `deinit`, when `frame_limit` is set,
   set it to: every frame ok, and no layer overflow, and no glyph atlas
   overflow, for a renderer that counts them. Add
   `pub fn runWasClean(app: *const Self) bool` that returns the field.

5. **A `run` that fails.** Add
   `pub fn run(comptime Target: type, init: std.process.Init, options: zui_app.Options) !void`
   to `apps/tour/src/root.zig`, copied in shape from
   `zui_test_card.run`: start a `zui_app.Session(Target)`, step it until
   it ends, stop it, and return `error.TourRunNotClean` when
   `session.app.runWasClean()` is false. Give it a doc comment with an
   example of a target's `main`.

6. **The targets use it.** In `renderers/raylib/examples/tour.zig`,
   `hosts/native/examples/tour.zig` and
   `renderers/terminal/examples/tour.zig`, call `zui_tour.run(` where
   `main` calls `zui_app.run(`, with the same arguments. Where the
   target wraps the tour in a struct of its own (`TourOnRaylib`,
   `TourOnHost`), add `pub fn runWasClean` that forwards to the tour's.

7. **`--list-screens`.** In the raylib and native targets' `main`,
   before the run: parse the options if `main` does not already, and
   when `list_screens` is set, write each name of
   `Tour.kit.offered_screens` to standard output, one a line, and
   return. Write to standard output as
   `renderers/terminal/examples/test_card.zig:212` does, not with
   `std.debug.print`, which writes to standard error.

8. **The test card fails the same way.** In
   `apps/test_card/src/root.zig`, add `runWasClean` to `App`: true when
   no `--frames` was given, and otherwise `diagnostics_ok` with no
   overflow counted. Have `run` return `error.TestCardRunNotClean` when
   it is false, after its script check. Forward it from `CardOnRaylib`
   in `renderers/raylib/examples/test_card.zig`.

9. **Tests.** In `apps/tour/src/tests.zig`:

   - extend "the options take the targets' flags" with both new flags
     and with the conflict;
   - change the test at `:1440` to take its frame limit from
     `framesToVisitEveryScreen(cycle_every, App.kit.offered_screens.len)`,
     to count the frames each screen was shown, and to expect every
     offered screen shown for exactly `cycle_every` frames,
     `session.app.every_frame_ok` true and, after `session.stop()`,
     `runWasClean()` true. If a screen gets fewer frames than asked,
     correct `framesToVisitEveryScreen`, not the test;
   - add a test that `runWasClean()` is false after a run with a frame
     limit in which `every_frame_ok` was false, and true after a run
     with no frame limit.

   In `apps/test_card/src/tests.zig`, add a test of `runWasClean` after
   a clean `--frames` run.

10. **The words.** Bring the usage lines at the top of the four example
    files, and the *Development* sections of `apps/tour/README.md` and
    `apps/test_card/README.md`, up to date with the new flags and with
    what a failing run does.

**Check.**

- From `apps/tour/`: `timeout 600 zig build test --summary all` passes,
  with more tests than before. The same from `apps/test_card/`.
- `timeout 600 zig build check` from `apps/tour/`, `apps/test_card/`,
  `renderers/raylib/`, `hosts/native/`, `renderers/terminal/` and
  `hosts/web/`, which builds the tour for the browser.
- With a display, from `hosts/native/`:
  `timeout 300 zig build tour -- --visit-every-screen 5; echo "exit $?"`
  prints the summary line and `exit 0`. From `renderers/raylib/`:
  `timeout 120 zig build tour -- --list-screens` prints 13 names, and
  `timeout 300 zig build tour -- --hidden --visit-every-screen 5; echo "exit $?"`
  prints `exit 0`. Without a display, say so in the report.

**What to expect.** The old commands never drew the last screens of the
list: `handbook`, `request_berth`, `voyage_plan` and, where transforms
are drawn, `clickable_chaos`. The full run may find a frame that is not
ok, or an overflow, on one of them. That is a defect this package
uncovers, and rule 6 applies: report the screen and the summary line,
and change nothing to make it pass.

**Subjects.**
`Count every frame of the tour's run, and fail it by exit code`;
`Fail the test card's run when a frame was not clean`.

#### A3 — Build steps: Tracy's tests alone, and a step in some packages

**Goal.** `zig build test-unit-tracy` runs `zui_tracy`'s unit tests and
nothing else. `zig build test-all -Dpackages=apps/tour,draw` and
`check-all` with the same option run in those packages alone.

**Needs.** Nothing.

**Owns.** `build.zig`, `core/build.zig`, and the table under *The root's
steps* in `docs/development.md`.

**Ground.**

- `core/build.zig:322` lists the two shards' modules, and the loop at
  `:326` makes a test and its run for each (`:333`). `tracy_module` is
  in the first shard.
- `build.zig:87` lists core's steps that the root forwards; the lines
  after it treat a name that starts with `test-unit` as a step that runs
  tests.
- `build.zig:112` and `:113` make `test-all` and `check-all` through
  `addStepInEveryPackage` (`:169`), which calls `runInPackage` (`:177`)
  for each of `packages` (`:5`).

**Steps.**

1. **`test-unit-tracy` in core.** In `core/build.zig`, beside the other
   steps declared near `:304`, declare the step `test-unit-tracy`,
   described as running `zui_tracy`'s unit tests alone, which is all
   that `-Dzui-tracy` changes among core's tests. In the loop at `:326`,
   keep each test's run step in a constant, and when
   `tested_module == tracy_module` make the new step depend on it.
2. **The root forwards it.** Add `"test-unit-tracy"` to the list at
   `build.zig:87`.
3. **`-Dpackages`.** In the root's `build`, declare the option
   `packages` as `[]const []const u8`: the package directories
   `test-all` and `check-all` run in, given more than once or as one
   comma-separated value. Split each value at its commas. Pass the names
   to `addStepInEveryPackage`, which then runs in a package only when no
   name was given or the package is among them.
   - A name that is no package fails the step: make it depend on
     `b.addFail(...)` with a message that names the unknown package and
     lists the real ones. `examples/template/build.zig` uses
     `b.addFail`.
   - An option given with no name in it (`-Dpackages=`) runs in no
     package.
4. **A cache directory for each package under a shared one.** In
   `runInPackage`, when the environment has `ZIG_LOCAL_CACHE_DIR` (read
   `b.graph.environ_map`), set the child's to a directory inside it
   named for the package, its `/` written as `-`, with
   `run.setEnvironmentVariable`. CI sets that variable to one directory
   for a whole job; packages that share one overwrite each other's
   entries, each having a `build.zig` and a `src/root.zig` of its own,
   so every run rebuilds them. This is the one place a comment is
   earned: say that it prevents that.
5. **The document.** In `docs/development.md`'s table under *The root's
   steps*, add a row for `zig build test-unit-tracy`, and say in the
   rows of `test-all` and `check-all` what `-Dpackages` does.

**Check.**

- `timeout 600 zig build -l` lists `test-unit-tracy`.
- `timeout 600 zig build test-unit-tracy --summary all` runs one test
  binary, `zui_tracy`'s, and passes.
- `timeout 600 zig build test-unit-tracy -Dzui-tracy=true -Dtarget=x86_64-linux-gnu --summary all`
  passes with Tracy's client linked.
- `timeout 600 zig build check-all -Dpackages=themes,gpu --summary all`
  lists two runs, `zig build check in themes` and
  `zig build check in gpu`, and no other package.
- `timeout 600 zig build check-all -Dpackages=nowhere` fails, and its
  message names `nowhere`.
- `timeout 600 zig build check-all` with no option still runs in all 19
  packages.
- `timeout 600 zig build check` and
  `timeout 600 zig build test-unit-1 -Dtest-filter=tracy` still pass.

**Subjects.** `Run zui_tracy's tests alone as test-unit-tracy`;
`Let test-all and check-all run in the packages named`.

#### A4 — The script that picks the jobs lists what a change reaches, and is tested

**Goal.** `.github/scripts/affected_packages.py` also prints the
packages a change reaches as one comma-separated line, for the working
tree as well as for a commit, and has tests that run with nothing but
Python's standard library.

**Needs.** Nothing.

**Owns.** `.github/scripts/`. Not the workflows: C1 adds the tests to
CI.

**Ground.** The script is 101 lines. `main` (from `:71`) prints one
`name=true` or `name=false` line for each package, `root-build=`, and
for each `--matrix NAME=a,b` a JSON list of those of `a,b` that are
reached. `changed_files` (`:51`) returns `None`, meaning everything, for
an empty or unknown base.

**Steps.**

1. **`affected=`.** After the lines it prints today, print `affected=`
   followed by every reached package, comma-separated, in the order of
   `package_directories()`. Nothing reached prints `affected=` with
   nothing after it.
2. **`--list NAME=a,b`.** Like `--matrix`, given any number of times,
   but printing `NAME=` followed by those of `a,b` that are reached,
   comma-separated, and not a JSON list. An unknown package is the same
   error `--matrix` gives. A workflow can hand such a line straight to
   `-Dpackages=`.
3. **`--working-tree`.** With this flag the change is the working tree
   against the base: `git diff --name-only <base>`, and also the
   untracked files `git ls-files --others --exclude-standard` lists.
   `--head` and `--working-tree` together are an error.
4. **Tests.** Write `.github/scripts/test_affected_packages.py` with
   `unittest`. Each test makes a small repository in a temporary
   directory with `git init`: a root `build.zig.zon`, and packages
   `core`, `leaf` (which names `core` by `.path`) and `alone` (which
   names nothing), each a `build.zig.zon` and one source file,
   committed. It then changes a file, commits, runs the script there
   with `subprocess`, and reads the lines it prints. Cover at least:
   - a change in `core` reaches `core` and `leaf`, not `alone`, and
     `affected=core,leaf`;
   - a change in `leaf` reaches `leaf` alone;
   - a change to the root's `build.zig` sets `root-build=true`;
   - an empty base, and a base that is no commit, reach every package;
   - a change under `.github/workflows/ci.yml` reaches every package;
   - `--matrix` and `--list` print only the reached ones of those they
     were given, and fail on a name that is no package;
   - `--working-tree` sees an uncommitted change and an untracked file.
5. **Every package has a job.** Add one more test, which reads this
   repository's own `.github/workflows/ci.yml` as text: every directory
   with a `build.zig.zon` below the root must appear in the workflow,
   either as `outputs.<its name with / written as ->` or in the value of
   a `--matrix` or `--list` argument. It passes today; it fails when
   someone adds a package and no job.

**Check.**

- `python3 -m unittest discover -s .github/scripts -p 'test_*.py' -v`
  passes.
- `python3 .github/scripts/affected_packages.py HEAD~1 --list small=themes,gpu`
  prints the lines it printed before, then `affected=...` and
  `small=...`.
- `python3 .github/scripts/affected_packages.py "" | rg -c '=true'`
  prints 20: every package and `root-build`.

**Subject.**
`List what a change reaches, and test the script that says so`.

### 6.4 Wave B

The three `smoke` packages are the same recipe in three places. A
`smoke` step runs a package's windowed or printed checks, the ones a
test binary cannot hold, with their arguments written once, in
`build.zig`.

**The recipe.** For each run the step makes:

- `b.addRunArtifact(<the executable>)`, then `addArgs` with the run's
  arguments;
- set `has_side_effects = true` on it, so it runs every time and is
  never answered from the cache: what it checks depends on the display,
  not only on its inputs;
- make it depend on the step of the run before it, so the runs go one at
  a time. Two windows opened at once on a software renderer fail each
  other's timing;
- make `smoke` depend on the last.

A run passes by its exit code. Do not match its output.

#### B1 — `zig build smoke` on the native host

**Needs.** A2.

**Owns.** `hosts/native/build.zig`, `hosts/native/README.md`.

**Ground.** `hosts/native/build.zig` makes the tour, the test card and
the theme example in `addTour`, `addTestCard` and `addTheme`, each of
which returns nothing and returns early when the sokol renderer's
package has not yet declared its module. CI runs them at `ci.yml:546` to
`:587`.

**Steps.**

1. Have `addTour`, `addTestCard` and `addTheme` return the executable
   they make, `?*std.Build.Step.Compile`, and `null` where they return
   early today.

2. In `build`, declare the step `smoke`: "Run the theme's check, the
   tour through every screen and the test card's scenes and script, each
   in a window (needs a display)". By the recipe, in this order:

   - the theme example with `--check`;
   - the tour with `--visit-every-screen 30`;
   - the test card with `--frames 6`;
   - on Linux only, the test card with `--script`.

   When an executable is `null`, `smoke` has no runs.

3. Add `smoke` to the table in the *Development* section of
   `hosts/native/README.md`, and bring the tour's usage there up to date
   with A2's flags.

**Check.**

- `timeout 600 zig build check` from `hosts/native/`.
- With a Wayland display: `timeout 300 zig build smoke; echo "exit $?"`
  prints `exit 0`. Then
  `timeout 300 env ZUI_HOST_BACKEND=x11 zig build test-card -- --script`
  still passes where an X server runs.
- Without a display, report that the step was compiled and not run.

**What to expect.** A pass on this desktop does not prove a pass in CI:
CI's headless Weston opens a window of another size, and a page whose
layers grow with its width has passed here and overflowed there before.
C1 runs this step in CI's container. If the tour's full run is not clean
here, rule 6 applies.

**Subject.** `Run the native host's windowed checks as one step, smoke`.

#### B2 — `zig build smoke` in the terminal

**Needs.** A2.

**Owns.** `renderers/terminal/build.zig`,
`renderers/terminal/examples/test_card.zig`,
`renderers/terminal/README.md`.

**Ground.** CI runs three commands after the tests (`ci.yml:370` to
`:379`): `zig build tour -- --dump --every-screen`;
`zig build test-card -- --dump --check`, piped to
`grep "diagnostics ok: true"`; and
`zig build test-card -- --dump --script`.
`renderers/terminal/examples/test_card.zig` logs "diagnostics ok" at
`:141`, `:184` and `:254` and does not fail on `false`. `build.zig` adds
`--snapshots <directory>` itself when the arguments after `--` hold
`--check` or `--approve` (`namesSnapshotAction`).

**Steps.**

1. In `renderers/terminal/examples/test_card.zig`, after each of the
   three log lines, return `error.DiagnosticsNotOk` when the value
   logged is false.

2. In `build.zig`, declare `smoke`: "Print every screen of the tour a
   terminal is offered, failing on text cut short, compare the test
   card's cells with its snapshots, and run its script". By the recipe,
   in this order:

   - the tour with `--dump --every-screen`;
   - the test card with `--dump --check --snapshots` and then the
     snapshots' directory as
     `addDirectoryArg(test_card_dependency.path("snapshots"))`;
   - the test card with `--dump --script`.

   The interactive steps set `stdio = .inherit` for the terminal's sake;
   these runs must not. The first prints megabytes: capture its standard
   output with `captureStdOut` and use the result nowhere, so the log
   keeps only what fails. `std/Build/Step/Run.zig` shows the options it
   takes.

3. Add `smoke` to the table in the *Development* section of
   `renderers/terminal/README.md`.

**Check.**

- `timeout 600 zig build test` and `timeout 600 zig build check` from
  `renderers/terminal/`.
- `timeout 600 zig build smoke; echo "exit $?"` prints `exit 0` and no
  screen's glyphs.
- `timeout 600 zig build test-card -- --dump --check` still prints and
  passes.

**Subject.** `Run the terminal's dumps as one step, smoke`.

#### B3 — `zig build smoke` in the template

**Needs.** Nothing.

**Owns.** `examples/template/build.zig`, `examples/template/README.md`.

**Ground.** CI runs `timeout -k 10 120 zig build run -- --frames 120`
(`ci.yml:610`). `build.zig` makes the app only for Windows and Linux,
and only once the sokol renderer's package has declared its module.

**Steps.**

1. Declare `smoke`: "Draw 120 frames of the app in a window, then close
   it (needs a display)", one run by the recipe, the app with
   `--frames 120`. Where `build` returns before making the app, `smoke`
   has no run.
2. Add it to *Build and run* in `examples/template/README.md`.

**Check.** `timeout 600 zig build check` from `examples/template/`; with
a display, `timeout 120 zig build smoke; echo "exit $?"` prints
`exit 0`.

**Subject.** `Run the template's window check as a step, smoke`.

#### B4 — The gate

**Goal.** `zig build gate` runs §5.4's commands for the packages a
change reaches, natively. The `pre-push` hook runs it in place of CI in
a container.

**Needs.** A3 and A4.

**Owns.** `tools/ci/gate.py` (new), `.githooks/pre-push`, `build.zig`
(the `gate` step, and the description of `ci`), and in
`docs/development.md` the table under *The root's steps* and the
sections *Git hooks* and *CI on this machine*.

**Ground.** `.githooks/pre-push:21` runs `tools/ci/local_ci.py` under
`timeout 600`, with `--all` for a ref the remote does not have.
`build.zig:122` to `:127` make the step `ci`. `tools/ci/local_ci.py`'s
`prepare_worktree` keeps a worktree at `.git/local-ci/worktree`, and its
`CROSS_CHECKS_NEEDING_AN_SDK` names the one cross-check that cannot run
here.

**Steps.**

1. **`tools/ci/gate.py`,** in Python's standard library alone, run as
   `python3 tools/ci/gate.py [--base <commit>] [--head <commit>] [--all] [--list]`:
   - **The change.** With `--head`, that commit against `--base`.
     Without it, the working tree against `--base`. The base defaults to
     the branch's upstream; with no upstream, or with `--all`, every
     package is reached.
   - **What it reaches.** Run `.github/scripts/affected_packages.py`
     with the same base, and `--head` or `--working-tree`, and read its
     `affected=` and `root-build=` lines. When nothing is reached and
     the root's build is untouched, print that there is nothing to check
     and exit 0.
   - **Where.** Without `--head`, here. With `--head`: here, when
     `git status --porcelain` is empty and `HEAD` is that commit;
     otherwise in a worktree kept at `.git/local-ci/gate-worktree`, made
     and brought to the commit as `prepare_worktree` does, with
     `ZIG_GLOBAL_CACHE_DIR` set to `.git/local-ci/gate-global-cache` so
     that it shares no cache with the working tree.
   - **The commands** of §5.4, in order, each printed before it runs and
     timed after, stopping at the first that fails with its exit code.
     Leave `-Dpackages` out when every package is reached.
   - **macOS.** Step 6 leaves out `renderers/sokol`, whose check needs
     macOS's SDK. Try `zig build check -Dtarget=aarch64-macos` in
     `hosts/native/`: if it fails for want of a host or an SDK, leave
     that package out too. Keep the packages left out in one table in
     the script, each with its reason, and print them when they are
     skipped.
   - `--list` prints the commands and runs none.
2. **The step.** In the root's `build.zig`, add `gate` as `ci` is added,
   running `python3` on the script with the arguments after `--`: "Check
   what the working tree changes since its upstream, natively:
   formatting, check for this machine, Windows and macOS, and the Debug
   tests of the packages it reaches (`-- --help`)". Change `ci`'s
   description to say it reruns CI's Linux jobs in a container and is no
   longer what a push runs.
3. **The hook.** In `.githooks/pre-push`:
   - run `timeout 600 python3 tools/ci/gate.py --head "$local_commit"`
     with the base as now, in place of the line that runs `local_ci.py`;
   - skip a ref under `refs/tags/`: a tag names a commit that was pushed
     on a branch;
   - for a branch the remote does not have, use
     `git merge-base "$local_commit" refs/remotes/origin/main` as the
     base when it exists, and `--all` only when it does not;
   - ask for `python3` where it asks for `uv`, and change its messages
     and its first comment to name the gate.
4. **The documents.** In `docs/development.md`: a row for
   `zig build gate` under *The root's steps*, and `ci`'s row brought up
   to date; the `pre-push` bullet of *Git hooks*; and *CI on this
   machine* rewritten as two parts, the gate first, then `zig build ci`
   as the way to rerun one of CI's Linux legs in its container.

**Check.**

- `python3 tools/ci/gate.py --all --list` prints seven kinds of command
  and runs none.
- With a clean tree at its upstream: `timeout 600 zig build gate` says
  there is nothing to check.
- Add a blank line to `core/src/id.zig` and do not commit it:
  `time timeout 600 zig build gate` runs §5.4's commands for core and
  every package that names it, and passes. Report the time. Then
  `git checkout core/src/id.zig`.
- Add a blank line to `themes/src/root.zig` the same way: the gate runs
  for `themes` and the packages that name it, and not for `gpu`. Restore
  the file.
- `sh -n .githooks/pre-push` prints nothing.
- If the first timed run takes more than 300 s, run it again with
  `--summary all` added to the `test-all` command by hand, and report
  the three slowest packages. Do not drop a command to make the time.

**Subjects.**
`Check a change natively before a push, as zig build gate`;
`Run the gate from the pre-push hook`.

### 6.5 Wave C

#### C1 — The workflows, second pass

**Goal.** `ci.yml` is §5.2's table: 28 jobs for a core change, each
calling the steps and flags that waves A and B added.

**Needs.** Every package of waves A and B, landed.

**Owns.** `.github/`, and the section *CI* of `docs/development.md`.

**Ground.** Confirm that these exist before starting: `zig build -l`
lists `test-unit-tracy` and `gate` at the root, and `smoke` in
`hosts/native/`, `renderers/terminal/` and `examples/template/`;
`python3 .github/scripts/affected_packages.py "" --list a=themes` prints
`a=themes`;
`rg -n "visit-every-screen|list-screens" apps/tour/src/root.zig` finds
both flags.

**Slices.** Each is one commit, in this order, each with its bullets of
`docs/development.md`'s *CI* section and rule 8's two commands.

1. **Tracy's tests alone, in core's jobs.** Each `tests` leg of `core`
   runs `zig build test-unit-tracy -Dzui-tracy=true` after what it runs
   now, joined by `&&`. Remove the three `Tracy` legs.
   - Subject: `Test zui_tracy with its client, not all of core again`.
2. **The 32-bit tests and the other targets in one job.** The legs
   `unit tests x86-linux` and `checks for six targets` become one leg,
   `32-bit tests and other targets`: the first leg's command, then the
   second's. It keeps a cache.
   - Subject:
     `Run core's 32-bit tests and cross-target checks in one job`.
3. **The pure packages in three jobs.**
   - In `changes`, add to the script's command line:
     `--list packages-tour=apps/tour`,
     `--list packages-drawn=apps/test_card,apps/review,draw`,
     `--list packages-small=text/glyphs,text/fonts,text/truetype,gpu,themes,examples,renderers/webgl,profile`
     and `--list packages-snapshots=apps/test_card,apps/review`. Give
     the job an output for each. Remove `--matrix pure-packages=...` and
     its output.

   - Replace `packages` with three jobs, one for each of the first three
     lists, named as §5.2's rows 13 to 15. Each runs when its list is
     not empty, `if: needs.changes.outputs.packages-tour != ''`, from
     the repository's root, with one cache of its own, these four steps,
     the list written here as `<list>`:

     ```sh
     zig build test-all -Dpackages=<list>
     zig build check-all -Dpackages=<list>
     zig build check-all -Dtarget=x86_64-windows -Dpackages=<list>
     zig build check-all -Dtarget=aarch64-macos -Dpackages=<list>
     ```

   - In the Windows and macOS job for the snapshots and the terminal,
     the two snapshot steps become one,
     `zig build test-all -Dpackages=${{ needs.changes.outputs.packages-snapshots }}`,
     run from the root when that list is not empty.

   - Subject:
     `Test the pure packages in three jobs, by the packages a change reaches`.
4. **The display packages call what the code now holds.**
   - **raylib:** the tour's cycle is
     `xvfb-run --auto-servernum zig build tour -- --hidden --visit-every-screen 50`,
     with no `tee` and no `grep`. The screenshot loop takes its screens
     from the program:
     `for screen in $(zig build tour -- --list-screens); do`, which
     opens no window. The test card's `--hidden --frames 6` loses its
     `tee` and `grep`. The review's step keeps its `grep`: the review
     was not changed.
   - **The native host on Linux:** the steps for the theme, the tour,
     the test card's frames and its script on Wayland become one,
     `timeout 300 zig build smoke`, with `LIBGL_ALWAYS_SOFTWARE: "1"`.
     The script on X11 stays as it is.
   - **The terminal,** on all three operating systems: the three steps
     after `zig build check` become `zig build smoke`.
   - **The template:** its last step becomes
     `timeout -k 10 120 zig build smoke`.
   - Subject: `Call each package's smoke step from CI`.
5. **CI tests the script that picks its jobs.** Add to `lint`:
   `python3 -m unittest discover -s .github/scripts -p 'test_*.py'`. In
   `.github/scripts/test_affected_packages.py`, add a test that every
   package `ci.yml` names in a `--list` beginning `packages-` is in
   `full.yml`'s list of packages, so that a package added to one is
   added to the other.
   - Subject: `Test in CI the script that picks CI's jobs`.

**Check.**

- Rule 8's two commands after each slice. After the last, the second
  prints 20 lines that start with `container`.
- `rg -n "diagnostics ok" .github/workflows/ci.yml` finds only the
  review's step.
  `rg -n -e "--cycle" -e "--frames 300" -e "--frames 600" .github/`
  finds nothing.
- Run CI's own container on what changed most, once, after the last
  commit:
  `timeout 600 uv run --quiet --script tools/ci/local_ci.py --all --only "hosts/native|renderers/raylib: test, check|renderers/terminal|examples/template"`.
  It needs Docker; if Docker cannot be reached, say so. This is where
  the tour first draws its last screens in CI's Weston window.

**What to expect.** As in A2: a full run may fail on a screen the old
one never drew. Rule 6 applies. Keep the old command for that one
target, in that one step, say so in the report, and change everything
else.

### 6.6 Wave D

#### D1 — The documents, and the proof

**Goal.** CLAUDE.md and `docs/development.md` describe the pipeline as
it now is, by naming steps and stages, and the numbers this plan
promised are measured.

**Needs.** C1.

**Owns.** `CLAUDE.md`, `docs/`, `README.md`, and the *Development*
section of any package's `README.md`.

**Steps.**

1. **Lose nothing first.** Read CLAUDE.md's *Every check* sentence by
   sentence. Where it states a fact about a package that the package's
   own `README.md` does not (what a check needs, an environment
   variable, a line it must print), add the fact to that README's
   *Development* section. Only then go on.

2. **CLAUDE.md, *Verifying*.** Replace the two sections *While working,
   and at the end of a session* and *Every check*, and the table after
   them, with the text below, changed only where a name differs from
   what landed. Keep the bullets that follow the table (the ten-minute
   limit, the dual boot, the `turbo` command, wall-clock times, a
   failing check, heredocs) as they are.

   ```markdown
   ### The stages

   Most of a check's time is compiling, not running, so each check runs at
   the cheapest stage that can catch what it exists to catch.

   - **While working,** after each change: Debug, on this machine's target,
     in the package changed, with the narrowest step that covers the
     change. In core that is `test-unit-1` or `test-unit-2`, and
     `test-compile-errors` only when a contract check or its message
     changed. `-Dtest-filter=<text>`, given once or more, compiles and runs
     only the tests whose names contain the text; every package's test
     steps take it.
   - **A commit within a session** needs `zig build fmt` and the checks of
     *while working* green for what it changed.
   - **Before the session's last commit,** `zig build gate`: formatting,
     `check` for this machine, Windows and macOS, and the Debug tests of
     every package the change reaches. The `pre-push` hook runs it on the
     commit pushed. A failure found then is fixed in a new commit.
   - **After a push,** CI runs each kind of coverage once
     (`.github/workflows/ci.yml`), and each night the full matrix runs the
     release modes, the sanitizer and the options
     (`.github/workflows/full.yml`). `docs/development.md` lists both.

   ### What the gate cannot run

   Run these yourself when your change reaches them and this machine has
   what they need. CI runs them on every push that reaches them.

   | When you changed | Run | It needs |
   |---|---|---|
   | `hosts/native/`, the sokol renderer, the tour or the test card | `zig build smoke` in `hosts/native/` | a Wayland compositor |
   | `renderers/terminal/`, the tour or the test card | `zig build smoke` in `renderers/terminal/` | nothing |
   | `examples/template/` | `zig build smoke` in `examples/template/` | a Wayland compositor |
   | `renderers/raylib/` or `renderers/sokol/` | `zig build conformance` in the package | a display |
   | `hosts/web/`, `renderers/webgl/`, `text/`, the tour, or core's wire | `test-demo`, `test-input`, `test-draw`, `test-host` and `test-site` in `hosts/web/`, each under `timeout` | Node and Chromium |
   | index or hash arithmetic | `zig build test-unit -Dtarget=x86-linux` | nothing |
   | a host service | `zig build services -- --check` in `hosts/native/` | a desktop session, which CI has not |
   | a source, an atomic or a conformance suite | `zig build test-unit -Dzui-sanitize-thread=true` | Linux |
   | `zui_tracy` or a trace zone | `zig build test-unit-tracy -Dzui-tracy=true` | the network, once |
   | a hot path | `zig build counts -- --compare <file>`, and `zig build bench -- --check-targets` in benchmarking mode | Valgrind |
   | anything claiming a speedup | `zig build bench-compare -- <base>` | benchmarking mode |
   | a shader's GLSL | `zig build shaders` in `renderers/sokol/`, and commit the `.glsl.zig` | |

   `zig build ci -- --only <regex>` reruns one of CI's Linux jobs in its
   container, for a failure that shows only there.
   ```

3. **CLAUDE.md, the rest.** *"Tackle the next item"* names *While
   working* in its steps 4 and 6: make each name the new section, *The
   stages*. Step 6 says to verify "before the session's last commit with
   every check the session's changes reach": write "with
   `zig build gate`, the rows of *What the gate cannot run* that the
   change reaches, and the item's own *Done when*". In *Where things
   go*: rewrite the rows *CI on this machine* and *CI* for the gate, the
   two workflows and `smoke`; add a row for a check that needs a window
   or prints (a `smoke` step in its package's `build.zig`); and correct
   the row at `CLAUDE.md:108`, which says `hosts/web/` names
   `renderers/sokol/` for `test-draw`.

4. **`docs/development.md`.** Read it whole against the code. *CI*, *Git
   hooks* and *CI on this machine* were written by A1, B4 and C1; make
   them agree with each other and with CLAUDE.md, and cut any sentence
   that repeats a command a step holds.

5. **`README.md`.** Where it lists the common build commands, add
   `zig build gate`.

6. **The wide checks, once.** From the root, each under `timeout 600`:
   `zig build fmt-check`; `zig build check-all`; `zig build test-all`;
   `zig build test -Doptimize=ReleaseSafe` from `apps/tour/` and from
   `apps/test_card/`, whose code A2 changed;
   `python3 -m unittest discover -s .github/scripts -p 'test_*.py'`.
   With a display, `zig build smoke` in the three packages that have
   one.

7. **The gate's time.** Add a blank line to `core/src/id.zig`, run
   `time timeout 600 zig build gate`, restore the file with
   `git checkout core/src/id.zig`, and record the time.

8. **The count.** After the commit,
   `timeout 600 uv run --quiet --script tools/ci/local_ci.py --all --list`
   prints 20 `container` lines.

**Check.** Steps 6 to 8 are the check.
`rg -n -e "--frames 600" -e "--frames 300" -e "overview" CLAUDE.md docs/development.md`
finds nothing.

**Report** also: the gate's time; every place a document still spells
out a command that a step holds, and why it was kept; and the text for
the **Status** of `16-defects:20-pipeline-in-stages`, which the
orchestrator writes, ending "waiting on CI" with §7's list.

**Subject.** `Describe the pipeline by its stages and steps`.

## 7. After the push

Only GitHub can show whether a push got cheaper, so the item waits there
once D1 has landed. The owner pushes; then, with `gh`:

1. **The run.** `gh run list --workflow CI --limit 3`, and for the
   newest run that reached core:

   ```sh
   gh api "repos/AaronJClausen/zui/actions/runs/<id>/jobs?per_page=100&filter=latest" --paginate \
     --jq '.jobs[] | select(.conclusion != "skipped") | [.name, .conclusion, .created_at, .started_at, .completed_at] | @tsv'
   ```

   Count the jobs, add up the time each ran, and take the run's wall
   time from the first line to the last.

2. **What to find,** in each of the first two runs that reach core:

   - at most 30 jobs;
   - under 140 runner-minutes;
   - under 10 minutes from start to end;
   - no job log with "Unable to reserve cache";
   - no failure that was not failing before. The Windows failures of
     F-04 are not this plan's: they stay until §8's item fixes them.

3. **The full matrix.** Start it once by hand,
   `gh workflow run full.yml`, and read it the same way. Every failure
   in it is either one of F-04's or a new item.

4. **Pages.** The first push that reaches `hosts/web/` still publishes:
   the Pages run's first job finds the renamed job and says
   `publish=true`.

5. **The record.** Write the numbers into the **Status** of
   `16-defects:20-pipeline-in-stages`, as its *Done when* asks, check
   §6.1's last box, and remove the item's row from the queue.

If a number is missed, do not tune it by guessing. Record what was
measured, name the three jobs that took longest, and take §8's first
candidates.

## 8. Later, and what was left out

These are not part of this plan's packages. Each becomes an item when
the owner wants it; D1's report lists them again.

- **The Windows failures on `main`** (F-04). An item of `16-defects` of
  its own, for a session on Windows.
- **The emulator.** With `smoke` steps and the gate,
  `tools/ci/local_ci.py` is needed only to run a command in CI's image.
  A program of a hundred lines that does only that, with CI's `apt`
  packages in one file both it and the workflows read, would let its 632
  lines go. Wait until the gate has been the hook for two weeks.
- **LLVM only where the linker needs it** (F-10). Try one run on GitHub
  with `linkThroughLlvmOnLinux` off, to learn whether Ubuntu's `crt1.o`
  needs it, before making it depend on the machine.
- **Compile time, again.** `16-defects:13-test-compile-time` cut it
  tenfold by measuring first. If the push's jobs are still slow, measure
  again with `tools/time_report.py` before changing anything.
  Candidates, none measured: the 256 compile-error cases as fewer
  compilations; modules' tests that import their module by name, so that
  several share a binary; fewer distinct `zui.Context` configurations
  among the tests.
- **Dependencies that only tests have.** `draw` names `apps/tour` and
  `apps/test_card` for its frame tests, so a change to the tour runs
  `draw`'s benchmarks and the review's jobs. Left out: the gain is a few
  runner-minutes, and a mistake in it is a job that silently does not
  run.
- **Tests that read the clock.** The conformance suites and
  `zui_profile`'s `io_tests.zig` sleep and compare against deadlines,
  and fail on a loaded runner. A stepped clock, or a job of their own
  that may be run again, is an item to plan.
- **`check-bench-tools` out of `test`.** It would save seconds of every
  `zig build test`, and changes what `test` means.

Left out on purpose, and not to be proposed again without a new reason:
loosening or deleting any check; running a subset of a test binary's
tests on a push; larger or self-hosted runners.

## 9. What is not known

- **How long the gate takes.** Under 5 minutes after a core change is an
  estimate from `16-defects:13-test-compile-time`'s 40 s for core's
  `test` and 12.5 s for the tour's; five packages compile through LLVM
  and may take most of it. B4 and D1 measure it.
- **Whether the tour's full run is clean.** No command has drawn its
  last screens on raylib or on the native host. A2, B1 and C1 each say
  what to do when one is not.
- **What a push will cost.** 28 jobs, about 110 runner-minutes and 7 to
  8 minutes are sums of the times the same commands took in run
  46068678125; jobs merged on one machine may gain from one another's
  builds or lose to a shared cache directory. §7 measures it.
- **How much of a job is compiling.** It is inferred: a cached local run
  takes under a second for most legs, and
  `16-defects:13-test-compile-time` measured 15 s of running in 149 s.
  No job was timed step by step inside `zig build`.
- **Whether the scheduled run's first job is right.** Its use of
  `gh api` follows `pages.yml`'s, and was not run.
