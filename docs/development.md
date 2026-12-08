# Development

The engine and its modules are the package in `core/`; the repository's
root is the package `zui` that users fetch, which re-exports core's
modules and runs core's steps under the same names. Every other package
is a directory of its own, listed in the
[README](../README.md#packages), naming `core/` and any other package it
uses by path, so a change is built and tested against all of them in
place.

Each package has its own `test` and `check`, run from its directory, and
the root's `test-all` and `check-all` run them all. A package's own
README lists its steps and what they need:
[the GPU renderer](../renderers/gpu/README.md#development),
[terminal](../renderers/terminal/README.md#development),
[WebGL](../renderers/webgl/README.md#development),
[the native hosts](../hosts/native/README.md#development),
[the web host](../hosts/web/README.md#development),
[the tour](../apps/tour/README.md#development),
[the test card](../apps/test_card/README.md#development),
[the appearance review](../apps/review/README.md#development),
[the drawing stage](../draw/README.md#development),
[the GPU contract](../gpu/README.md#development),
[the OpenGL backend](../gpu/gl/README.md#development),
[the Direct3D backend](../gpu/direct3d/README.md#development),
[the WebGL 2 backend](../gpu/webgl/README.md#development),
[the Vulkan backend](../gpu/vulkan/README.md#development),
[the CPU renderer](../renderers/cpu/README.md#development),
[the text packages](../text/README.md#development),
[the template project](../examples/template/README.md#build-and-run) and
[`zui-profile`](../profile/README.md#development).

## The root's steps

Run these from the root:

| Command | What it does |
|---|---|
| `zig build test` | run the unit, golden, randomized-invariant, widget and compile-error tests (add `-Doptimize=ReleaseSafe` or `ReleaseFast` to test other modes) |
| `zig build test-unit`, `test-compile-errors` and `check-bench-tools` | the three parts of `test`: the unit tests, in the selected optimize mode; every compile error's message; and the benchmark tools, each built in its own fixed mode |
| `zig build test-unit-1` and `test-unit-2` | the two shards of `test-unit`, which CI runs as jobs of their own in ReleaseSafe and ReleaseFast: each test binary compiles zui again, and a release build of all of them takes nine minutes on a macOS runner. The first holds zui's own tests, the longest to build, with the small modules; the second `zui_testing`, `zui_app`, `zui_debug`, `zui_async`, the widgets and `zui_wire` |
| `zig build test-unit-tracy` | `zui_tracy`'s unit tests alone, which are all that `-Dzui-tracy` changes among core's tests; with `-Dzui-tracy=true` they link Tracy's client |
| `zig build test-unit -Dtest-filter=<text>` | compile and run only the tests whose names contain `<text>`; given more than once, those that contain any. Every package's test steps take it. After an edit in `core/src/`, `test-unit` takes about 12 s in Debug, and a few seconds filtered |
| `zig build check` | compile one full frame, every widget, the default sources and the test driver without producing output; add `-Dtarget=wasm32-freestanding` to check another target |
| `zig build test -Dzui-debug=true` | keep id names, so duplicate-id and unbalanced-tree panics name the element |
| `zig build test -Dzui-tracy=true` | fetch Tracy and test `zui_tracy` with its client linked |
| `zig build test -Dzui-profile=true` | build `zui_profile`'s collector, so its tracer and zones record and `zui_app` writes `zui-profile.trace` in the working directory; its own tests run the collector in every build. The build is stamped with git's commit, so each commit rebuilds it; `-Dzui-profile-commit=false` leaves the commit out, as the tour's `check` does, so that a commit does not rebuild what only checks or tests the collector |
| `zig build profile-zone-cost` | print what one zone of `zui_profile` costs, its begin and end recorded, in ReleaseFast (see [benchmarking.md](benchmarking.md#what-a-zone-of-zui_profile-costs)) |
| `zig build cldr` | fetch the CLDR release pinned in `core/build.zig.zon` and generate `zui_locale`'s tables from it into `core/zui_locale/cldr/`, one file per locale of CLDR's modern coverage; the only step that fetches CLDR, run after changing the pin or `core/zui_locale/cldr/generate.zig`, and its output committed |
| `zig build test -Dzui-sanitize-thread=true` | run the tests under ThreadSanitizer, through LLVM, on Linux; ThreadSanitizer needs ASLR entropy of at most 28 bits (`sysctl vm.mmap_rnd_bits=28`), or a container started with `--security-opt seccomp=unconfined` |
| `zig build bench` | run the benchmarks in ReleaseFast and print each phase's fastest, median and 95th-percentile frame; add `-- --check-targets` to fail on a missed performance target, `-- --core <n>` to pin to one core at a raised priority, `-- --machine-json <path>` to record the machine's state, `-- --scenario <name>` (see `-- --list-scenarios`) to run only some scenarios, or `-- --counters` to count each phase's cycles, instructions and cache and branch misses (Linux on bare metal); `ZUI_BENCH_LAYOUT_SEED=<n>` moves the stack and each `Context`'s memory, and `-Dbench-layout-seed=<n>` moves the code; `-- --results-dir <dir>` keeps the times and the machine they came from for `bench-report` |
| `zig build bench-report -- <dir> [<commit>]` | set side by side each machine's results for one commit, each normalized to its own box tree, and name the scenarios whose relative cost differs most between machines (see [Comparing machines](benchmarking.md#comparing-machines)) |
| `zig build counts` | count each benchmark's instructions per frame under Callgrind, on x86_64 Linux with Valgrind (on Windows, in a Linux container), with simulated cache and branch misses beside them; add `-- --json counts.json` to save them and `-- --compare counts.json` to fail on more than 2% growth in instructions (misses are informational) |
| `zig build bench-compare -- main` | run the benchmarks of `main` and of the working tree alternately, pinned to one core, until each time's change is known closely enough; report each change with its 95% interval, calling it only beyond this machine's noise band; the rounds take turns with 3 layouts of code and memory (`-- --layouts <k>`), so a change that only moves code is not called; `-- --metric cycles` or `instructions` compares hardware counts instead of times; `-- <base> <head>` compares two commits (SPEC.md §20.3) |
| `zig build bench-install` | install the benchmark executable into `zig-out/bin`, as `bench-compare` does to run one scenario at a time; a base from before this step is compared one whole run at a time instead, which a scenario's position in the run can bias |
| `zig build bench-compare -- --calibrate` | compare `HEAD` with itself and save each time's noise band for this machine's setup; run it once per machine, and again after changing the setup |
| `zig build docs` | generate API documentation into `zig-out/docs` |
| `zig build new -- <directory>` | make an app from the template (see [its README](../examples/template/README.md)); `--zui .` after the directory builds the app on this checkout |
| `zig build test-all` | run `zig build test` in every package's directory, each as a process of its own, the packages side by side, each one's output shown when it ends; `-Dtarget`, `-Doptimize`, `-Dtest-filter`, core's options and the build's seed are passed on. `-Dpackages=<directory>[,<directory>…]`, given once with commas or more than once, runs it in those packages alone (`-Dpackages=apps/tour,draw`); a name that is no package fails the step, and `-Dpackages=` with none runs in no package. Each package builds with its own `.zig-cache`, whatever `ZIG_LOCAL_CACHE_DIR` says |
| `zig build check-all` | run `zig build check` in every package's directory, the packages side by side, each one's output shown when it ends; `-Dtarget` and `-Doptimize` are passed on, and `-Dpackages` limits it as it does `test-all` |
| `zig build fmt` | format every Zig source file |
| `zig build fmt-check` | fail if any file is not formatted, as CI does |
| `zig build fmt-md` | format every Markdown file with mdformat, run through [uv](https://docs.astral.sh/uv/) (see *Markdown*, below) |
| `zig build fmt-md-check` | fail if any Markdown file is not formatted, as the `pre-commit` hook does for what is staged |
| `zig build gate` | check what the working tree changes since its upstream branch, natively and in Debug: formatting, `check` for this machine, Windows and macOS, and the tests of the packages it reaches (see *CI on this machine*, below); `-- --help` lists its options |
| `zig build ci` | rerun CI's Linux jobs for what `HEAD` changes since its upstream branch in a container, and its Windows and macOS legs as cross-checks (see *CI on this machine*, below); no longer what a push runs; `-- --help` lists its options |
| `zig build clean` | delete every package's `zig-out`, `.zig-cache` and `zig-pkg`, which the next build makes again, keeping the noise bands `bench-compare -- --calibrate` saved in the root's `.zig-cache/bench-compare`; it skips a package a `zig` process is running in. `-- --ci` also deletes local CI's caches in `.git/local-ci` (see *CI on this machine*, below) unless a local CI or gate run is using them, `-- --trim` deletes only what is past its limits, a package's `.zig-cache` with no build for 14 days or over 20 GiB and local CI's caches as a run trims them, and `-- --dry-run` names what it would delete. It runs `tools/clean.py`, which needs only Python 3 and runs on its own as `python3 tools/clean.py` |
| `zig build warm` | build what `zig build gate -- --all` builds, a package at a time, so that a gate after `clean` starts warm rather than outliving the `pre-push` hook's ten minutes: the root's `check` for this machine, `wasm32-freestanding` and `powerpc-linux`, then for each package its `check` for this machine, Windows and macOS and its Debug `test`. Ctrl+C asks the running command to stop, as local CI stops its containers, and a second kills it. Each command is stopped at ten minutes, and one that is needs splitting; a failing command is reported at the end, what it built still cached. `-- --ci` then builds local CI's container image, in a command of its own, and runs every leg of local CI on `HEAD`, `--jobs` of them in each command (five by default), to warm `.git/local-ci`, and `-- --list` names the commands and runs none. It runs `tools/warm.py` |
| `zig build hooks` | have git run the hooks in `.githooks/` (sets `core.hooksPath`), and `git blame` skip the commits in `.git-blame-ignore-revs`; run it once per clone |

## Test seeds

Zig caches a test's run under the seed it is given, and `zig build`
picks a new seed each time unless told, which would run every test
again. So every package's `build()` sets the seed to 0 unless
`GITHUB_ACTIONS` is set: the gate, the hooks, `warm`, local CI's legs
and any `zig build` typed here run an unchanged test once, and only CI's
own runs pick a random seed. A failing test's command shows the seed it
ran under (`--seed=0x…`); to run it here with that seed, give it with
`GITHUB_ACTIONS` set:

```sh
GITHUB_ACTIONS=true zig build test --seed 0x1c3f9a2b
```

## Markdown

`zig build fmt-md` runs mdformat over every Markdown file git tracks or
would track, a process per core, with the settings in `.mdformat.toml`,
the plugin in `tools/mdformat/` and every Python package pinned there;
uv fetches them the first time. It wraps paragraphs at 72 columns,
fitting as many words on each line as will fit, and writes tables
without padding, so a long cell does not widen every row. The plugin
keeps the documents' own style where mdformat's differs: an ordered list
numbered from its first item, each item's text indented to its own
marker, a thematic break as `---`, and a table's delimiter row as
`|---|---|`. mdformat refuses to write a file that would render
differently, so formatting never changes what a document says.

Two things it shows rather than hides:

- A sub-list or paragraph inside a numbered item must be indented to the
  item's text, 3 spaces under `1.` and 4 under `10.`. Indented less, it
  ends the list, and the next item starts a new list, which keeps its
  number.
- A line break inside a paragraph is lost when it is rewrapped; one that
  must stay ends its line with `\`.

## Git hooks

`zig build hooks` turns on three hooks, kept in `.githooks/`.
`--no-verify` skips the one for a commit or a push. Claude Code cannot:
`.claude/settings.json` runs
`.claude/hooks/refuse-skipping-git-hooks.sh` before each of its shell
commands, which refuses `--no-verify`, `git commit -n` and any change to
`core.hooksPath`, outside a heredoc's body.

- **`pre-commit`**, under a second for most commits: on what is staged,
  not the working tree, it fails on whitespace errors and conflict
  markers (`git diff --cached --check`), on anything under `zig-out/`,
  `.zig-cache/` or `zig-pkg/`, on a file over 1 MiB, and on a `.zig` or
  `.zon` file that `zig fmt` would change or that `zig ast-check`
  rejects, and on staged Markdown that `zig build fmt-md` would change
  (all of it when `.mdformat.toml` or `tools/mdformat/` is staged),
  which needs uv. It also fails when a change leaves out a file that
  must come with it: a new case in `core/tests/compile_errors/` or
  `apps/tour/tests/compile_errors/` without that package's `build.zig`;
  a new `core/zui_<name>/zui_<name>.zig` without `core/build.zig`,
  `core/build.zig.zon` and the root's `build.zig`. When `core/`,
  `tests/` or the root's build files are staged, it runs
  `zig build check` on the working tree, 2 to 4 s. It warns, without
  failing, when a `pub` declaration in `core/src/` changes with no
  Markdown staged, and when `ROADMAP.md` changes with nothing in
  `docs/roadmap/` or `docs/progress/`.
- **`commit-msg`**: fails on a Conventional Commits prefix (`feat:`), a
  subject over 72 characters or ending in a period, and a body that does
  not start after a blank line; it warns on a subject that starts with a
  past or progressive verb ("Added", "Adding"). Merges, reverts and
  `fixup!` commits pass. A refused message is kept in
  `.git/zui-rejected-commit-msg`.
- **`pre-push`**: runs the gate (*CI on this machine*, below) on each
  pushed branch's commit against the one the remote has, and refuses the
  push when it fails. A branch the remote does not have, or whose remote
  commit this clone lacks, is compared with where it leaves
  `origin/main`, and checks every package only when this clone has no
  `origin/main`; a tag is skipped, since it names a commit pushed on a
  branch. It needs only Python 3.

## CI

CI runs on every push that changes something a build reads (a push of
only Markdown, `docs/`, `assets/`, `LICENSE`, `.editorconfig`,
Dependabot's settings or the Pages workflow runs nothing). Its first
job, `changes`, runs `.github/scripts/affected_packages.py`, which reads
each package's `build.zig.zon` and names the packages the change
reaches: a package's jobs run when a file under it, or under a package
it names by `.path`, directly or not, changed. A package that names the
root, as the template does, is reached by a change to the root's build
(`build.zig`, `build.zig.zon`, `tests/`), to what it is made into apps
with (`scaffold/`, `plugins/`, the marketplace files) or to any package
the root names, but not by one to `examples/samples/`, which the root
does not name. A change to `ci.yml`, `.github/actions/` or
`.github/scripts/`, a new branch or a manual run reaches every package.
Each job, from its package's directory or from the root, fits within 10
minutes:

- the root, on every run: the format check, the documentation, `check`,
  which compiles core and the apps through the root's re-exports, and
  the tests of `.github/scripts/`, which hold `affected_packages.py` to
  what it prints and check that every package has a job in `ci.yml` and
  that every package of its lists is in the Full matrix workflow's;
- core, from the root, when `core/` or the root's build changes: `test`
  (the unit tests in Debug, the compile errors and the benchmark tools)
  on Linux, and on Windows and macOS the same without the compile
  errors, `test-unit` and `check-bench-tools`; each of `test-unit`'s two
  shards in ReleaseSafe on Linux, a job apiece; and, in one job,
  `test-unit` as a 32-bit x86 Linux program in Debug, then `check` for
  six targets: 32- and 64-bit, big-endian, freestanding and WebAssembly,
  which catch assumptions about the host machine early (the first 32-bit
  build found two places that used a 64-bit hash as an index). After its
  tests, each OS's job runs `test-unit-tracy` with Tracy's client
  linked: `zui_tracy`'s tests, the only unit tests `-Dzui-tracy`
  changes;
- with core's jobs, in one job of their own, the benchmarks, failing on
  any allocation after `init` (times and the SPEC.md §20.2 budgets are
  reported in the job summary but not compared: runners vary too much,
  so check for slowdowns on your own machine with
  `zig build bench-compare`), and instruction counts of this commit and
  of the commit the push or pull request is based on, failing on more
  than 2% growth, with simulated cache and branch misses reported beside
  them;
- `draw/`, when it or a package it names changes: its benchmark of
  building SPEC.md §20.2's frames into primitives, failing on any
  allocation after `init` and reporting its times, and its instruction
  counts of this commit and of the base, failing on more than 2% growth,
  as core's are, in a job from `draw/`; and the CPU reference's exact
  pixels, its hashes and the test card's approved images, its
  `test-exactness` in Debug and ReleaseFast on 32-bit x86 and on an
  ARM64 Linux runner, and its `test-wasm` in both, built for
  `wasm32-wasi` and run in Node, the ARM64 runner's in a job of its own
  and the others together in one;
- the pure packages, which compile for `wasm32-freestanding`, and
  `profile/`, `zui-profile`, a native program of the standard library
  alone: on Linux, in four jobs from the root, `apps/tour/`; the test
  card, the review and `draw/`; `themes/`; and the small packages,
  `text/glyphs/`, `text/fonts/`, `text/truetype/`, `gpu/`, `gpu/webgl/`,
  `renderers/webgl/`, `profile/` and `apps/profile/`, the profile
  viewer. Each job takes the packages of its list that the change
  reaches, from `changes`' `--list`, and runs `test-all` and `check-all`
  with `-Dpackages` naming them, then `check-all` for x86-64 Windows and
  for ARM64 macOS. `themes/`' design tests take minutes to compile on
  one thread for each target, so its job runs the tests and the two
  cross-target checks side by side. `apps/test_card/`'s tests, which
  compare its scenes' committed snapshots exactly, and `apps/review/`'s,
  which compare a scripted review's verdicts and report with its
  snapshots exactly, also run on Windows and macOS, as `test-all` with
  `-Dpackages`;
- `gpu/`'s shaders, when `gpu/` changes, in a job from `gpu/` with the
  Khronos tools and naga 30.0.2 (cached by its version) installed:
  `shaders-check-glsl`, which validates each GLSL and GLSL ES stage and
  each committed SPIR-V file, `shaders-check-wgsl`, which validates each
  WGSL stage, then `shaders-spirv`, failing when the SPIR-V it compiles
  differs from what is committed; and in a job on Windows with the fxc
  of Windows SDK 10.0.26100.0 on the path, `shaders-check-hlsl`, then
  `shaders-dxbc`, failing when the DXBC it compiles differs from what is
  committed; and in a job on macOS, `gpu-shaders-msl`, which downloads
  Xcode's Metal toolchain where the runner's Xcode lacks it,
  `shaders-check-msl`, which compiles each MSL stage with `-Werror`;
- `gpu/gl/`, the OpenGL backend, when it or a package it names changes,
  in a job from the root with Mesa's EGL installed, where its tests draw
  on llvmpipe with no GPU and no display: `test-all` and `check-all`
  with `-Dpackages=gpu/gl`, then `check-all` for x86-64 Windows and for
  ARM64 macOS; its `conformance`, which needs a display, is compiled by
  `check` but run only by hand;
- `gpu/vulkan/`, the Vulkan backend, when it or a package it names
  changes, in a job from the root with Mesa's Vulkan drivers installed,
  where its tests draw on lavapipe with no GPU and no display:
  `test-all` and `check-all` with `-Dpackages=gpu/vulkan`, then
  `check-all` for x86-64 Windows and for ARM64 macOS; its `conformance`,
  which needs a display, is compiled by `check` but run only by hand;
- `gpu/direct3d/`, the Direct3D 12 backend, when it or a package it
  names changes, in a job from the root on Windows, where its tests draw
  on WARP, the runner having no GPU: `test-all` and `check-all` with
  `-Dpackages=gpu/direct3d`, its `conformance` in `gpu/direct3d/` with
  `ZUI_DIRECT3D12_ADAPTER=warp`, which draws into a Win32 window never
  shown, then `check-all` for x86-64 Linux and for ARM64 macOS;
- `renderers/cpu/`, the CPU renderer, when it or a package it names
  changes, in a job from the root on Windows: `test-all` and `check-all`
  with `-Dpackages=renderers/cpu`, its `conformance` in
  `renderers/cpu/`, which presents through GDI into a Win32 window never
  shown, then `check-all` for x86-64 Linux and for ARM64 macOS;
- `renderers/gpu/`, the GPU renderer, when it or a package it names
  changes, in a job from the root on Windows, where it draws on WARP,
  the runner having no GPU: `test-all` with `-Dpackages=renderers/gpu`,
  its `conformance` in `renderers/gpu/` with
  `ZUI_DIRECT3D12_ADAPTER=warp`, the renderer suite against the CPU
  reference offscreen and in a Win32 window never shown, with a second
  window attached, resized and detached, then `check-all` natively, for
  x86-64 Linux and for ARM64 macOS;
- `renderers/terminal/`: its tests, its conformance, its `check`, and
  `smoke`, on Linux, Windows and macOS: the `tour` target's dump of
  every screen, which fails when a screen cuts a line of text short at
  the side of its clip, the `test-card` target's dump of every scene,
  compared with its committed snapshot in `apps/test_card/snapshots/`
  exactly and failing unless its diagnostics are clean, and its script
  through the terminal host's input decoder;
- `hosts/native/`: its tests in Debug, which on Linux include
  `terminate-check`, and its `check`, on Windows, and on Linux under a
  headless Weston with a D-Bus daemon of its own
  (`.github/actions/wayland-session`), where the Debug tests run again
  under `xvfb-run` with `ZUI_HOST_BACKEND=x11`, so the X11 host's suite
  and tests run and `zui_host.Host` is forced to X11, and `check` for
  ARM64 Windows runs too, and then, in the same job, `smoke` on Wayland:
  the `theme` example's `--check`, the `tour` target's visit of every
  screen, which fails on a layer or glyph atlas overflow or diagnostics
  that are not clean, the `test-card` target's drawing of every scene,
  held to the same and its pixels, offscreen at every scale and in its
  window, compared with the CPU reference's (the images of a scene that
  differs are uploaded from `ZUI_TEST_CARD_FAILURES`), its script
  through the Wayland host's event handlers, and the `review` target's
  drawing of 30 frames, held to the same; and the test card's `--script`
  again under `xvfb-run` with `ZUI_HOST_BACKEND=x11`, through the X11
  host's. A headless Weston has no seat, so no clipboard, and the
  `services` example's `--check` runs on a desktop, as the Windows
  examples do;
- `hosts/web/`: on Linux, three jobs. One runs its tests in Debug with
  `check` there and for x86-64 Windows and ARM64 macOS. One runs, one
  after another, `test-demo` in Node, `test-input` in headless Google
  Chrome, `test-gpu`, `gpu/webgl/`'s suite and then `renderers/webgl/`'s
  conformance in headless Google Chrome, and `test-draw`, in headless
  Google Chrome with no display, its reference drawn by the CPU
  reference and compared at every pixel within each kind's tolerance,
  keeping the frames that do not match as the run's artifacts. And one
  runs `test-host`, the tour and the appearance review on the web host,
  then `test-site`, the published page, both in headless Google Chrome;
- `examples/template/`, in one job on Linux under a headless Weston
  (`.github/actions/wayland-session`): its tests in Debug, which also
  test an app made with every part and check the guides and skills for
  agents, its `check` there, for x86-64 Windows and ARM64 macOS (on
  macOS, without the window) and with `-Dzui-tracy=true`, which links
  Tracy's client, and `smoke`, which draws the app's window and closes
  it;
- `examples/`, the samples, in one job on Linux under a headless Weston,
  as the template's: its tests (each sample's screens audited in five
  views, headless, and the remote sample's viewer and served application
  joined over the loopback interface), `check` there, for x86-64 Windows
  and for ARM64 macOS, and `smoke`, which draws each sample's window for
  120 frames and closes it.

On Windows and on macOS, `apps/test_card/`'s and `apps/review/`'s tests
and `renderers/terminal/`'s steps run in one job. Each step, and each
package of a list, runs when its own package is reached, so a change to
one package runs that package's steps alone.

Every job sets Zig up through `.github/actions/setup-zig`, which turns
off Windows Defender's real-time scanning on Windows, where it slows
every build, and keeps a cache of Zig's for each job, OS and the leg its
`cache-key` names. A repository's caches are held to 10 GB, and the
quickest jobs keep none. No two legs pass the same key: a key ends in
the run's id, so of legs that share one, the first to finish saves it
and the others fail to reserve it. Zig never deletes what its cache no
longer needs, so each key also names the day (UTC): a run restores the
cache saved earlier that day, and a day's first run starts cold, rather
than every cache growing by each run's builds until setup-zig saves it
empty past its `cache-size-limit`, 2048 MiB unless a leg asks for more:
core's Linux `tests` leg, and `hosts/native/`'s Linux tests, grow by
about 0.85 GB a run, and keep 4096 MiB.

The Full matrix workflow (`.github/workflows/full.yml`) runs the rest of
the matrix at 05:23 UTC each day when `main` has moved since its last
scheduled run (its first job, `fresh`, decides), when it is started by
hand, and when a tag `v*` is pushed. It keeps no cache, and runs: core's
`test-unit` shards in ReleaseSafe on Windows and macOS and in
ReleaseFast on all three, its whole `test` on Windows and macOS, `test`
with `-Dzui-debug=true`, `test-unit` under ThreadSanitizer, which
stresses every `zui_async` source with producers on other threads, and
the 32-bit x86 Linux shards in ReleaseFast; each pure package's tests,
and `hosts/web/`'s, in ReleaseSafe and in ReleaseFast, and
`hosts/web/`'s `test-demo` in ReleaseSafe; `hosts/native/`'s tests in
ReleaseSafe on Windows and under a headless Weston, and
`examples/template/`'s and `examples/`'s under Weston; and the CPU the
tour uses while idle, under Weston on the GPU renderer, shown in the job
summary.

The Cache cleanup workflow (`.github/workflows/cache-cleanup.yml`) runs
after every CI run, daily, and by hand, where `dry-run` only prints what
it would delete. With `gh` alone, it deletes each cache that no run can
restore: of the entries of a ref whose keys differ only in their
trailing run id and attempt, all but the newest, and every
`setup-zig-cache-v2-` entry whose key names a day before today (UTC). It
never deletes Zig's own download, `setup-zig-tarball-`. It is a workflow
of its own because local CI runs every job of `ci.yml`.

When CI passes on a push to `main` and its job that runs `test-site`
ran, the Pages workflow sets Zig up through the same action, builds the
site in ReleaseSmall, runs `test-site` on it, and publishes it;
`workflow_dispatch` publishes without asking CI.

## CI on this machine

### The gate

`zig build gate`, and the `pre-push` hook, run `tools/ci/gate.py`, which
needs only Python 3. It asks `.github/scripts/affected_packages.py`
which packages the working tree's change since its upstream branch
reaches, and runs, natively, in Debug and in this order, stopping at the
first that fails:

1. `zig build fmt-check`;
2. `zig build check`;
3. when core is reached, `check` for `wasm32-freestanding` and
   `powerpc-linux`;
4. `check-all` in the packages reached, for this machine, for
   `x86_64-windows` and for `aarch64-macos`;
5. `test-all` in the packages reached.

Each command is printed before it runs and timed after. A change that
reaches no package and not the root's build has nothing to check. With
no upstream branch, or with `-- --all`, every package is reached;
`-- --base <commit>` compares with another commit (`-- --base HEAD`
checks only what is not committed), and `-- --list` prints the commands
and runs none. `-- --head <commit>` checks a commit instead of the
working tree: in the working tree when it is clean and at that commit,
and otherwise in a worktree kept at `.git/local-ci/gate-worktree`, which
uses the environment's global Zig cache, so the lazy dependencies the
machine has fetched are not fetched again, and runs without
`ZIG_LOCAL_CACHE_DIR`, since a local cache named outside the worktree is
shared by every checkout.

The gate runs no release mode, no other target's tests and nothing that
needs a display, a browser or a container: CI runs those after a push,
and `CLAUDE.md`'s *What the gate cannot run* lists the ones to run by
hand first, with what each needs.

### CI's Linux legs in a container

To reproduce one of CI's Linux legs, as it runs on GitHub, rerun it in
its container with `zig build ci -- --only <regex>`. `zig build ci` runs
`tools/ci/local_ci.py` through uv. It reads `.github/workflows/ci.yml`
from the commit it tests, runs the `changes` job's script to find the
affected jobs, expands each job's matrix and runs its legs side by side
(`-- --jobs <n>`), each within its job's `timeout-minutes`:

- a Linux leg runs its steps in an Ubuntu 26.04 container, the one
  `ubuntu-latest` runs, built from `tools/ci/Dockerfile`, with Zig,
  Node, Google Chrome and every package the workflow and its actions
  `apt-get install`; Zig comes from one of Zig's community mirrors,
  tried in a random order with ziglang.org last, and is taken only when
  it carries Zig's signature naming that very file. The image is built
  once for each set of packages (`-- --build-image` builds it and runs
  no leg), and building it removes every other `zui-local-ci` image and
  the build cache no image uses (`docker builder prune -f`). Its global
  Zig cache is kept in `.git/local-ci/container-cache/zig` and its local
  cache in `.git/local-ci/container-cache/zig-local/<directory>`, one
  for each directory a step runs in, apart from this machine's: Zig keys
  a local cache's entries by paths within the package, so packages
  sharing one replace each other's entries and every run rebuilds them;
- a Windows or macOS leg, which cannot run here, becomes
  `zig build check -Dtarget=x86_64-windows` or `aarch64-macos`, with the
  leg's other `-D` options, run here. A cross-check analyses the code
  without linking it, and catches what only that target rejects, but
  runs no test, so a Windows-only timing or a macOS-only crash is still
  CI's to find.

It tests a commit, never the working tree, in a worktree of its own at
`.git/local-ci/worktree`, kept between runs so its caches stay warm, and
keeps the last runs' logs in `.git/local-ci/runs/`; a failing leg's log
ends the report. Zig never deletes from its cache, and each run builds a
new commit, so before a run starts, the containers' local cache of a
directory that is no longer a package is deleted, and then, while the
containers' caches and the packages' `.zig-cache` in the worktrees of
local CI and the gate hold over 20 GiB together, the least recently
built of them. A cache is deleted whole, as setup-zig empties one past
its limit: with only some entries deleted, Zig can take a manifest for a
hit whose output is gone. `zig build clean -- --trim` trims them the
same way between runs. Its legs run with the seed of 0 every local build
has (see *Test seeds*), so a test whose binary has not changed is not
run again. `-- --all` runs every job, `-- --only <regex>` the legs whose
names match, `-- --list` names them without running them, and
`-- --base <commit> --head <commit>` tests another change. Stopped by
Ctrl+C or SIGTERM, as the hook's `timeout` stops it, it stops every leg
it started. It needs uv and Docker, which the user must be able to reach
without `sudo`.

Why the benchmarks are trusted, and how to profile, quiet the machine
and compare machines, is in [benchmarking.md](benchmarking.md).

## Conformance suites

A renderer or host proves its contract by running zui's suite in its
package's CI job. Each suite takes a harness: a value that gives the
suite what only the implementation knows how to do, such as making a
drawing target and reading its pixels back, or making the OS report an
event.

```zig
// src/conformance.zig, a test root importing the backend and zui_testing
test "the renderer passes zui's renderer suite" {
    var harness: MyHarness = undefined; // declares config, renderer, beginDraw, and pixel when it can read back
    harness.init();
    defer harness.deinit();
    try zui_testing.expectRendererConforms(MyRenderer, &harness, .{ .gpa = std.testing.allocator, .io = std.testing.io });
}
```

The recipe the backends follow:

- `src/conformance.zig` holds the harness and the test, built by a
  `conformance` step in `build.zig`. The harness keeps only what is the
  backend's own: its window, its renderer and how it reads a frame back.
  What harnesses share is `zui_testing`'s: `ReadBack(.sdr)` and
  `ReadBack(.scrgb_fp16)` hold a frame read back in either row order and
  answer `pixel` and `extendedPixel`, and `PolledRecord` is the record a
  host's own tests poll into;
- a GPU backend's (`gpu/gl/`, `gpu/vulkan/`, `gpu/direct3d/`) runs
  `zui_gpu.expectGpuConforms` on a window's swapchain and draws every
  scene of the test card into the window, read back before each present
  and compared with its approved image; on Linux its window is a Wayland
  surface, or an X11 window with `ZUI_HOST_BACKEND=x11`, opened through
  the client libraries loaded at run time and never shown. A run's
  result is cached by its build, not its environment, so a second run
  under another variable takes a `-Dtest-filter` to run again;
- CI runs `zig build conformance`, under `xvfb-run --auto-servernum` on
  Linux when the backend needs a window for its graphics context;
- a backend whose test step needs no display adds `conformance` to
  `test` too, as the terminal renderer does.

`zui_testing.findRendererViolation` and `findHostViolation` return the
first violation instead of failing, and the doc comments of
`expectRendererConforms` and `expectHostConforms` list what a harness
declares. `renderers/terminal/` and `renderers/gpu/` each have a
`src/conformance.zig` to copy.

## Line endings

The repository uses LF line endings everywhere (see `.gitattributes`),
whatever your `core.autocrlf` setting.
