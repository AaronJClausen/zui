## 16-defects:27-lint-job-name — The lint job is named for what it runs

**Grounding** (at `2a76469`). The job `lint` in
`.github/workflows/ci.yml` is named `root: format, docs and check`
(`:81`), and its steps also test the scripts that pick and reproduce
CI's jobs (`:93`). On 2026-11-29 `gh api` answered that `main` has no
branch protection ("Branch not protected", 404) and that its rulesets
are `[]`, so no required check names the job; no other file names it by
this text.

**Plan.** Rename the job's `name:` to
`root: format, docs, check and CI's scripts`, keeping the id `lint`.

**Done when.**

- [x] the name is the new one, the workflows parse, and no live document
  names the old one

**Waits for** nothing.

**Spec.** None.

**Status.** Done. The owner approved the new name. The workflows parse
with PyYAML, and `local_ci.py --all --list` prints 20 `container` legs.
