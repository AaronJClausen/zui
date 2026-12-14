## 16-defects:77-clean-trim-docstring — clean.py says who trims the caches

`tools/clean.py` says the nightly cleanup runs `--trim`, but no workflow
runs `clean.py`.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- Line 5 of `tools/clean.py`: "`--trim` … as the nightly cleanup runs
  it".
- `.github/workflows/cache-cleanup.yml` deletes caches with `gh cache`
  alone (line 36).

**Plan.** First confirm no workflow or hook runs `clean.py --trim`. If
none does, correct the docstring to say what `--trim` trims and who runs
it; if a nightly trim was meant, say what it should be and ask the
owner.

**Done when.**

- [ ] `clean.py`'s docstring says only what runs it

**Waits for** nothing.

**Spec.** none: tools.

**Status.** Done: no workflow, hook or script runs `clean.py --trim`
(`zig build clean` passes no `--trim`, and the cache cleanup workflow
deletes with `gh cache`), so its docstring now says it is run by hand.
No behaviour changed.
