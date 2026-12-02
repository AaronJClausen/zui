## 16-defects:24-raylib-smoke — raylib's runs are one smoke step

**Grounding** (at `2a76469`, after
`16-defects:23-review-run-by-exit-code`). `hosts/native/`,
`renderers/terminal/` and `examples/template/` have a `smoke` step that
CI calls (`hosts/native/build.zig:174`), but `renderers/raylib/` had
none: its job spelled out four runs as steps of its own, the tour's
visit of every screen, the test card's scenes, the test card's script
and the review (`ci.yml:417-433`), so a person reproducing the job here
had to type each one, and CLAUDE.md's *What the gate cannot run* had no
row for it.

**Plan.** A `smoke` step in `renderers/raylib/build.zig`, as
`hosts/native/build.zig`'s: a table of runs of the installed
executables, each with `--hidden`, each rerun every time and after the
one before. CI's job calls it. The screenshots stay a step of their own:
each takes its own absolute path and screen name, and a flag that takes
a screenshot of every offered screen would add to the tour's options
what only this job uses.

**Done when.**

- [x] `zig build smoke` in `renderers/raylib/` runs the tour through
  every screen, the test card's scenes and script and the review, and
  passes under a display
- [x] CI's raylib job calls it, and CLAUDE.md, `docs/development.md` and
  the package's `README.md` say so

**Waits for** None.

**Spec.** None.

**Status.** Done. `smoke` runs `tour --hidden --visit-every-screen 50`,
`test-card --hidden --frames 6`, `test-card --hidden --script` and
`review --hidden --frames 30`, one after another; each fails by its exit
code. It passes here under `DISPLAY=:0` (the tour drew 650 frames, the
test card 6, the review 30, each with diagnostics ok). CI's raylib job
has one step, `xvfb-run --auto-servernum zig build smoke`, then the
screenshot loop; the job's other steps are as before. The job's first
run under Xvfb is read with `16-defects:20-pipeline-in-stages`.
