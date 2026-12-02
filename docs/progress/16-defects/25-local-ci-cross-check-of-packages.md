## 16-defects:25-local-ci-cross-check-of-packages — Local CI checks the snapshot packages for Windows and macOS

**Grounding** (at `2a76469`). For a job on a Windows or macOS runner,
`local_ci.py` runs no job but a leg per `zig build` command in it,
`zig build check -Dtarget=<cross>` with the command's `-D` options
(`zig_build_flags`, `tools/ci/local_ci.py:262`, `legs_of` `:279`). The
snapshots job runs `zig build test-all -Dpackages=...` at the root
(`.github/workflows/ci.yml:335`), so its leg was
`root: check x86_64-windows -Dpackages=apps/test_card,apps/review`,
which compiles only the root's `check`: `-Dpackages` reaches only
`test-all` and `check-all` (`addStepInEveryPackage` in `build.zig`), so
the leg repeated the leg of `zig build check` and compiled neither
package for the target.

**Plan.** A `test-all` or `check-all` given `-Dpackages` becomes a leg
of `zig build check-all`, with the same `-Dpackages` and the cross
target, named by its step.

**Done when.**

- [x] `local_ci.py --all --list` shows
  `root: check-all x86_64-windows -Dpackages=...` and the same for
  macOS, and no leg that repeats the root's `check` with `-Dpackages`
- [x] the leg's command passes here

**Waits for** nothing.

**Spec.** None.

**Status.** Done. `zig_build_cross_checks` names the step with the
flags, and a leg is keyed by directory, step, target and flags. The legs
now are
`root: check-all x86_64-windows -Dpackages=apps/test_card,apps/review`
and the same for `aarch64-macos`, 20 `container` legs as before.
`zig build check-all -Dpackages=apps/test_card,apps/review` passes for
`-Dtarget=x86_64-windows` and for `-Dtarget=aarch64-macos`.
