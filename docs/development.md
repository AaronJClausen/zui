# Development

The root is the package `zui` that users fetch. It re-exports core's
modules and runs core's steps under the same names. Every other package
is a directory of its own (see [the README](../README.md#packages)),
with its own `test` and `check` and a README that lists its other steps.

## The root's steps

Run these from the root. `zig build -h` lists the options, such as
`-Dtest-filter`, `-Dzui-debug` and `-Dzui-tracy`. `core/` alone also
takes `-Dzui-stats=off|basic|detailed`, the level `zui_stats` is built
at, `off` by default; no application collects at it yet.

| Step | What it does |
|---|---|
| `test` | `test-unit`, `test-compile-errors` and `check-bench-tools` |
| `test-unit` | the unit tests, in the selected optimize mode |
| `test-unit-1`, `test-unit-2`, `test-unit-3` | the three shards of `test-unit`: zui's own tests with the benchmark tools'; `zui_widgets`, `zui_widgets_views`, `zui_appearance` and the small modules; then `zui_testing`, `zui_app`, `zui_debug`, `zui_async`, `zui_wire`, `zui_widgets_data`, `zui_design`, `zui_curves` and `zui_motion` |
| `test-unit-tracy` | `zui_tracy`'s tests alone, the only unit tests `-Dzui-tracy` changes |
| `test-compile-errors` | check every compile error's message |
| `check-bench-tools` | type-check `counts`, `bench-compare` and `bench-report` |
| `check` | type-check zui for the selected target |
| `profile-zone-cost` | print what one zone of `zui_profile` costs (see [benchmarking.md](benchmarking.md#what-a-zone-of-zui_profile-costs)) |
| `cldr` | fetch the CLDR release pinned in `core/build.zig.zon` and generate `core/zui_locale/cldr/`; commit its output |
| `docs` | generate API documentation into `zig-out/docs` |
| `bench` | run the benchmarks in ReleaseFast. `--` takes `--check-targets`, `--core <n>`, `--scenario <name>`, `--list-scenarios`, `--counters`, `--machine-json <path>`, `--results-dir <dir>` and `--json <path>`. `ZUI_BENCH_LAYOUT_SEED=<n>` moves the memory, `-Dbench-layout-seed=<n>` the code |
| `bench-install` | install the benchmark executable, which `bench-compare` runs one scenario at a time |
| `bench-compare` | `-- <base> [<head>]`: alternate the benchmarks of two commits, pinned to one core, and report each change with its 95% interval; `-- --calibrate` saves this machine's noise bands. Any other argument prints its usage |
| `bench-report` | `-- <dir> [<commit>]`: set side by side each machine's results for one commit (see [Comparing machines](benchmarking.md#comparing-machines)) |
| `counts` | count each scenario's instructions per frame under Callgrind (x86_64 Linux with Valgrind); `-- --json <file>` saves them, `-- --compare <file>` fails on more than 2% growth |
| `new` | `-- <directory>`: make an app from [the template](../examples/template/README.md) |
| `test-all`, `check-all` | run `test` or `check` in every package, or in the `-Dpackages` given, as many side by side as the memory holds |
| `fmt`, `fmt-check` | format the Zig sources, or fail if one is not formatted |
| `fmt-md`, `fmt-md-check` | format the Markdown files, or fail if one is not formatted (see *Markdown*) |
| `gate` | check what the working tree changes (see *The gate*) |
| `ci` | rerun CI's Linux jobs in a container (see *Local CI*) |
| `clean` | delete every package's `zig-out`, `.zig-cache` and `zig-pkg`; `-- --help` lists its options |
| `warm` | build what the gate builds, a package at a time, so a gate after `clean` starts warm; `-- --help` lists its options |
| `hooks` | turn on the hooks in `.githooks/` and have `git blame` skip `.git-blame-ignore-revs`; run it once per clone |
| `install`, `uninstall` | Zig's default steps |

ThreadSanitizer (`-Dzui-sanitize-thread=true`) needs ASLR entropy of at
most 28 bits: `sudo sysctl vm.mmap_rnd_bits=28`.

## What `check` compiles

A package's `check` type-checks: it analyzes a program in full and
generates no code. Only the tests that `test` runs on this machine are
built whole, so a `test` after a `check` compiles nothing again. What
`check` cannot find is a program that does not link; `zig build install`
links a package's programs, and CI runs it for the native host, the
template and the samples.

On Linux, the packages that open the system's libraries at run time are
built against the glibc Zig carries, version 2.34, which lets Zig's own
backend and linker build them. The programs that link the system's
libraries, `hosts/native/` and what is built on it, go through LLVM and
LLD.

## Test seeds

Every package's `build()` sets the test seed to 0 unless
`GITHUB_ACTIONS` is set, so a local build does not rerun unchanged
tests. To rerun a CI failure with its seed (`--seed=0x…` in its
command):

```sh
GITHUB_ACTIONS=true zig build test --seed 0x1c3f9a2b
```

## Markdown

`zig build fmt-md` runs mdformat with `.mdformat.toml` and the plugin in
`tools/mdformat/`, through [uv](https://docs.astral.sh/uv/). Two
pitfalls:

- Indent a sub-list or paragraph in a numbered item to the item's text:
  3 spaces under `1.`, 4 under `10.`. Less indentation ends the list.
- A line break in a paragraph is lost when it is rewrapped. End the line
  with `\` to keep it.

## Git hooks

`zig build hooks` turns on the hooks in `.githooks/`:

- **`pre-commit`** checks what is staged: whitespace, build output,
  files over 1 MiB, `zig fmt`, `zig ast-check`, Markdown formatting, and
  the files a new compile-error case or module must stage with it.
- **`commit-msg`** refuses a `type:` prefix, a subject over 72
  characters or ending in a period, and a missing blank line after it.
- **`pre-push`** runs the gate on each pushed branch's commit and
  refuses the push when it fails.

`.claude/hooks/refuse-skipping-git-hooks.sh` stops Claude Code from
using `--no-verify`.

## CI

`.github/workflows/ci.yml` runs on a push to `main`, on a pull request
and by hand. A change to only Markdown, `docs/`, `assets/`,
`.githooks/`, `LICENSE`, `.editorconfig`, Dependabot's settings or the
Pages workflow runs nothing.

Its first job, `changes`, runs `.github/scripts/affected_packages.py`. A
package's jobs run when a file under it, or under a package it names by
`.path`, changed. Every package is reached by a change to `ci.yml`,
`.github/actions/` or `.github/scripts/`, by a manual run, and when the
base cannot be fetched. Every job fits `timeout-minutes: 10` (see
[CLAUDE.md](../CLAUDE.md#where-things-go), the *CI* row).

A push covers:

- the root: `fmt-check`, `docs`, `check` and the tests of
  `.github/scripts/` and `tools/ci/`, on every run;
- core: `test` on Linux, `test-unit` and `check-bench-tools` on Windows
  and macOS in two jobs each, `test-unit-tracy` with Tracy on all three,
  `test-unit`'s shards in ReleaseSafe on Linux, `test-unit` for 32-bit
  x86 Linux, and `check` for six other targets;
- the benchmarks of core and of `draw/`, failing on an allocation after
  `init`, and their instruction counts, failing on more than 2% growth
  over the base;
- `draw/`'s `test-exactness` on 32-bit x86 and ARM64 Linux, and its
  `test-wasm`, in Debug and ReleaseFast;
- the pure packages and `profile/`, in four jobs of `test-all` and
  `check-all` with `-Dpackages`, with `check-all` for Windows and macOS;
- `gpu/`'s shaders on Linux, Windows and macOS;
- `gpu/gl/` on llvmpipe and `gpu/vulkan/` on lavapipe: tests and checks;
- `gpu/direct3d/`, `renderers/gpu/` and `renderers/cpu/` on Windows:
  tests, `conformance` and checks;
- the test card's and the review's snapshots on Windows and macOS, and
  `renderers/terminal/`'s tests, `check` and `smoke` on all three OSes;
- `hosts/native/`: tests, `install` and `check` on Windows; on Linux
  under Weston, tests on Wayland and again on X11, `check`, `install`
  for ARM64 Windows, and `smoke`;
- `examples/template/` and `examples/`: tests, checks, `install` for
  Windows, and `smoke` under Weston;
- `hosts/web/`: tests and checks, then `test-demo`, `test-input`,
  `test-gpu`, `test-draw`, `test-host` and `test-site` in Node and
  headless Chrome.

`.github/workflows/full.yml` runs each day at 05:23 UTC when `main` has
moved, by hand, and on a tag `v*`. It adds:

- core's shards in ReleaseSafe on Windows and macOS, and in ReleaseFast
  on all three, and on 32-bit x86 Linux;
- core's `test` on Windows and macOS and its `test-unit` under
  ThreadSanitizer, in two jobs each, and `test -Dzui-debug=true`;
- each package of its `packages` matrix, and `hosts/web/`, in
  ReleaseSafe and ReleaseFast, and `hosts/web/`'s `test-demo` in
  ReleaseSafe;
- `hosts/native/`, `examples/template/` and `examples/` in ReleaseSafe,
  and the CPU the tour uses while idle.

GitHub reports a job stopped at its ten minutes and a job it never gave
a runner both as cancelled. The annotation on the run's page, and in
`gh run view <run>`, tells them apart: "exceeded the maximum execution
time", or "not acquired by Runner", which a rerun mends.

The Pages workflow publishes the site after CI passes on a push to
`main` that ran `test-site`, or by hand. The Cache cleanup workflow
deletes the caches no run can restore, after each CI run, daily and by
hand.

## CI on this machine

### The gate

`zig build gate`, and the `pre-push` hook, run `tools/ci/gate.py`. It
asks `affected_packages.py` which packages the change since the upstream
branch reaches. Then it runs these, natively and in Debug, and stops at
the first failure:

1. `zig build fmt-check`;
2. `zig build check`;
3. beside it, when core is reached, `check` for `wasm32-freestanding`
   and `powerpc-linux`;
4. `check-all` in the packages reached, for this machine,
   `x86_64-windows` and `aarch64-macos`;
5. `test-all` in the packages reached.

Each command waits for a build slot, and one that passed on the same
committed files, in any worktree, is not run again: a gate stopped by
its time limit continues where it was, and a push after a gate checks
nothing twice. `-- --again` runs every command.

`-- --help` lists its options. The gate runs no release mode and nothing
that needs a display, a browser or a container. Run those by hand first,
as `CLAUDE.md`'s
[*What the gate cannot run*](../CLAUDE.md#what-the-gate-cannot-run)
lists.

### Builds in several worktrees

One build of zui uses every core and several gigabytes, and two or three
at once can swap. `python3 tools/ci/build_slot.py <command>` runs a
command once one of the machine's build slots is free, one for each
eight threads, shared by every worktree of the clone. The command has
ten minutes, not counting the wait.

Zig keys a cache by absolute path, so a worktree starts warm only at a
path that has built before. Keep a few worktrees and move them to new
commits, instead of making one for each task. Their caches grow with
every build: `zig build clean -- --trim --limit 12`, run in a worktree,
deletes its least recently built caches until they fit 12 GiB.

### Local CI

`zig build ci -- --only <regex>` reruns the CI legs whose names match in
a container, on `HEAD`. It runs `tools/ci/local_ci.py`, which reads
`ci.yml`; `-- --help` lists its options. It needs uv, and Docker without
`sudo`.

A Windows or macOS leg cannot run here, so each `zig build` in it
becomes a cross-check for that target: `check`, or `check-all` when the
leg names `-Dpackages`, with the leg's other `-D` options. A cross-check
runs no test.

Why the benchmarks are trusted, and how to profile, is in
[benchmarking.md](benchmarking.md).

## Conformance suites

A renderer or host proves its contract by running zui's suite. The suite
takes a harness: a value that does what only the implementation can,
such as making a drawing target and reading its pixels back.

```zig
// src/conformance.zig, a test root importing the renderer and zui_testing
test "the renderer passes zui's renderer suite" {
    var harness: MyHarness = undefined; // declares config, renderer, beginDraw, and pixel when it can read back
    harness.init();
    defer harness.deinit();
    try zui_testing.expectRendererConforms(MyRenderer, &harness, .{ .gpa = std.testing.allocator, .io = std.testing.io });
}
```

The recipe:

- The harness and the test are in `src/conformance.zig` in a renderer or
  GPU backend, and in `<os>/conformance.zig` in `hosts/native/`. A
  `conformance` step in `build.zig` runs them.
- The harness keeps only its window, its renderer or host, and its
  read-back. Shared parts are in `zui_testing`: `ReadBack(.sdr)` and
  `ReadBack(.scrgb_fp16)` for a frame read back, and `PolledRecord` for
  a host's events.
- A GPU backend runs `zui_gpu.expectGpuConforms` on a window's
  swapchain, and compares each test card scene with its approved image.
  On Linux the window is Wayland, or X11 with `ZUI_HOST_BACKEND=x11`. A
  run is cached by its build, not its environment, so a second run under
  another variable needs a `-Dtest-filter`.
- If the step needs no display, add it to `test` too, as
  `renderers/terminal/` does.

`zui_testing.findRendererViolation` and `findHostViolation` return the
first violation instead of failing. The doc comments of
`expectRendererConforms` and `expectHostConforms` list what a harness
declares. Copy `renderers/terminal/src/conformance.zig` or
`renderers/gpu/src/conformance.zig`.

## Line endings

LF everywhere, whatever `core.autocrlf` says (`.gitattributes`).
