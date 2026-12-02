## 16-defects:23-review-run-by-exit-code — The review's run fails by its exit code

**Grounding** (at `2a76469`). The tour's and the test card's runs fail
by their exit code when a frame was not clean
(`apps/tour/src/root.zig:571`, `apps/test_card/src/root.zig:264`), but
the review's did not. Its raylib target called `zui_app.run` directly
(`renderers/raylib/examples/review.zig:31`), so a `--frames` run logged
`diagnostics ok: false` and exited 0, and CI's raylib job, to fail on
it, piped the run through `tee` and grepped the log for
`diagnostics ok: true` (`ci.yml:429-433`), which breaks the rule that a
check fails by its exit code and nothing greps its output. The review's
web target, `hosts/web/examples/review.zig`, runs in a worker through
`zui_app.runWith` with no frame limit and no process to exit, so it has
nothing to change.

**Plan.** The review keeps whether a run with a frame limit was clean,
as the tour does: every frame's and every examination's diagnostics ok,
and no layer or glyph atlas overflow, set when the app ends.
`zui_review.run` runs a target as `zui_app.run` does and fails with
`error.ReviewRunNotClean` when it was not. The raylib target calls it
and forwards `runWasClean`; CI's step is the plain run. The log line
stays, and nothing reads it.

**Done when.**

- [x] a `--frames` run of the review on raylib exits 0 when clean and
  with an error when a frame was not clean
- [x] a headless test shows a clean run clean and an unclean one not
- [x] no workflow greps the review's `diagnostics ok` line

**Waits for** None.

**Spec.** None.

**Status.** Done. `zui_review.App` sets `run_was_clean` in `deinit` of a
run with a frame limit and reports it through `runWasClean`;
`zui_review.run` returns `error.ReviewRunNotClean` after it. The
headless test in `apps/review/src/tests.zig` runs three frames to the
limit on the fake host, and sees the run clean, and not clean once a
frame was not ok; a run without a limit stays clean. The review's tests
pass in Debug, ReleaseSafe and ReleaseFast (15 of 15). On raylib with
`DISPLAY=:0`, `zig build review -- --hidden --frames 30` logged
`diagnostics ok: true` and exited 0, and with the run marked not clean
on purpose exited 1. CI's step is
`xvfb-run --auto-servernum zig build review -- --hidden --frames 30`.
