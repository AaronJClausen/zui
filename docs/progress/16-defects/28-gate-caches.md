## 16-defects:28-gate-caches — The gate and test-all share no cache between checkouts and fetch nothing

**Grounding** (at `6785050`). When `ZIG_LOCAL_CACHE_DIR` is set,
`runInPackage` in `build.zig` (`:260-266`) gives each package's build a
directory of its own inside that one, so every checkout and worktree on
the machine that has the variable set shares those directories, and
parallel worktrees overwrite each other's entries and can be served a
stale binary. `tools/ci/gate.py` (`:124`) gives the gate's worktree, for
a `--head` that is not the clean working tree, a `ZIG_GLOBAL_CACHE_DIR`
of its own, `.git/local-ci/gate-global-cache`, which starts empty, so
its first run fetches sokol and raylib over the network and fails
offline.

**Plan.** `runInPackage` removes `ZIG_LOCAL_CACHE_DIR` from the
environment of the package's build, with `removeEnvironmentVariable`, so
each package uses its own `.zig-cache` inside the checkout, which
`.gitignore` already names. The gate stops setting
`ZIG_GLOBAL_CACHE_DIR` for its worktree and keeps dropping
`ZIG_LOCAL_CACHE_DIR` there. The paragraphs of `docs/development.md`
that describe both change with them.

**Done when.**

- [x] with `ZIG_LOCAL_CACHE_DIR` set, `test-all` leaves no directory of
  a package in it, and the packages' own `.zig-cache` directories are
  used
- [x] the gate's worktree run uses the environment's global cache and
  creates none of its own
- [x] no live document names `gate-global-cache` or a per-package
  directory of `ZIG_LOCAL_CACHE_DIR`

**Waits for** nothing.

**Spec.** None.

**Status.** Done. With `ZIG_LOCAL_CACHE_DIR` set to an empty directory,
`zig build test-all -Dpackages=themes,text/glyphs` passed, the directory
held only the root build's own `h`, `o`, `tmp` and `z`, and
`themes/.zig-cache` and `text/glyphs/.zig-cache` were written. The gate
run with `--head 17b9821 --base 17b9821~1`, which builds in
`.git/local-ci/gate-worktree` and reaches `profile`, passed all six
commands in 32 s and created no `gate-global-cache`; `profile` has no
lazy dependency, so that run shows no fetch for it, and the first run of
a package with sokol or raylib in that worktree is the one to read.
`.zig-cache/` is ignored in every package. `tools/ci/local_ci.py` names
a local cache of its own inside its container's cache directory for each
package, never one shared with a checkout, and is unchanged. A
`gate-global-cache` directory left by earlier runs, if one exists in a
checkout's `.git/local-ci/`, is no longer read and can be deleted.
