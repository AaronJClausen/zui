## 34-consumers:02-first-installs — The first installs from GitHub

What is published installs, from a machine that has only the published
repository.

**Grounding** (2026-12-07). `claude plugin validate` passes on the
marketplace and the plugin; Codex, `gh skill` and `npx skills` have not
been run on them. `gh skill install` takes the latest tagged release,
and `git tag` lists none.

**Plan.** Once the owner has pushed: make an app with `zig fetch` from
GitHub and an empty cache, and install the skills with each command of
`plugins/zui/README.md`. Correct the commands that differ. Ask the owner
whether to tag a release, which then decides what `gh skill` installs.

**Done when.**

- [ ] an app made from a fresh clone builds on the fetched package
- [ ] each documented install command was run and lists the six skills,
  or is corrected
- [ ] in a checkout of zui, neither Claude Code nor Codex offers the
  skills

**Waits for** nothing: `34-consumers:01-scaffold-and-skills` is pushed.

**Spec.** None.

**Status.** Not started. On 2026-12-18 the owner chose to tag no release
yet: the installs are tried against `main`, and a command that pins a
version waits for the first tag.
