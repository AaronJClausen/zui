# Working on zui

zui is an immediate-mode UI engine for Zig 0.16. Four documents govern
it, and each has one job. The guides and skills in `plugins/zui/` are
for agents that build applications with zui: do not follow them when
working on zui itself.

| Document | Its job | Changes when |
|---|---|---|
| `SPEC.md` | the contract: what zui is, every API, every budget | the implementation proves it wrong, or an open question (§22) is settled |
| `ROADMAP.md`, `docs/roadmap/` and `docs/progress/` | **the queue** of work and where it stands (`ROADMAP.md`); each unfinished item's plan, test and status, in its own file in its group's directory (`docs/roadmap/<group>/<item>.md`); the decisions (`docs/roadmap/decisions.md`); every finished item, moved to `docs/progress/<group>/`, with `docs/progress/PROGRESS.md` its hub | every item, every slice of an item |
| `ARCHITECTURE.md` | the map: which layer and package holds each part, and how today's code still differs from the spec (§7) | a difference closes or opens, or a feature moves layer or stage |
| `README.md`, each package's `README.md`, and `docs/development.md` and `docs/benchmarking.md` | what a user sees: in `README.md`, the status in one line per stage, the core API, the packages and the common build commands; in a package's `README.md` (`renderers/<name>/`, `hosts/native/`, `hosts/web/`, `apps/tour/`, `text/`), its API, what it draws or reports, its limits and its build steps; in `docs/development.md`, every root step, CI and the conformance recipe; in `docs/benchmarking.md`, profiling and measuring | a stage or a user-visible API ships, or a build step changes |

The code and these documents move together. A commit that changes one
and leaves another stale is not done.

## "Tackle the next item"

1. **Find it.** Open `ROADMAP.md`, section *The queue*. Take the first
   row whose status is not `waiting`. An `in progress` row is continued,
   not restarted: its item's **Status** says which slice comes next.
   Work set aside is parked on a branch that the item's **Status**
   names; read it before starting, and build on `main` unless the Status
   says to rebase.
2. **Read it.** Read the item's file in its group's directory, named by
   its label (`17-draw:06-effects` is
   `docs/roadmap/17-draw/06-effects.md`, and the group's own text
   `docs/roadmap/17-draw/README.md`): its Grounding, Plan and Done when,
   then every SPEC.md section it names, and the files in its *Where*
   column. Check the *Waits for* column; if a prerequisite is not done,
   mark the row `waiting on <item>` and take the next row.
3. **Check the ground.** The Grounding cites `file:line`; confirm it
   still holds before building on it. If it does not, fix the Grounding
   in the same commit.
4. **Plan a slice.** An item that will not fit one session is done in
   slices, each one a commit. A commit within a session needs only the
   checks of *while working* in *The stages*, below; the session's last
   commit passes `zig build gate`. Say in a sentence or two what this
   slice covers before writing code.
5. **Build it,** putting each piece where the table below says.
6. **Verify it,** while working with the narrow checks of *while
   working* in *The stages*, below, and before the session's last commit
   with `zig build gate`, the rows of *What the gate cannot run* that
   the change reaches, and the item's own *Done when*. A speedup is
   measured (`zig build bench-compare -- <base>`), or it does not ship.
7. **Update the documents** using the checklist below.
8. **Commit,** one commit per item or slice, and report to the user what
   was done, what was measured, and which row is next.

Stop and ask the user instead of guessing when:

- the item needs a decision listed under *Open* in
  `docs/roadmap/decisions.md` that has not been made;
- the work would change a budget in SPEC.md §20.2, retire an item, or
  reorder the queue beyond moving a blocked row down;
- the *Done when* can only be met by CI or another machine. Commit what
  can be verified here, mark the row `waiting on CI` with what to check,
  and say so;
- the item's counts or budgets fail because of code it did not write.
  Profile where the cost lands and propose an item to fix that code
  first, rather than building on it: this is how the data-oriented
  design audit went ahead of stage 8.

## Where things go

| Change | Goes in |
|---|---|
| core engine and vocabulary | `core/src/<topic>.zig`; public names are exported from `core/src/root.zig` |
| a contract check (`zui`-prefixed declarations) | `core/src/contracts.zig` |
| core tests | `core/src/tests/<area>.zig`, imported from the `test` block of `core/src/root.zig`; shared helpers in `core/src/tests/support.zig` |
| a compile-error message | `core/tests/compile_errors/<case>.zig`, plus a row in `compile_error_cases` in `core/build.zig` with the complete message. Every message SPEC.md quotes has one |
| a new public API that is generic | exercised in `core/tests/instantiate.zig`, so `zig build check` type-checks it on every target |
| a module `zui_<name>` | `core/zui_<name>/zui_<name>.zig` and `core/zui_<name>/tests.zig`. In `core/build.zig`: its row in `ZuiModules`, the module graph, naming the modules it and its tests import, then the test loop and `formatted_paths`. Also `.paths` in `core/build.zig.zon`, `core_modules` in the root `build.zig`, which re-exports it, and the import snippet in `README.md`. A module imports only its own directory, `@import("zui")` and the modules beneath it in the graph, which `core/module_graph.zig` checks has no cycle (SPEC.md §3.3) |
| a conformance suite (`expect*Conforms`) | `core/zui_testing/zui_testing.zig`, or `core/zui_testing/<contract>_conformance.zig` exported from it |
| a conformance harness | `src/conformance.zig` in a renderer's package, `<os>/conformance.zig` in `hosts/native/`, run by the package's `conformance` step. It keeps only its window, its renderer or host, and its read-back; a part two harnesses would repeat goes in `core/zui_testing/harness.zig` (`ReadBack`, `PolledRecord`), generic over the renderer and its text, with its tests in `core/zui_testing/tests.zig` |
| a benchmark scenario | its scene in `core/bench/scenes.zig`, which draw's benchmarks also build, and its run in `core/bench/bench.zig`; the drawing stage's in `draw/bench/scenarios.zig`. Its budget, if any, comes from SPEC.md §20.2 |
| a new group of the roadmap | `docs/roadmap/<group>/`, the group named by its stage's number in SPEC.md §21: a `README.md` with its stage, *Done when* and **Status** and an *Items* table, and a file per item, `<item>.md` under the heading `## <label> — <title>`, with its Grounding, Plan, Done when, Waits for, Spec and Status; a row in ROADMAP.md's table of files, and the group in its *Labels* |
| the Markdown formatter | `.mdformat.toml`, and `tools/mdformat/`: mdformat's pinned versions and the plugin that keeps the documents' style, run by `zig build fmt-md` through uv |
| a git hook | `.githooks/<hook>`, a POSIX `sh` script, which `zig build hooks` turns on; what it checks is listed in `docs/development.md` |
| a tool that measures the build, such as `tools/time_report.py` | `tools/<name>.py`, a Python script of the standard library alone, described in `docs/benchmarking.md` |
| deleting build output and caches, and building them again | `tools/clean.py`, run by `zig build clean`, and `tools/warm.py`, run by `zig build warm`, which builds what the gate builds a package at a time; where local CI's caches are and their limits, which `tools/ci/local_ci.py` keeps too, in `tools/ci/zig_caches.py`. A new place a build writes to is deleted there |
| the check before a push | `tools/ci/gate.py`, run by `zig build gate` and the `pre-push` hook: it asks `.github/scripts/affected_packages.py` which packages the change reaches and runs their `check` and `test` steps, natively and in Debug. A check it should run belongs in one of those steps in the package's `build.zig`, never in the gate. The slots every worktree's builds share are `tools/ci/build_slot.py`, the commands it need not run again `tools/ci/passed_commands.py`, and the tests of both `tools/ci/test_gate_parts.py` |
| CI on this machine | `tools/ci/local_ci.py`, run by `zig build ci`, which reads `.github/workflows/ci.yml` and so changes only when the workflow uses something it does not know, and `tools/ci/Dockerfile`, the container its Linux legs run in; it reproduces one of CI's Linux jobs, `zig build ci -- --only <regex>`, and is not what a push runs. A step CI needs is added to the workflow, never here |
| a Claude Code hook | `.claude/hooks/<hook>.sh`, a POSIX `sh` script, run from `.claude/settings.json` |
| CI | `.github/workflows/ci.yml`, what a push runs: each kind of coverage once, every package in Debug on Linux, core in ReleaseSafe on Linux, Debug on Windows and macOS for what has code of its own there, the 32-bit tests, the cross-target checks, the instruction counts and the display and browser suites. Its jobs call steps; they name no screen, scene or count of frames. A package's jobs run only when `changes` (`.github/scripts/affected_packages.py`, which reads every `build.zig.zon`, with its tests beside it) finds a change under it or a package it names by `.path`; the pure packages run in four jobs from the root, by `test-all` and `check-all` with `-Dpackages`. Everything else of the matrix, the release modes on every OS, ThreadSanitizer, `zui-debug` and the idle CPU, is `.github/workflows/full.yml`, run each night `main` has moved, by hand and on a tag. A job that needs a display or a compositor is its own job, and runs its package's `smoke`; steps two jobs share go in `.github/actions/`. A job does its package's whole work on one machine, and every job fits `timeout-minutes: 10`. Publishing the web host's page, `.github/workflows/pages.yml`, after CI passes and runs `hosts/web: test-site` |
| a check that opens a window or prints, such as a run of the tour or the test card | a step named `smoke` in its package's `build.zig`, which runs each target with what bounds it and fails by its exit code; nothing greps its output, and the list it goes through, of screens or scenes, is read from the code |
| what font systems and renderers share: the layout of a run into positioned glyphs, the placement a renderer declares, the type-erased fonts a renderer draws through, the glyph atlas, the font systems' conformance suite | `text/glyphs/src/<topic>.zig`, exported from `text/glyphs/src/root.zig` (the `zui_glyphs` module, which the root re-exports); pure Zig, importing nothing but `std` |
| the default font system, `zui_truetype.Text` on zui's own face | `text/truetype/src/`, the `zui_truetype` module, which the root re-exports; it lays text out only through `zui_glyphs` and never imports a renderer. The font's tables are read in `sfnt.zig`, glyph outlines in `outline.zig` and coverage in `raster.zig`, every read checked against the font's bytes and all memory from the scratch the rasterizer is handed |
| a bundled typeface | `text/fonts/`, its file and licence beside `zui_fonts.zig`, which makes it a `pub const` of its `@embedFile` bytes and adds both to `.paths` in `text/fonts/build.zig.zon` |
| a new face, shaper or rasterizer | a package of its own beside `text/truetype/`, depending on `zui_glyphs`, and in the root's `packages`, `.paths` and `.dependencies` |
| the tour | `apps/tour/src/`, the `zui_tour` module, which the root re-exports: `zui_tour.App(.{ .Host, .Renderer, .Text, .renderer_name })` is the application `zui_app` runs. A screen is `apps/tour/src/screens/<name>.zig`, generic over the tour's `Kit` through `Using(kit)`, a field of `Screens` in `apps/tour/src/tour.zig` and a case of `Screen` in `apps/tour/src/shared.zig`; one that needs an optional command is offered only by `Kit.offers`. The tour imports no renderer, host or font system, and compiles for `wasm32-freestanding`. Its headless test is `apps/tour/src/tests.zig`; its `Text` is `zui_app.Text`, whose messages are pinned under `core/`. The simulated port it is rebuilt on (`apps/tour/STORYBOARD.md`) is `apps/tour/src/port/`, importing only `std`, deterministic in integers, with its tests in `apps/tour/src/port/tests.zig` |
| the test card | `apps/test_card/src/`, the `zui_test_card` module, which the root re-exports: `zui_test_card.App(.{ .Host, .Renderer, .Text, .renderer_name })` is the application `zui_app` runs. The card and its scenes are `apps/test_card/src/card.zig`: seven regions at 640×384 units, each with an id, in seven scenes, each a pure function of its state, whose input the card makes itself. It imports no renderer, host or font system, and compiles for `wasm32-freestanding`. Its headless test is `apps/test_card/src/tests.zig`; its `Text` is `zui_app.Text`, whose messages are pinned under `core/` |
| a target: a `main` that runs an app on a host, a renderer and a font system | `examples/<app>.zig` in the renderer's or host's package (`renderers/terminal/`, `hosts/native/`), built as the step named after the app, `tour` or `test-card`. It names the app, the host, the renderer and the font system at one place, and adds only what its host or its flags need, such as screenshots or `--dump` |
| the design vocabulary: roles, tiers, `Design`, `Tokens`, the appearance contract | `core/src/design.zig`, exported as `zui.design`; its check in `core/src/contracts.zig` |
| an OS design language | `themes/src/<design language>.zig`, exported from `themes/src/root.zig` (the `zui_themes` module), with its tests beside it. It is a `zui.design.Design`, data the widgets reach through `zui_widgets.DesignSkin`: it imports only `zui`, its tests also `zui_design`, and it holds no drawing or OS code. It re-creates the language from its values, never its vendor's assets (see *Rules the code keeps*) |
| the review of a component's permutations, and the workbench | `apps/review/`, the `zui_review` module, an app like the tour, generic over host, renderer and font system |
| appearance settings an application composes | `core/zui_appearance/`, the `zui_appearance` module, naming `zui_design`, `zui_widgets` and `zui_widgets_data`, its tests `zui_testing` too, and entered everywhere the row for a module lists: each setting `zui_design.settings` describes drawn as the control its kind deserves, alone, as a row or in a panel, its words a struct of English an application replaces. A setting's description goes in `zui_design.settings`, never in the module |
| the template project, and a part an app can be given | `examples/template/`, a package of its own, which `zig build new` and an app's `zig build add` copy from: a part is a screen, work or a component there, with every state and its tests, and a row in `scaffold/parts.zig` |
| what agents that build applications with zui read | `plugins/zui/`: guides, whose Zig examples are the template's code as it stands, and skills, which only say when to read which; a new app's own instructions, `scaffold/app/agents.md`. Never an `AGENTS.md` or `CLAUDE.md` beside them, nor a skill in `.claude/skills/` or `.agents/skills/`: agents working here would load it. The plugin is off here, in `.claude/settings.json` and `.codex/config.toml` |
| a sample | `examples/samples/<name>/`, built and tested from `examples/build.zig` and imported from the `test` block of `examples/samples/root.zig`. A sample uses only the public APIs of zui, its modules, and the renderers and hosts, as a user would |
| a package | its own directory, with its `build.zig` and `build.zig.zon`, naming other packages by `.path`; in the root, a line in `packages` in `build.zig` and in `.paths` in `build.zig.zon`. A renderer or host package is also a `.path` entry in the root's `.dependencies`, so users reach it as `zui.builder.dependency("<name>", …)`; the root's `build()` never instantiates it |
| what a package on core repeats in its build: declaring and passing core's options, a module of core, what `check` compiles, the target and the linker on Linux | `core/build.zig`'s `pub` `CoreOptions` (`declare`, `on`), `coreModule`, `checkedAsTested` for tests `test` runs and `typeChecked` for every other program, `targetLinkingNoSystemLibrary`, and `linkThroughLlvmOnLinux` for what links the system's libraries, which a package's `build.zig` reaches as `@import("zui_core")`. The template, `examples/template/`, keeps its own copy, since it is copied into users' apps |
| the drawing stage: the primitive format, the coverage mathematics, the scene builder | `draw/`, the `zui_draw` module, pure Zig that imports `zui` and compiles for `wasm32-freestanding`: the one consumer of a frame's commands for every output that draws pixels, its memory fixed at `init`, a shape that does not fit left out whole and counted, and each lowering it makes for a device reported in `Diagnostics` |
| the CPU reference renderer | `draw/`, beside the scene builder, executing its primitives into pixels that are the same on every machine and in every optimize mode; its drawing of the test card's scenes is their approved image, which every other renderer is compared with |
| the GPU contract | `gpu/`, the `zui_gpu` module: the contract's types, its conformance suite, its checks of each call (`gpu/src/validation.zig`), which every backend makes, and a recording backend that passes it with no GPU; its check, `zui.checkGpu`, in `core/src/contracts.zig` with every contract's, each message pinned by a compile-error case |
| a GPU backend *(Vulkan, WebGPU and Metal planned: `18-gpu:06-vulkan`, `18-gpu:07-webgpu`, `14-macos:05-metal`)* | `gpu/<api>/`: `direct3d/`, `gl/`, `vulkan/`, `webgpu/` or `metal/`, with its shaders in its own language (`18-gpu:02-shaders`), checked against the CPU reference's pixels; it links nothing but the system's, and what a driver lacks is loaded at run time |
| the GPU backends' test windows and test helpers | `gpu/`'s test-only modules: `zui_gpu_test_windows` (`gpu/src/test_windows.zig`), the hidden Win32, Wayland and X11 windows a conformance harness draws into, its size passed in; `zui_gpu_test_support` (`gpu/src/test_support.zig`), the pipelines, instances, tables, uniforms and validation check the backends' tests share, generic over the backend; the test card's drawing and comparison, `gpu/src/test_card_drawing.zig` (`CardOn(Backend, start)`), which each backend's build makes into a module with `zui_gpu`'s build function `testCardModule`, since it needs `zui_draw` and the test card. A backend's `build.zig` adds them to the test modules that use them; `zui_gpu` itself never imports them |
| a renderer for an output family | `renderers/<family>/`, a package each: the GPU renderer, `renderers/gpu/` (`zui_gpu_renderer`), `zui_draw` on a comptime set of `zui_gpu` backends, the first that starts at run time used, drawing offscreen surfaces and native windows; the CPU renderer, `renderers/cpu/` (`zui_cpu_renderer`), the reference presenting into Win32, Wayland and X11 windows; the terminal's cells. None tessellates or lays text out itself |
| the profiler | `core/zui_profile/`, the `zui_profile` module, a tracer of the tracer contract and a wrapping `Io`, collecting into buffers fixed at `init`; its analyzer `zui-profile` in `profile/`, a package of its own; its viewer `apps/profile/`, an app like the tour |
| the clock the profiler and the frame statistics share | `core/zui_clock/`, the `zui_clock` module: the processor's counter where it runs at a constant rate, the monotonic clock elsewhere, and their calibration; it names no module |
| localization | `core/zui_locale/`, the `zui_locale` module on the public API: catalogs, plurals, number and date formats, the pseudo-locale |
| content drawn elsewhere *(across processes and as compositor layers planned: `28-embed:03-across-processes`, `28-embed:04-compositor-layers`)* | the element and its placement report in the core; the stream's ring and fences in `gpu/` and each backend; layers as child surfaces in each host |
| agents in development *(planned: `29-agents:02-attach-and-outline`)* | `core/zui_agent/`, the `zui_agent` module on the public API, which `zui_app` attaches in builds with `-Dzui-agent`; its program `zui-agent`, with its scripts, audit and MCP tools, in `agent/`, a package of its own |
| agents for an application's users *(planned: `30-assist:02-grants`)* | `core/zui_assist/`, the `zui_assist` module on `zui_agent`: grants, plans, the journal, the history and the model contract; the layer agents do not see in the core; the storage service in each host |
| live frame statistics *(collection, shared memory and the viewer planned: `32-stats:04-shared-memory` to `32-stats:08-web-viewer`)* | `core/zui_stats/`, the `zui_stats` module on the public API: the sample, the ring's header, its writer and its reader, pure Zig for `wasm32-freestanding`; collection in `zui_app` behind `-Dzui-stats`; the ring's shared memory a service of each host; the viewer `apps/stats/`, an app like the tour, with its panel `zui_perf` and its target `zui-stats`. No application or module draws a performance readout of its own |
| adaptive layout *(planned: `33-adaptive:04-kept-panes`)* | `core/zui_adaptive/`, the `zui_adaptive` module on the public API: the shell, its strategies and arrangements; device facts, the steady place, focus by direction and kept state in the core; a component's own forms in its `zui_widgets` module, which never imports the shell; device profiles and their checks in `core/zui_testing/` |
| renderer changes | `renderers/<name>/`, which names `core/` by path, so it is tested in place from its directory: `renderers/cpu/`, `renderers/gpu/`, `renderers/terminal/`, `renderers/webgl/`. A renderer module imports `zui_glyphs`, never a font system: it takes the text it is given as `anytype`, erases it with `zui_glyphs.Fonts.of`, and draws where `zui_glyphs` lays the text out, declaring `glyph_placement` when it does not draw on the pixel grid |
| native hosts | `hosts/native/<os>/`, in the package `zui_host`, which names `core/` and `renderers/gpu/` by path (its examples more), so it is tested in place from `hosts/native/`; a rule every native host follows is `hosts/native/shared/<topic>.zig`, which takes plain data, returns a decision and makes no OS call, imported from the `test` block of `zui_host.zig` so it is tested on every OS; its examples are `hosts/native/examples/` |
| the browser's drawing of a frame | `renderers/webgl/src/<topic>.zig`, reached from `renderers/webgl/src/root.zig` (the module `zui_webgl`): the GPU renderer on `zui_gpu_webgl.WebGl2`, whose executor, `gpu/webgl/web/webgl2_backend.mjs`, is the page's only WebGL 2 code. It never imports anything of `hosts/web/` |
| the web client and, later, the web host | `hosts/web/src/<topic>.zig`, reached from `hosts/web/src/root.zig`, in the package `zui_web`, which names `core/`, `renderers/webgl/`, `apps/tour/`, `apps/review/`, `text/` and `draw/` by path, `draw/`'s CPU reference drawing `test-draw`'s references, so it is tested in place from `hosts/web/`. The tour's worker declares its frames for `zui_webgl.Renderer`, the browser's renderer |
| what the browser runs | reached from `hosts/web/src/browser.zig`, the client's WebAssembly exports, `hosts/web/src/tour_worker.zig`, the tour's in a worker, or `hosts/web/src/test_card_worker.zig`, the test card's, which `zig build check` compiles for `wasm32-freestanding` |
| what only a check needs in the browser | `hosts/web/src/browser_wire_check.zig`, which adds exports to the client's for `zig build test-demo`; `hosts/web/web/check_*`, the pages and Node scripts the checks run |
| native programs the web checks run, such as the tour's stream | `hosts/web/tools/` |
| JavaScript and HTML glue | `hosts/web/web/` |
| the published page | `hosts/web/web/index.html` and what it loads, listed in `site_scripts` in `hosts/web/build.zig`, which `zig build site` and `zig build tour` write with the frame drawer, the tour's module on the web host and the fonts' licences |

Everything under `renderers/webgl/src/` and `hosts/web/src/` that the
browser runs must compile for `wasm32-freestanding`: no `std.fs`,
threads or OS calls there.

Each stage's features and their layer are listed in `ARCHITECTURE.md`
§6. If an item puts something in a different layer, change §6 too.

## The roadmap and its progress

- **Names.** A group is `{group-number}-{group-title}` and an item
  `{item-number}-{item-title}`, each title one to three words in lower
  kebab case; a label is
  `{group-number}-{group-title}:{item-number}-{item-title}`, such as
  `17-draw:06-effects`.
- **The roadmap is what remains.** `docs/roadmap/<group>/` holds the
  group's `README.md` and a file for each item not yet finished, and
  nothing else.
- **Progress is what is finished.** When an item is done (or retired),
  its row in its group's *Items* table moves to
  `docs/progress/PROGRESS.md`, under its group, and its file moves from
  `docs/roadmap/<group>/` to `docs/progress/<group>/` with `git mv`,
  never rewritten in its new place. When a group's last item moves, its
  `README.md` moves with it.
- **A finished item is the plan as it was.** Its file is not edited but
  for its **Status**, and a section added at its end, `**Changes.**`,
  saying how the plan changed and what was built instead, only when what
  was built differs from the plan beyond a reasonable margin. Built as
  planned, it gets no such section.
- **Who moves it.** The agent that finishes an item moves it, unless an
  orchestrator supervises it; then the orchestrator moves it, once it
  has inspected the work and adopted its changes.

## Keeping the documents current

In every item's commit:

- [ ] **ROADMAP.md, the queue:** the row's status. When the item is
  done, remove its row. When five or fewer open rows remain, add the
  next items from the next stage of SPEC.md §21, in dependency order,
  each labelled and entered in its group's directory.
- [ ] **docs/roadmap/<group>/, the item:** a **Status** line saying what
  is done and what remains, and its row in the group's *Items* table.
  When it is done, the Status says so with what it measured, as
  `01-measure:01-bench-compare` and `01-measure:02-startup-benchmarks`
  are written, and the item moves to `docs/progress/`, as *The roadmap
  and its progress* says.
- [ ] **ROADMAP.md, *Where we are*:** when a stage finishes, or a budget
  measurement changes.
- [ ] **ARCHITECTURE.md §7:** remove a row the item closed; add one for
  any new difference between the code and the spec.
- [ ] **SPEC.md:** if the implementation shows the spec is wrong, fix
  the spec in the same commit and give the reason in the commit message.
  When an open question in §22 is settled, remove it there and record
  the outcome under *Made* in `docs/roadmap/decisions.md`.
- [ ] **README.md:** the status list's line for the stage when a stage
  ships; the API example whenever the API it shows changes; the
  *Packages* table when a package is added. A package's feature, API,
  limit or build step goes in that package's `README.md`; a root step or
  a CI job, in `docs/development.md`.
- [ ] **docs/feature-tour.html and docs/feature-tour.md:** when a
  user-visible feature ships or its API changes, add or update its entry
  in both, with an example in a consumer's own code; move a feature out
  of *Declared but not working yet* once it works. The two files carry
  the same content and change together.
- [ ] **plugins/zui/, scaffold/app/ and examples/template/:** when an
  item changes how an application is built (a widget, a module, a
  contract, a step, a limit lifted, a planned feature shipped), the
  guides, the skills and the template's parts change in the same commit,
  and the item's Status says so. A new capability gets its line in the
  guide that would send an agent to it. An item that changes none of
  this leaves them alone.
- [ ] **Doc comments:** one plain sentence on each new or changed
  declaration that an application or another package consumes. A `pub`
  used only inside its package needs none.

A new item takes the next number in its group, and numbers are never
reused; *Labels* in `ROADMAP.md` explains how an item is named.

## Verifying

### The stages

Most of a check's time is compiling, not running, so each check runs at
the cheapest stage that can catch what it exists to catch.

- **While working,** after each change: Debug, on this machine's target,
  in the package changed, with the narrowest step that covers the
  change. In core that is `test-unit-1`, `test-unit-2` or `test-unit-3`,
  and `test-compile-errors` only when a contract check or its message
  changed. `-Dtest-filter=<text>`, given once or more, compiles and runs
  only the tests whose names contain the text; every package's test
  steps take it.
- **A commit within a session** needs `zig build fmt` and the checks of
  *while working* green for what it changed.
- **Before the session's last commit,** `zig build gate`: formatting,
  `check` for this machine, Windows and macOS, and the Debug tests of
  every package the change reaches. The `pre-push` hook runs it on the
  commit pushed. A failure found then is fixed in a new commit.
- **A worker of an orchestrator** runs the checks its handoff names, and
  `zig build fmt`, in place of the stages below: no `gate`, `test-all`
  or `check-all`. Its report names the rows of *What the gate cannot
  run* that its change reaches. The gate runs once, on the branch that
  holds every worker's commits.
- **While another worktree builds,** start each build with
  `python3 tools/ci/build_slot.py`, as in
  `python3 tools/ci/build_slot.py zig build test`: it waits for one of
  the few builds this machine has room for, then gives the command its
  ten minutes. The gate does so itself.
- **After a push,** CI runs each kind of coverage once
  (`.github/workflows/ci.yml`), and each night the full matrix runs the
  release modes, the sanitizer and the options
  (`.github/workflows/full.yml`). `docs/development.md` lists both.

### What the gate cannot run

Run these yourself when your change reaches them and this machine has
what they need. CI runs them on every push that reaches them.

| When you changed | Run | It needs |
|---|---|---|
| `hosts/native/`, the GPU renderer, the tour, the test card or the review | `zig build smoke` in `hosts/native/` | a Wayland compositor |
| `renderers/terminal/`, the tour or the test card | `zig build smoke` in `renderers/terminal/` | nothing |
| `examples/template/` | `zig build smoke` in `examples/template/` | a Wayland compositor |
| `gpu/gl/` | `zig build conformance` in the package, and again with `ZUI_HOST_BACKEND=x11` | a Wayland compositor, and an X server or Xwayland |
| `gpu/vulkan/` | `zig build conformance` in the package, and again with `ZUI_HOST_BACKEND=x11` and a `-Dtest-filter` | a Vulkan device, a Wayland compositor, and an X server or Xwayland |
| `gpu/direct3d/` | `zig build conformance` in the package, and again with `ZUI_DIRECT3D12_ADAPTER=warp` and a `-Dtest-filter` | Windows with a desktop session |
| `hosts/web/`, `renderers/webgl/`, `gpu/webgl/`, `text/`, the tour, or core's wire | `test-demo`, `test-input`, `test-draw`, `test-gpu`, `test-host` and `test-site` in `hosts/web/`, each under `timeout` | Node and Chromium |
| index or hash arithmetic | `zig build test-unit -Dtarget=x86-linux` | nothing |
| a host service | `zig build services -- --check` in `hosts/native/` | a desktop session, which CI has not |
| a source, an atomic or a conformance suite | `zig build test-unit -Dzui-sanitize-thread=true` | Linux |
| `zui_tracy` or a trace zone | `zig build test-unit-tracy -Dzui-tracy=true` | the network, once |
| a hot path | `zig build counts -- --compare <file>`, and `zig build bench -- --check-targets` in benchmarking mode | Valgrind |
| anything claiming a speedup | `zig build bench-compare -- <base>` | benchmarking mode |
| a shader in `gpu/` | `zig build shaders-check` and `zig build shaders` in `gpu/`, and commit the SPIR-V | `glslangValidator` and `spirv-val` |

`zig build ci -- --only <regex>` reruns one of CI's Linux jobs in its
container, for a failure that shows only there.

- Every command, test run and CI job has a hard limit of 10 minutes:
  `timeout 600 zig build test`, `timeout-minutes` in CI. No test may
  wait without a bound. Work that does not fit is restructured, never
  given a longer limit.
- This machine dual-boots. On Windows, Valgrind and Callgrind do not
  run, but Docker does, so instruction counts are taken in a Linux
  container. On its bare-metal Linux install (Omarchy) they run
  natively, and so do hardware counters (`bench --counters`).
- On the Linux install, the owner switches the CPU between its normal
  mode (Turbo Boost on, the usual governor) and benchmarking mode (Turbo
  Boost off, `performance` governor on every core) with a shell command,
  `turbo`, which needs sudo. It toggles, so check the state first:
  `cat /sys/devices/system/cpu/intel_pstate/no_turbo` (1 is benchmarking
  mode) and `cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor`.
  When a measurement needs the other mode, ask the owner to run `turbo`
  rather than changing the settings yourself, and tell them when the
  measurement is done so they can switch back.
- Wall-clock times are judged only on one machine with `bench-compare`,
  never across runs or runners.
- A failing check is reported with its output, never skipped or relaxed
  to pass.
- Shell heredocs mangle `\n` in Zig string literals on this machine;
  edit Zig files with the Edit or Write tools.

## Rules the code keeps

- **No allocation after `init`.** The benchmarks fail on one.
- **Every limit fails the same way** (SPEC.md §17.2): keep what fits,
  report it in `Diagnostics`, never corrupt.
- **Every contract or configuration mistake is a `@compileError`** with
  an exact message, pinned by a compile-error test.
- **A module before core.** If it can be built on the public API, it
  goes in a module.
- **Pay only for what you declare.** A feature that is off, or a payload
  type that is `void`, generates no code.
- **Sweeps run; they do not compile.** A test over every design, scheme,
  density or size loops at run time, on every core with
  `zui_testing.expectEach` when it is long, and keeps one comptime call
  where what it guarantees is that the call works at comptime. The
  compiler evaluates such a loop on one core, hundreds of times slower.
- **Names over comments.** Comment only what is not obvious from the
  code, and do not reference other files or the spec in comments.
- **Re-create a look, never its vendor's assets.** A design, theme,
  screen or sample that follows an OS or another product (Fluent,
  libadwaita, Breeze, macOS, a Settings app) is rebuilt from its values:
  colors, sizes, spacing, corners, motion and layout, taken from public
  documentation. Never bundle, embed, trace, extract or recreate a
  vendor's fonts (Segoe UI, SF Pro), icons, images, sounds, wording or
  code, nor anything pulled from an OS or its SDKs, even when it is easy
  to reach; use zui's bundled fonts and icons instead, or a replacement
  under a licence that allows redistribution, kept in `text/fonts/`
  beside its licence. Never use a vendor's logo, or name zui or an app
  built on it so it reads as the vendor's or endorsed by it; a vendor's
  name only says which language a design follows. zui does not endorse
  such recreation, and its documents say so (`themes/README.md`,
  *Independence*). When an item seems to need one of these, stop and ask
  the owner.
- LF line endings everywhere.

## Packages and the build

Zig 0.16's package manager behaves in ways that are easy to get wrong:

- **One `zui` module needs one set of options.** A package passes a core
  option to `b.dependency("zui_core", …)` only when the user gave it,
  leaving it `null` otherwise, never an explicit default such as
  `.@"zui-tracy" = false`. Two option sets instantiate core twice, and
  the build fails with "file exists in modules 'zui' and 'zui0'". So
  every package on core declares `zui-debug`, `zui-sanitize-thread`,
  `zui-tracy`, `zui-profile` and `zui-profile-commit` through core's
  `CoreOptions` (`core/build.zig`, reached as `@import("zui_core")`; the
  template keeps its own copy) and passes them all to each package on
  core it depends on, and the root passes them to the packages it
  re-exports; the root's `check` compiles `tests/reexports.zig`, which
  imports `zui` and the apps together.
- **A renderer's or host's entry in the root `build.zig.zon` is not
  lazy.** With `.lazy = true`, `zui.builder.dependency(…)` panics ("must
  use the lazyDependency function"); a `.path` dependency fetches
  nothing anyway, and its own third-party libraries stay lazy.
- **A third-party library is lazy and reached with `lazyDependency`,**
  and a package declares its modules only once its libraries are
  fetched. A package that uses another's modules takes the dependency
  only once it has declared the module it needs
  (`dependency.builder.modules.contains(name)`), or it panics with
  "unable to find module" in CI's empty cache while passing here.
- **"Fetches nothing" is checked with an empty cache:**
  `zig build --help --global-cache-dir <empty dir>` after deleting any
  `zig-pkg/`. With the usual cache, Zig copies the lazy packages it
  already has into `zig-pkg/` without the network, and a fetch goes
  unnoticed.
- A dependency's build sees no `-- <args>` and installs into a prefix of
  its own, which is why the root runs and installs core's benchmark
  executables itself.
- A `.path` cycle (a package naming the root) crashes the toolchain
  before any `build()` runs.

## Commits

- Commit messages follow the history: an imperative subject without a
  prefix ("Add the tracer contract"), of at most 72 characters, and a
  body that says what changed and why, with measurements. The hooks in
  `.githooks/` (`zig build hooks`) check the message, the staged files'
  formatting, and the tests of what a push reaches; a refused commit is
  fixed, never retried with `--no-verify`.
- Work on `main`, as the history does. **Do not push or tag** unless the
  user says to in this session. Every package names `core/`, and any
  other package it uses, by path, so a change is built and tested
  against all of them in place: `zig build test-all` and
  `zig build check-all` run every package's steps.
