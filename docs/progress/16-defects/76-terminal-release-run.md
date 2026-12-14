## 16-defects:76-terminal-release-run — The terminal renderer runs in a release mode

`renderers/terminal` may run in no release mode anywhere: it is not in
the full matrix, and the check that every pushed package is there misses
it.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- The `packages` matrix in `.github/workflows/full.yml` (from line 101)
  has no `renderers/terminal`.
- `renderers/terminal` has its own job in `ci.yml` (line 549), not a
  `--list` group, so
  `test_every_package_a_push_lists_is_in_the_full_matrix`
  (`.github/scripts/test_affected_packages.py:201`) does not see it.

**Plan.** First confirm that no workflow runs its tests in ReleaseSafe
or ReleaseFast. If none does, add it to the full matrix, and make the
test cover packages that have a job of their own, with a case in its
tests.

**Done when.**

- [ ] `renderers/terminal`'s tests run in ReleaseSafe and ReleaseFast
  each night
- [ ] the affected-packages test fails when a package with its own push
  job is missing from the full matrix

**Waits for** nothing.

**Spec.** none: CI.

**Status.** Done: no workflow ran `renderers/terminal`'s tests in a
release mode; it is now in `full.yml`'s `packages` matrix, run in
ReleaseSafe and ReleaseFast each night, and `test_affected_packages.py`
checks that every package with a push job of its own (a `changes` output
of `ci.yml`) is run by `full.yml`, with a case that finds a missing one;
its 20 tests pass. Its release-mode tests were run on this machine
before landing; the nightly legs run on the next night `main` has moved.
