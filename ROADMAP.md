# Roadmap

SPEC.md is the contract, and its §21 orders the work into stages by what
depends on what. The roadmap is how each stage is built and judged: its
items, what is known about each, and what decides that it is done.
ARCHITECTURE.md maps where each part lives.

This file holds what every session reads: where the work stands, the
queue, and how items are labelled and judged. What remains is in
`docs/roadmap/`, a directory per group of items, holding the group's
`README.md` and a file per item not yet finished; what is finished is in
`docs/progress/`, the same way, with
[`docs/progress/PROGRESS.md`](docs/progress/PROGRESS.md) its hub:

| File | Holds |
|---|---|
| [`docs/progress/01-measure/`](docs/progress/01-measure/README.md) to [`docs/roadmap/11-polish/`](docs/roadmap/11-polish/README.md) | one stage of SPEC.md §21 each: what it delivers, when it is done, and its items |
| [`docs/roadmap/12-font-system/`](docs/roadmap/12-font-system/README.md) | stage 12, text: zui's own face, the text contract that shapes once, runs and a new atlas, shaping, bidirectional and complex scripts, fallback |
| [`docs/roadmap/13-later/`](docs/roadmap/13-later/README.md) | what is built only with a measured win or a demonstrated need, and what is not taken from Clay |
| [`docs/roadmap/14-macos/`](docs/roadmap/14-macos/README.md) | macOS, set aside until the owner takes it up, and stage 14, its Metal backend |
| [`docs/progress/15-charter/`](docs/progress/15-charter/README.md) | stage 15, the charter: the platform plan's scope in the spec, its items in the roadmap, and the module graph |
| [`docs/roadmap/16-defects/`](docs/roadmap/16-defects/README.md) | stage 16, standing defects: the core's limits, the Windows, Linux and terminal hosts, the glyph atlas |
| [`docs/roadmap/17-draw/`](docs/roadmap/17-draw/README.md) | stage 17, drawing: `zui_draw`, the CPU reference, conformance against it, the renderers on it, effects, a larger vocabulary, a color filter over everything drawn, and paths after research into them |
| [`docs/roadmap/18-gpu/`](docs/roadmap/18-gpu/README.md) | stage 18, the GPU: `zui_gpu`, its shaders, and zui's own Direct3D, OpenGL, WebGL 2, Vulkan and WebGPU backends; sokol retired |
| [`docs/roadmap/19-present/`](docs/roadmap/19-present/README.md) | stage 19, presentation: the present contract, the loop by the frame clock, hosts that keep time, loss and resize, damage, cells as units |
| [`docs/roadmap/20-input/`](docs/roadmap/20-input/README.md) | stage 20, input: the second breaking change, designed once and adopted by the core, the modules, the wire and the hosts |
| [`docs/roadmap/21-windowing/`](docs/roadmap/21-windowing/README.md) | stage 21, windowing: window operations, popups, touch and pen, game input, Wayland and X11 on zui's own wire, the terminal's cells, data transfer |
| [`docs/roadmap/22-web/`](docs/roadmap/22-web/README.md) | stage 22, the web: one way to run, single-threaded, text and keys, an address and a document |
| [`docs/roadmap/23-accessibility/`](docs/roadmap/23-accessibility/README.md) | stage 23, accessibility: semantics that say enough, and bridges on Linux, the web and Windows |
| [`docs/roadmap/24-mobile/`](docs/roadmap/24-mobile/README.md) | stage 24, mobile: Android and iOS hosts |
| [`docs/roadmap/25-audio/`](docs/roadmap/25-audio/README.md) | stage 25, audio: an audio contract and its backends |
| [`docs/roadmap/26-profile/`](docs/roadmap/26-profile/README.md) | stage 26, profiling: `zui_profile`'s collector, I/O and waits, counters and sampling, the analyzer's reports, a steady machine, the viewer, startup and closing, scripted and guided runs |
| [`docs/roadmap/27-locale/`](docs/roadmap/27-locale/README.md) | stage 27, localization: `zui_locale`'s catalogs, plurals, numbers and dates, a pseudo-locale, the tour in every script |
| [`docs/roadmap/28-embed/`](docs/roadmap/28-embed/README.md) | stage 28, content drawn elsewhere: an element another thread, process or GPU queue draws, by a shared texture, shared GPU memory or a layer the system composites |
| [`docs/roadmap/29-agents/`](docs/roadmap/29-agents/README.md) | stage 29, agents in development: `zui_agent` and `zui-agent`, through which a coding agent runs, sees, drives, debugs and audits an application, and scripts what it found |
| [`docs/roadmap/30-assist/`](docs/roadmap/30-assist/README.md) | stage 30, agents for an application's users: `zui_assist`'s grants, plans approved and run as scripts, confirmations an agent cannot reach, the journal and its retention, models and an application's own actions |
| [`docs/roadmap/31-compute/`](docs/roadmap/31-compute/README.md) | stage 31, sharing the GPU with a program's compute: a device the program made, no wait on work not zui's, zui's GPU time and each frame's budget, drawing into the program's frame, streams a compute kernel writes |
| [`docs/roadmap/32-stats/`](docs/roadmap/32-stats/README.md) | stage 32, live frame statistics: `zui_stats`'s ring in shared memory, collected by `zui_app` only when declared, and the viewer `zui-stats` in another process; no readout in the application |
| [`docs/roadmap/33-adaptive/`](docs/roadmap/33-adaptive/README.md) | stage 33, adaptive applications: `zui_adaptive`'s shell, which arranges an application declared once by idiom, strategy and space; the place of interaction held still; focus by direction; components that adapt; the device lab |
| [`docs/roadmap/34-consumers/`](docs/roadmap/34-consumers/README.md) | stage 34, agents that build applications: the scaffold, guides and skills for coding agents outside this repository, their installs, their measured worth, and more parts |
| [`docs/roadmap/35-inspector/`](docs/roadmap/35-inspector/README.md) | stage 35, the inspector: `zui_debug` in a window of its own, built from zui's components, with marks over the application, elements found and copied for a person or an agent, and research into source locations and streams |
| [`docs/roadmap/36-selection/`](docs/roadmap/36-selection/README.md) | stage 36, selection: research into text selected wherever an element opts in, and into selecting several things by dragging around them |
| [`docs/roadmap/37-key-bindings/`](docs/roadmap/37-key-bindings/README.md) | stage 37, key bindings: research into actions an application names, the parts of its tree they hold in, and keys its user changes |
| [`docs/roadmap/decisions.md`](docs/roadmap/decisions.md) | the decisions made, and those still open |
| [`docs/progress/PROGRESS.md`](docs/progress/PROGRESS.md) | every item done or retired, by group |
| [`docs/progress/former-ids.md`](docs/progress/former-ids.md) | the letter IDs items had before, and labels since renamed, for commit messages and older reports |

Each item says:

- **Grounding:** what we know, with the code that shows it.
- **Plan:** what to change.
- **Done when:** the test or measurement that decides it.
- **Status:** what is done and what remains.
- **Spec:** the sections it implements.

## Labels

An item is named `{group}:{item}`, each part a number and a name:

```text
10-reach:04-window-decorations
│  │     │  └─ what the item is
│  │     └──── its place in the group
│  └────────── the group: stage 10 of SPEC.md §21, "Reach"
└───────────── the stage's number in SPEC.md §21
```

- **The group** is a stage of SPEC.md §21 under its number there: `01`
  to `11`, the stages built first; `12-font-system`, and `14-macos` to
  `25-audio`, the platform plan's stages, which §21 lists in the order
  of the plan's waves, so their numbers are not their order;
  `26-profile` to `37-key-bindings`, stages added after the plan; and
  `13-later`, which is no stage. `14-macos` also holds macOS's work set
  aside. Its items live in `docs/roadmap/<group>/` until they are
  finished, then in `docs/progress/<group>/`.
- **The item's number** is its place in the group's planned order when
  it was written down; its name says what it builds. Each name, the
  group's and the item's, is one to three words in lower kebab case. An
  item is the file `<item>.md` in its group's directory, under the
  heading `## <label> — <title>`, so
  `grep -rn '^## 10-reach:04' docs/roadmap/ docs/progress/` finds it.
- **Labels are stable.** Commit messages and other documents cite them,
  so a label is never renamed or renumbered, even when the queue is
  reordered. A new item takes the next number in its group, and numbers
  are never reused, so a gap is an item that was merged. A retired item
  keeps its label and says why it was retired. A label that was renamed
  is listed in `docs/progress/former-ids.md`.
- A label is written in backticks wherever it is cited, in full, so that
  a search for it finds every mention.

## Where we are

| Release or stage | Scope | Status |
|---|---|---|
| 0.1 | layout core, text wrapping, measurement cache, render commands | shipped |
| 0.2 | input, focus, clipping, scrolling, floating, state | shipped |
| 0.3 | task pools, `needsFrame`, frames held by a render thread | shipped; task pools are deleted in stage 2 |
| 0.4 | `zui_widgets`, `zui_reflect`, `zui_testing` | shipped |
| 0.5 | layout performance, parallel measurement, benchmarks | shipped |
| after 0.5 | declaration work: −42% to −56% | on `main` |
| 0.6, in part | `bench-compare`, startup benchmarks, task completions at `beginFrame`, the async design | done; the rest of 0.6 became stage 1 |
| [1, measure](docs/progress/01-measure/README.md) | instruction counts in CI, the tracer contract and `zui_tracy`; after stage 7, benchmarks that can be trusted | done; a commit compared with itself over three code layouts calls nothing, its intervals 0.52% wide on average, and a change that only moves code is not called |
| [2, the frame record](docs/progress/02-frame-record/README.md) | the code brought to the spec's shape: `Context(config)`, the record's parameters, input as events, `endFrame` that always returns a frame, `TaskPool` deleted, `nextFrame`; letter spacing; the environment and host requests; sources in the core; `zui_async`; the backends on the new API, the demo's thumbnails on `KeyedLoads` | done; the demo idles at 0% CPU |
| [3, the contracts](docs/progress/03-contracts/README.md) | the renderer contract and the generated commands; the host contract and `RecordBuilder`; the conformance suites; `Features`; `zui_app`; the raylib adapter host | done; the backends are renderers and pass the renderer suite in CI, raylib's host passes the host suite, and the demo runs through `zui_app`, presenting its first frame 288 ms after the process starts; lowering comes with stage 8's commands |
| [4, a native host](docs/progress/04-native-host/README.md) | the Windows host, with dropped files and lifecycle events in the record; the system material; `zui_app` with the application's own text contract | done; the sokol renderer's tour runs on it unchanged, through `zui_app`, and idles at 0% CPU, and the same code shows Mica or a solid background |
| [5, the wire](docs/progress/05-wire/README.md) | relay; `zui_wire`; replay in `zui_testing`; the wire host, renderer and client; file watching as a source | done; editing a theme file restyles a running window on the Windows host within 4 ms; a recorded session of the sokol renderer's tour replays to identical commands without starting any work, the sokol renderer's tour goes over the wire at a hundredth of its frames' whole size, but for the screen that moves every box, and it runs in one process and draws in another on the Windows host, its keys going back |
| [6, text and layout](docs/progress/06-text-and-layout/README.md) | the single-line fast path, the whole-string cache, static styles, the box tree's layout, emission and declaration, line-break segmentation, the grow basis, aspect ratio and natural sizes, dividers and decorated images, floating options, right-to-left layout, wrap; the backends drawing images' tint and corner radius; after stage 7, the data-oriented design audit's findings | done; the box tree's and warm text's budgets met, as they were then judged with Turbo Boost on: the box tree declares in 48.9 µs and lays out and emits in 89.2 µs, warm text in 90.5 µs; a box tree of static styles declares in 28.0 µs; the raylib and sokol renderers draw tinted, rounded images and pass the renderer suite that checks them. The audit: a tooltip declared before a 3,000-cell grid lays out in 79 µs, not 671 µs; warm text −43%; `init` from 138 µs to 92 µs; the budgets judged in benchmarking mode |
| [7, gestures](docs/progress/07-gestures/README.md) | arbitration by motion component, zoom, long press, double tap, momentum, the intents and custom recognizers; drag and drop between elements | done: a carousel in a list, a pinch starting on a list inside a map, a lasso module against a map's pan, and `zui_testing.Driver.drag` moving an item between two lists, out of one that scrolls by dragging |
| [8, effects](docs/progress/08-effects/README.md) | gradients, shadows and glow; backdrop blur; effects in the corners of a decoration that draws nothing; transforms with hit inversion; materials; HDR and wide gamut | done: the sokol renderer draws gradients, shadows, backdrop blurs, transforms and materials through a shader of its own and passes the renderer suite, its effects rounded by a decoration that draws nothing, a pointer hits a turned button where it is drawn, and a frame without effects runs no more instructions than before; `zui.ExtendedColor` is clamped for a renderer that draws only `Color`, and on a monitor in HDR the Windows host opens the window in scRGB and reports its headroom, and the sokol renderer shows twice SDR white at 2.00× and four times it at 4.00×, measured off the desktop |
| [9, seeing the UI](docs/progress/09-seeing-the-ui/README.md) | `zui_debug`; semantics and accessibility actions; safety sweeps; the demo in a browser | done: every `zui_widgets` control lists its semantics, and the Windows host bridges them to UI Automation with each control's pattern, its state and changes, and every action, so a client out of process toggles, sets, expands, selects, scrolls and invokes the native hosts' accessibility example; the sokol renderer's tour runs in a browser at the display's frame rate, from the published page, in a Web Worker behind a page that draws its frames over `zui_wire` and sleeps between the frames the tour needs; `Frame.inspect` and the inspector's diagnostics, fallbacks, zone times from its `ZoneTimer` tracer, element tree and hovered element's configs, and its theme reloaded from a watched file; the raylib renderer's tour opens it with F12 through `zui_app`'s `zuiObserve`, and draws every screen with it open within its limits |
| [10, reach](docs/progress/10-reach/README.md) | Linux and web hosts; services; window decorations; many windows; hosts whose platform owns the loop | done: the Linux host passes the conformance suites on Wayland and X11, the tour runs on it unchanged and idles at 0% CPU, and the theme example restyles on a file change; the web host, services, window decorations, many windows and the platform-owned loop are done |
| [11, polish](docs/roadmap/11-polish/README.md) | `zui_motion` and exit ghosts; the design system (SPEC.md §18); text editing with IME; `zui_color`, `zui_icons`, skins and theme packs; samples, the template and a profiling guide | in progress: `zui_motion`, exit animations, `zui_color`, the skin contract, the profiling guide, the design system's resolver, `zui_design`, the default design, motion in the core, the focus ring outside its control, the tour's 24-unit targets and italics, fifteen designs from tokens, and every preference following the system or fixed by the user are done, and the tour is rebuilt as Berthline (`11-polish:52-port-model` to `11-polish:60-rules-that-spread`) |
| [the platform plan](PLATFORM-AUDIT-2026-11-27-dbdf313.md), stages 12 and 14 to 25 | zui owning its windowing, GPU backends, drawing and text, in seven waves: [15, the charter](docs/progress/15-charter/README.md) and [16, defects](docs/roadmap/16-defects/README.md) (wave 0); [17, drawing](docs/roadmap/17-draw/README.md), [18, the GPU](docs/roadmap/18-gpu/README.md), [19, presentation](docs/roadmap/19-present/README.md), [20, input](docs/roadmap/20-input/README.md), [21, windowing](docs/roadmap/21-windowing/README.md), [12, text](docs/roadmap/12-font-system/README.md), [22, the web](docs/roadmap/22-web/README.md), [23, accessibility](docs/roadmap/23-accessibility/README.md), [24, mobile](docs/roadmap/24-mobile/README.md), [25, audio](docs/roadmap/25-audio/README.md) and [14, Metal](docs/roadmap/14-macos/README.md) | in progress, wave 0: the scope is in the spec (`15-charter:01-scope-in-spec`), the plan in the roadmap (`15-charter:02-enter-the-roadmap`), and modules build on the modules beneath them in a graph the build checks (`15-charter:03-module-graph`); the Linux and web hosts report the environment (`16-defects:06-environment-on-linux-and-web`); `zui_truetype` reads and rasterizes fonts in Zig (`12-font-system:02-own-face`); the scene builder builds the warm text wall in 102 µs and the box tree in 12.6 µs (`17-draw:02-scene-builder`); the CPU reference draws the test card (`17-draw:03-cpu-reference`) and the renderer suite compares pixels with it (`17-draw:04-conformance-on-the-reference`); the GPU contract and its recording backend are in (`18-gpu:01-contract`); floating elements order in stacking contexts, the box tree's declaration 2.6% slower for it (`17-draw:08-stacking-contexts`); the present contract is in the spec and the host contract, with present paths, a frame clock and pacing checks no host passes yet (`19-present:01-contract`); `zui_app` runs each window by its frame clock, bounds every wait on the render thread and survives a failed frame (`19-present:02-the-app-loop`); the second breaking change's input, environment, requests and semantics are in the spec, not yet in code (`20-input:01-contract`) |
| [26, profiling](docs/roadmap/26-profile/README.md), [27, localization](docs/roadmap/27-locale/README.md), [28, content drawn elsewhere](docs/roadmap/28-embed/README.md) | added after the platform plan, at the owner's request of 2026-11-27: a profiler any application runs, `zui_locale`, and an element another thread, process or GPU queue draws | in progress: the profiler, localization and content streams are in the spec; `zui_locale`'s catalogs, plurals, numbers and dates are done; `zui_profile`'s I/O and waits, counters and sampling are done, `zui-profile setup` and `restore` leave Linux and Windows as they found them, and its collector, `report`, `query` and viewer are built |
| [29, agents in development](docs/roadmap/29-agents/README.md), [30, agents for users](docs/roadmap/30-assist/README.md) | added at the owner's request of 2026-11-29: a coding agent runs, sees, drives, debugs and audits an application on zui by default in development, with feedback made for it and scripts made from what it did; an application's users bring their own agent or use the application's own actions, through grants, plans approved and run unchanged, confirmations only a person answers, and a journal that undoes any run for days | in progress: `zui_agent` and `zui-agent` (SPEC.md §19.14) and `zui_assist` (§19.15) are in the spec |
| [31, sharing the GPU with a program's compute](docs/roadmap/31-compute/README.md) | added at the owner's request of 2026-12-01: zui on a device the program made, beside a compute library that places a game's simulations across every device, waiting on nothing that is not its own, reporting its GPU time, memory and each frame's budget, drawing into the program's frame, and showing streams a compute kernel writes | in progress: sharing the GPU is in the spec (SPEC.md §16.10, `31-compute:01-in-spec`) |
| [32, live frame statistics](docs/roadmap/32-stats/README.md) | added at the owner's request of 2026-12-05: an application's frame statistics written, only when its build declares them, into a ring of shared memory that a viewer in another process finds, reads and draws on its own clock, on Linux, Windows and the web; no application draws a performance readout of its own | not started |
| [33, adaptive applications](docs/roadmap/33-adaptive/README.md) | added at the owner's request of 2026-12-07: an application declared once and arranged well on a phone, a tablet, a foldable, a desktop window of any shape, a handheld and a TV, behaving as each one's users expect and never moving what they are using | not started |
| [34, agents that build applications](docs/roadmap/34-consumers/README.md) | added at the owner's request of 2026-12-07: apps made from tested parts, guides that match the zui they are built on, and skills for every vendor's agent | in progress: the scaffold, eight guides and six skills are built; next, the first installs |
| [35, the inspector](docs/roadmap/35-inspector/README.md), [36, selection](docs/roadmap/36-selection/README.md), [37, key bindings](docs/roadmap/37-key-bindings/README.md) | added at the owner's request of 2026-12-23: the debug overlay as a window of its own; text and several things at once selected; every shortcut an action its user can rebind | not started |

No release is tagged; everything is on `main`. From here, work is
tracked by stage rather than by release number. Each stage may be tagged
when it is done.

Measured on the reference machine (i9-10900K) in benchmarking mode
(Turbo Boost off, 3.7 GHz, the `performance` governor), the fastest
frame at `9154f3f`, after the audit's `06-text-and-layout:14-layer-sort`
to `06-text-and-layout:18-string-cache-keys-apart`, against the budgets
of SPEC.md §20.2:

| Scenario | Declaration | `endFrame` | Budget |
|---|---|---|---|
| 4,096 boxes, depth 8 | 57.3 µs | 108.6 µs | layout and emission < 125 µs, declaration < 69 µs: both met |
| 1,000 texts, warm caches | 17.7 µs | 66.5 µs | < 150 µs: met |
| 4,096 boxes of static styles | 28.5 µs | 104.4 µs | |
| 4,000 children of one parent | 56.3 µs | 77.1 µs | |

These are the fastest of six runs (five for the last two rows) of
`zui-bench --core 3`, whose fastest box-tree frames were 57.3 to 58.1 µs
for declaration and 108.6 to 109.0 µs for layout and emission, and warm
text's 66.5 to 67.4 µs. Until `9154f3f` the budgets were 100 µs, 55 µs
and 120 µs and were judged with Turbo Boost on, where the box tree had
measured 48.9 µs and 89.2 µs after
`06-text-and-layout:05-box-tree-declaration-budget`. The owner moved
them to the mode `bench-compare` measures in, which is steadier
(turbo-on runs had drifted by 10% on the same instructions), scaling
each by 1.25, the box tree's own ratio of turbo-off to turbo-on time.

## The queue

Work is taken from the top. The first row whose status is not `waiting`
is the next item, and CLAUDE.md says how to take it on. An item too
large for one sitting lands in slices, each a commit, the session's last
leaving every check green, and its **Status** line says which slice is
next. An item's entry is its file in `docs/roadmap/<group>/`.

`16-defects:20-pipeline-in-stages` heads the queue at the owner's
request of 2026-11-29: the next orchestrated run works it first and
alone. Its work is the ten packages of
`PIPELINE-AUDIT-2026-11-29-c93dd25.md` §6, which says which of them run
side by side, and no other row is taken until its **Status** says its
last package has landed.

| Item | Where | Waits for | Status |
|---|---|---|---|
| `16-defects:20-pipeline-in-stages` | `.github/`, `tools/ci/`, `.githooks/`, `build.zig`, `core/build.zig`, `apps/tour/`, `apps/test_card/`, `hosts/native/`, `renderers/terminal/`, `examples/template/`, `CLAUDE.md`, `docs/` | | waiting on CI: the audit's §7, the first runs on GitHub (jobs, runner-minutes, wall time, caches, Pages) |
| `16-defects:30-windows-runner-exit` | `core/build.zig`, `.github/workflows/full.yml` | | waiting on CI: three nightly full-matrix runs that pass core's Windows shards; a `zui_app` hang was reproduced on Windows and fixed, CI's own "failed to respond" was not, and came back in `zui_motion` (run 47530953947) and `zui_async` (run 47958531169) |
| `16-defects:43-small-packages-time` | `.github/workflows/ci.yml`, `docs/development.md` | | waiting on CI: the first run of a UTC day, whose cold cache must leave the small packages' job under 10 minutes; `themes: tests and checks` took 6 cold |
| `26-profile:05-analyzer` | `profile/` | `26-profile:03-io-and-waits`, `26-profile:04-counters-and-sampling` | waiting on `26-profile:08-startup-and-close`: built, but for the slow close |
| `11-polish:101-corner-system` | `SPEC.md`, `core/src/`, `core/zui_design/`, `draw/`, `themes/` | | open decision 12: its first slice, discovery planned outside this repository, lays out the options; then the owner's choice |
| `16-defects:89-menu-check-marks` | `core/zui_widgets/` | waiting on the owner: built; `Menu`'s `checkable` permutations | waiting on the owner: built; the look at the check icon, now that every app loads the icon font |
| `16-defects:93-systemic-snapping` | `core/src/`, `core/zui_testing/`, `text/glyphs/`, `draw/` | | |
| `11-polish:77-alignment-pass` | `core/zui_design/`, `core/zui_widgets/`, `core/zui_widgets_data/`, `apps/tour/` | `16-defects:81-stepper-glyph-centering`, `16-defects:84-mirrored-tour`, `16-defects:85-steady-snapping`, `16-defects:93-systemic-snapping` | |
| `11-polish:95-shared-column-track` | `SPEC.md`, `core/src/`, `core/zui_widgets/`, `core/zui_appearance/`, `apps/tour/` | | |
| `11-polish:96-icon-font-everywhere` | `apps/`, `hosts/`, `text/fonts/`, `core/zui_icons/`, `core/src/design.zig`, `examples/template/` | | in progress: every app loads the icon font, the calendar's arrows and the clock's phases are icons, and the widgets keep their text fallbacks by the owner's choice; next, the icons' contrast in the text field, the toasts and the clock, then the owner's look |
| `11-polish:97-hit-area-apart` | `SPEC.md`, `core/src/`, `core/zui_design/`, `core/zui_widgets/` | | waiting on the owner: built, `counts` within 2%, `bench-compare` measured (`init` 1.2% slower, kept); a look at the tour with a coarse pointer |
| `12-font-system:07-underline` | `core/src/`, `text/`, `draw/`, `renderers/terminal/`, `core/zui_widgets/` | | waiting on CI: built; core's and draw's instruction counts within 2%, and the Linux display and browser suites |
| `11-polish:104-tour-window-material` | `apps/tour/`, `core/zui_widgets/`, `core/zui_design/`, `hosts/native/` | | waiting on the owner: built; the owner's look at the tour on Mica, in `hosts/native/` |
| `34-consumers:09-guides-gaps` | `plugins/zui/` | built; an agent asked for a shader backdrop finding materials from the guides alone | |
| `16-defects:98-steady-corners` | `core/src/`, `core/zui_testing/`, `core/zui_design/` | | |
| `16-defects:99-first-frame-placement` | `SPEC.md`, `core/src/`, `core/zui_widgets/`, `core/zui_widgets_data/`, `core/zui_appearance/` | | |
| `16-defects:100-last-frame-sizes` | `core/zui_testing/`, `core/zui_widgets/`, `core/zui_widgets_data/`, `core/zui_widgets_views/`, `core/zui_appearance/`, `apps/tour/` | `16-defects:99-first-frame-placement`, `11-polish:95-shared-column-track` | |
| `16-defects:101-scrollbar-look` | `core/zui_widgets/` | | |
| `16-defects:102-scroll-areas` | `core/zui_widgets_views/`, `apps/tour/` | `16-defects:101-scrollbar-look` | |
| `16-defects:103-uncheck-transition` | `core/zui_widgets/`, `apps/tour/` | | |
| `16-defects:104-checkbox-check` | `core/zui_widgets/` | `16-defects:103-uncheck-transition` | |
| `16-defects:105-manifests-table` | `apps/tour/`, `core/zui_widgets/` | | |
| `16-defects:106-photo-tile-corners` | `apps/tour/` | | |
| `11-polish:105-photos-fill-row` | `apps/tour/` | `16-defects:106-photo-tile-corners` | |
| `16-defects:107-time-columns-look` | `core/zui_widgets/`, `core/zui_widgets_data/` | | |
| `16-defects:108-date-beside-time` | `apps/tour/` | | |
| `11-polish:106-banner-placement` | `core/zui_widgets/`, `apps/tour/` | | |
| `16-defects:109-drag-cursor` | `SPEC.md`, `core/src/`, `core/zui_widgets_views/`, `hosts/native/`, `apps/tour/` | | |
| `16-defects:110-steady-field-text` | `core/zui_widgets/` | | |
| `16-defects:111-system-over-slider` | `SPEC.md`, `core/zui_design/`, `core/zui_appearance/` | | |
| `16-defects:112-color-picker-clipping` | `core/zui_widgets_data/` | | |
| `16-defects:113-blank-window-at-launch` | `core/zui_app/`, `hosts/` | | open decision 14: its first slice finds the cause and measures the options; then the owner's choice |
| `11-polish:107-settings-groups` | `SPEC.md`, `core/zui_design/`, `core/zui_appearance/`, `apps/tour/` | | |
| `11-polish:108-reduced-motion-words` | `core/zui_appearance/`, `apps/tour/` | `11-polish:107-settings-groups` | |
| `11-polish:109-color-spaces` | `core/zui_color/`, `core/zui_widgets_data/` | `16-defects:112-color-picker-clipping` | |
| `11-polish:110-adjust-every-color` | `SPEC.md`, `core/zui_design/`, `apps/tour/` | | open decision 15: its first slice compares the ways in images; then the owner's choice |
| `11-polish:111-field-selection` | `core/src/`, `core/zui_widgets/`, `hosts/` | `16-defects:110-steady-field-text` | |
| `35-inspector:01-inspector-in-spec` | `SPEC.md` | | |
| `35-inspector:02-snapshot-and-picker` | `core/src/`, `core/zui_debug/` | `35-inspector:01-inspector-in-spec` | |
| `35-inspector:03-inspector-view` | `core/zui_debug/`, `core/zui_widgets_data/` | `35-inspector:02-snapshot-and-picker` | |
| `35-inspector:04-own-window` | `core/zui_app/`, `core/zui_debug/`, `apps/tour/`, `hosts/`, `examples/template/` | `35-inspector:03-inspector-view` | |
| `35-inspector:05-marks-on-the-page` | `core/zui_debug/` | `35-inspector:04-own-window` | |
| `35-inspector:06-copy-elements` | `core/zui_debug/` | `35-inspector:05-marks-on-the-page` | |
| `35-inspector:07-source-locations` | `core/src/`, `core/zui_debug/` | `35-inspector:02-snapshot-and-picker` | |
| `35-inspector:08-stream-capture` | `core/zui_debug/`, `core/zui_app/` | `35-inspector:04-own-window` | |
| `36-selection:01-text-selection` | `SPEC.md`, `core/src/`, `core/zui_widgets/` | | |
| `36-selection:02-marquee` | `SPEC.md`, `core/zui_widgets/`, `core/zui_widgets_data/` | | |
| `37-key-bindings:01-design` | `SPEC.md`, `core/` | | |
| `17-draw:19-layers-and-shading` | `SPEC.md`, `draw/`, `gpu/`, `renderers/gpu/`, `core/src/` | | open decision 7: its first slice lays out the options; then the owner's choice |
| `28-embed:07-cpu-producers` | `SPEC.md`, `core/zui_async/`, `core/zui_app/`, `renderers/` | | open decision 8: its first slice lays out the options; then the owner's choice |
| `12-font-system:08-sizes-and-families` | `SPEC.md`, `core/src/`, `text/`, `core/zui_design/` | | open decision 9: its first slice lays out the options; then the owner's choice |
| `11-polish:100-brand-over-design` | `SPEC.md`, `core/zui_design/`, `core/zui_widgets/`, `core/src/` | | open decision 10: its first slice lays out the options; then the owner's choice |
| `11-polish:82-sibling-input-sizes` | `core/src/`, `core/zui_widgets/`, `apps/tour/` | `11-polish:95-shared-column-track` | waiting on `11-polish:95-shared-column-track`: the controls end on one edge, but move there a frame after the page appears |
| `11-polish:80-dropdown-window` | `core/zui_widgets/`, `apps/review/` | `11-polish:79-steady-dropdown-width` | waiting on the owner: the column's motion, the wheel a notch an option and `drum` the default, in the review's `SlidingColumn` previews and a `.window` dropdown |
| `11-polish:83-date-range-shapes` | `core/zui_widgets_data/`, `core/zui_widgets/` | `16-defects:85-steady-snapping` | waiting on the owner: the defaults (a band of 0.8 of a day, a short fade across rows, plain ends, no border), the short fade and the hover (any day's hover inside the range, dimming the end a click moves) in the review |
| `11-polish:85-today-marker` | `core/zui_widgets_data/`, `core/zui_widgets/` | `11-polish:83-date-range-shapes` | waiting on the owner: today's mark in the review's `Calendar` previews named `today_*`, the default (a fill inside a ring, with the tooltip on) and the one ring, the same alone, over a chosen day, in a range and on its ends |
| `11-polish:87-clock-face` | `core/zui_widgets_data/`, `core/zui_icons/` | `11-polish:96-icon-font-everywhere` | waiting on the owner: the twelve ticks, the band behind them and the phase icons of `Clock`'s previews |
| `11-polish:88-daylight-by-place` | `core/zui_widgets_data/`, `core/zui_locale/`, `hosts/` | `11-polish:87-clock-face` | |
| `17-draw:06-effects` | `draw/`, `gpu/`, `renderers/gpu/` | `17-draw:05-renderers-on-draw`, `18-gpu:01-contract`, `18-gpu:03-direct3d`, `18-gpu:04-opengl` | waiting on Linux: built, and checked on Direct3D 12, Vulkan and WebGL 2; `zig build conformance` in `renderers/gpu/`, which no CI job runs on Linux, to compare its effects on OpenGL |
| `11-polish:12-developer-experience-audit` | `examples/`, `README.md`, `docs/` | `11-polish:09-template-project`, `11-polish:10-samples`, `18-gpu:08-retire-sokol` | |
| `17-draw:09-color-filter` | `core/src/`, `core/zui_design/`, `draw/`, `gpu/`, `renderers/`, `apps/tour/` | `11-polish:63-color-adjustments-and-high-contrast`, `17-draw:05-renderers-on-draw`, `19-present:01-contract`, `18-gpu:03-direct3d`, `18-gpu:04-opengl`, `18-gpu:05-webgl2` | |
| `17-draw:18-path-builder-speed` | `core/src/`, `draw/` | | in progress: in benchmarking mode the chart, the node graph and the trail meet their budgets; the sparklines (194.7 µs of 150) and the shapes between elements (43.9 µs of 40) do not, though within their budgets in instructions; next, their time |
| `11-polish:76-card-surface-roles` | `apps/test_card/`, `draw/` | `11-polish:72-surface-kinds`, `17-draw:18-path-builder-speed` | waiting on `17-draw:18-path-builder-speed` |
| `17-draw:12-reference-paths` | `core/src/`, `draw/`, `apps/test_card/` | `17-draw:11-paths-in-spec`, `17-draw:18-path-builder-speed` | waiting on `17-draw:18-path-builder-speed`: slices 1 to 4, paths declared, flattened, lowered, hit, built into segments and bands and drawn by the reference, `zui_curves`, and `bench-vector`'s path rows, 7 to 107 times over their provisional budgets; the test card's scene with or after `17-draw:13-gpu-paths` |
| `17-draw:15-outline-icons` | `core/src/`, `draw/`, `apps/test_card/` | `17-draw:12-reference-paths` | |
| `17-draw:13-gpu-paths` | `gpu/` | `17-draw:12-reference-paths`, `18-gpu:03-direct3d`, `18-gpu:04-opengl`, `18-gpu:05-webgl2` | |
| `17-draw:14-views-on-paths` | `core/zui_widgets_views/`, `renderers/terminal/` | `17-draw:13-gpu-paths` | |
| `11-polish:91-static-maps` | `core/zui_widgets_views/`, `draw/`, `examples/samples/` | `17-draw:14-views-on-paths` | |
| `11-polish:92-interactive-maps` | `core/zui_widgets_views/`, `examples/samples/` | `11-polish:91-static-maps` | waiting on `11-polish:91-static-maps` |
| `17-draw:16-anchored-shapes` | `SPEC.md`, `core/src/`, `draw/`, `apps/test_card/` | `17-draw:12-reference-paths`, `17-draw:08-stacking-contexts` | |
| `19-present:03-hosts-keep-time` | `hosts/`, `renderers/terminal/` | `19-present:02-the-app-loop`, `18-gpu:03-direct3d`, `18-gpu:04-opengl` | in progress: slices 1 to 5 done (Wayland, X11, the terminal, the web and Windows); remaining: a resize acknowledged, two displays at different rates, real Xorg and the jitter |
| `26-profile:08-startup-and-close` | `core/zui_profile/`, `profile/` | `26-profile:05-analyzer`, `19-present:03-hosts-keep-time` | |
| `19-present:04-loss-and-resize` | `hosts/`, `gpu/`, `core/zui_app/` | `19-present:03-hosts-keep-time` | |
| `18-gpu:06-vulkan` | `gpu/vulkan/` | `18-gpu:03-direct3d`, `19-present:02-the-app-loop` | in progress: slices 1 to 4, Vulkan 1.3 through `libvulkan.so.1` or `vulkan-1.dll` loaded at run time, offscreen and in Wayland, X11 and Win32 windows, passing the contract's suite and the test card's scenes on NVIDIA, anv and lavapipe on Linux and on NVIDIA on Windows (`conformance` by hand), first in `renderers/gpu`'s `default_backends` on Linux and after Direct3D 12 on Windows, `ZUI_GPU_BACKENDS=vulkan` starting OpenGL and `ZUI_GPU_BACKENDS=direct3d12` Vulkan; waiting on `19-present:04-loss-and-resize` for a lost device recovered |
| `28-embed:08-memory-on-demand` | `SPEC.md`, `core/src/`, `renderers/`, `hosts/` | | open decision 11: its first slice lays out the options; then the owner's choice; taken late |
| `31-compute:02-adopt-a-device` | `gpu/`, `hosts/native/` | `31-compute:01-in-spec`, `18-gpu:03-direct3d`, `18-gpu:06-vulkan` | waiting on Linux: built, and checked on Direct3D 12 and Vulkan on Windows, and on Linux's Wayland with the validation layer; on X11 a swapchain's resize waits 1.2 s for the program's other queue, with mailbox and fifo alike |
| `31-compute:03-gpu-timing` | `gpu/`, `core/zui_profile/` | `31-compute:02-adopt-a-device` | |
| `31-compute:05-record-into` | `gpu/`, `renderers/`, `core/zui_app/` | `31-compute:02-adopt-a-device` | |
| `20-input:04-hosts-adopt` | `hosts/`, `renderers/terminal/` | `20-input:02-core-modules-adopt` | in progress: every host moved and the old names gone; the Windows IME built; next, composing with a real IME on Windows by hand, and a check that each host's conformance covers every event |
| `21-windowing:10-fullscreen` | `core/src/`, `core/zui_app/`, `hosts/`, `apps/tour/` | `33-adaptive:01-adaptive-in-spec`, `20-input:04-hosts-adopt` | |
| `26-profile:09-scripted-runs` | `core/zui_profile/`, `profile/` | `26-profile:05-analyzer`, `20-input:02-core-modules-adopt` | |
| `26-profile:10-guided-runs` | `core/zui_profile/` | `26-profile:07-viewer`, `20-input:04-hosts-adopt` | |
| `32-stats:02-web-transport` | `hosts/web/`, `SPEC.md` | `32-stats:01-stats-in-spec` | |
| `32-stats:03-ring-and-format` | `core/zui_stats/`, `core/zui_profile/`, `core/build.zig` | `32-stats:01-stats-in-spec` | waiting on CI: built; the nightly full matrix's ThreadSanitizer job to pass with `zui_stats`' tests |
| `32-stats:04-shared-memory` | `hosts/` | `32-stats:02-web-transport`, `32-stats:03-ring-and-format` | |
| `32-stats:05-collection` | `core/zui_app/`, `renderers/`, `build.zig` | `32-stats:03-ring-and-format`, `32-stats:04-shared-memory` | |
| `32-stats:06-viewer` | `apps/stats/`, `hosts/native/` | `32-stats:05-collection` | |
| `32-stats:07-launch-key` | `core/zui_app/`, `hosts/web/` | `32-stats:06-viewer`, `20-input:02-core-modules-adopt` | |
| `32-stats:08-web-viewer` | `hosts/web/` | `32-stats:02-web-transport`, `32-stats:04-shared-memory`, `32-stats:06-viewer` | |
| `32-stats:09-tour-without-readout` | `apps/tour/`, `core/zui_debug/`, `docs/` | `32-stats:06-viewer`, `32-stats:08-web-viewer` | |
| `18-gpu:07-webgpu` | `gpu/webgpu/`, `hosts/web/` | `18-gpu:05-webgl2` | |
| `19-present:05-damage` | `draw/`, `gpu/` | `19-present:03-hosts-keep-time` | |
| `31-compute:04-frame-budget` | `core/src/`, `core/zui_app/`, `hosts/` | `31-compute:03-gpu-timing`, `19-present:03-hosts-keep-time` | |
| `31-compute:06-compute-streams` | `gpu/`, `renderers/` | `31-compute:02-adopt-a-device`, `28-embed:02-shared-textures` | |
| `31-compute:08-adopted-loss` | `gpu/`, `core/zui_app/` | `31-compute:02-adopt-a-device`, `19-present:04-loss-and-resize` | |
| `28-embed:03-across-processes` | `gpu/`, `renderers/` | `28-embed:02-shared-textures`, `18-gpu:06-vulkan` | |
| `23-accessibility:01-semantics` | `core/src/`, `core/zui_widgets/`, `core/zui_widgets_data/` | `20-input:02-core-modules-adopt` | |
| `29-agents:02-attach-and-outline` | `core/zui_agent/`, `core/zui_app/`, `agent/` | `29-agents:01-agents-in-spec`, `20-input:02-core-modules-adopt` | |
| `29-agents:03-changes-and-problems` | `core/zui_agent/` | `29-agents:02-attach-and-outline` | |
| `29-agents:04-time` | `core/zui_agent/`, `core/zui_app/` | `29-agents:02-attach-and-outline`, `19-present:02-the-app-loop` | |
| `29-agents:05-every-input` | `core/zui_agent/`, `hosts/` | `29-agents:04-time`, `20-input:04-hosts-adopt` | |
| `29-agents:06-scripts` | `core/zui_agent/`, `agent/` | `29-agents:03-changes-and-problems`, `29-agents:05-every-input` | |
| `29-agents:07-explanations` | `core/src/`, `core/zui_agent/` | `29-agents:03-changes-and-problems` | |
| `29-agents:08-probes` | `core/zui_agent/`, `core/zui_app/`, `apps/tour/` | `29-agents:02-attach-and-outline` | |
| `29-agents:09-audit` | `agent/`, `apps/test_card/` | `29-agents:06-scripts` | |
| `29-agents:10-mcp-and-skill` | `agent/`, `examples/template/` | `29-agents:06-scripts` | |
| `29-agents:12-time-travel` | `core/zui_agent/`, `agent/` | `29-agents:06-scripts` | |
| `21-windowing:01-window-operations` | `core/src/`, `hosts/native/` | `20-input:04-hosts-adopt` | |
| `21-windowing:02-popup-surfaces` | `core/src/`, `hosts/native/` | `21-windowing:01-window-operations`, `19-present:03-hosts-keep-time` | |
| `21-windowing:03-touch-and-pen` | `hosts/native/` | `20-input:04-hosts-adopt` | |
| `21-windowing:09-games-input` | `core/src/`, `hosts/` | `20-input:04-hosts-adopt` | |
| `33-adaptive:02-device-facts` | `core/src/`, `hosts/` | `33-adaptive:01-adaptive-in-spec`, `20-input:04-hosts-adopt` | |
| `33-adaptive:03-steady-place` | `core/src/`, `core/zui_widgets/`, `core/zui_widgets_data/`, `core/zui_testing/` | `33-adaptive:01-adaptive-in-spec`, `20-input:02-core-modules-adopt` | |
| `33-adaptive:04-kept-panes` | `core/src/`, `core/zui_adaptive/` | `33-adaptive:01-adaptive-in-spec` | |
| `33-adaptive:05-shell` | `core/zui_adaptive/`, `core/build.zig`, `build.zig` | `33-adaptive:02-device-facts`, `33-adaptive:03-steady-place`, `33-adaptive:04-kept-panes` | |
| `33-adaptive:06-device-lab` | `core/zui_testing/`, `core/zui_design/`, `apps/review/` | `33-adaptive:05-shell` | |
| `33-adaptive:07-quality-bar` | `apps/tour/` | `33-adaptive:06-device-lab` | |
| `33-adaptive:08-adaptive-components` | `core/zui_widgets/`, `core/zui_widgets_data/`, `core/zui_widgets_views/` | `33-adaptive:07-quality-bar`, `16-defects:42-dialog-sheet-by-width` | |
| `33-adaptive:09-steady-route` | `core/src/`, `core/zui_adaptive/`, `core/zui_widgets/` | `33-adaptive:07-quality-bar`, `21-windowing:09-games-input` | |
| `33-adaptive:10-page-strategies` | `core/zui_adaptive/`, `apps/tour/` | `33-adaptive:07-quality-bar` | |
| `33-adaptive:11-short-windows` | `core/zui_adaptive/`, `core/zui_widgets/`, `apps/tour/` | `33-adaptive:08-adaptive-components`, `33-adaptive:10-page-strategies` | |
| `33-adaptive:12-wide-windows` | `core/zui_adaptive/`, `apps/tour/` | `33-adaptive:08-adaptive-components`, `33-adaptive:10-page-strategies` | |
| `33-adaptive:13-open-beside` | `core/zui_adaptive/`, `apps/tour/` | `33-adaptive:12-wide-windows` | |
| `33-adaptive:14-folds` | `core/zui_adaptive/`, `hosts/web/` | `33-adaptive:08-adaptive-components` | |
| `33-adaptive:15-tour-everywhere` | `apps/tour/`, `examples/template/`, `docs/` | `33-adaptive:09-steady-route`, `33-adaptive:11-short-windows`, `33-adaptive:13-open-beside`, `33-adaptive:14-folds` | |
| `12-font-system:03-runs-and-atlas` | `core/src/`, `text/`, `draw/` | `12-font-system:01-contract`, `12-font-system:02-own-face`, `17-draw:05-renderers-on-draw` | |
| `12-font-system:04-shaping` | `text/` | `12-font-system:03-runs-and-atlas` | |
| `12-font-system:05-bidirectional-and-complex` | `text/` | `12-font-system:04-shaping` | |
| `12-font-system:06-system-font-fallback` | `text/`, `hosts/` | `12-font-system:03-runs-and-atlas` | |
| `27-locale:05-every-script` | `apps/tour/`, `core/zui_locale/` | `27-locale:04-pseudo-locale`, `12-font-system:05-bidirectional-and-complex`, `12-font-system:06-system-font-fallback` | |
| `11-polish:06-text-editing` | `core/src/`, `core/zui_widgets/`, `hosts/` | `11-polish:111-field-selection`, `12-font-system:03-runs-and-atlas` | waiting on `12-font-system:03-runs-and-atlas` |
| `11-polish:31-rich-text-reordering` | `core/zui_widgets/` | `11-polish:28-containers-and-navigation`, `11-polish:06-text-editing`, `12-font-system:03-runs-and-atlas` | waiting on `12-font-system:03-runs-and-atlas`, `11-polish:06-text-editing` |
| `30-assist:02-grants` | `core/zui_assist/`, `core/src/` | `30-assist:01-assist-in-spec`, `29-agents:03-changes-and-problems`, `20-input:02-core-modules-adopt` | |
| `30-assist:03-a-person-first` | `core/zui_assist/`, `core/src/` | `30-assist:02-grants` | |
| `30-assist:04-plans` | `core/zui_assist/` | `30-assist:03-a-person-first`, `29-agents:06-scripts` | |
| `30-assist:06-retention` | `core/zui_assist/`, `core/src/services.zig`, `hosts/` | `30-assist:05-journal` | |
| `30-assist:07-history` | `core/zui_assist/` | `30-assist:06-retention` | |
| `30-assist:09-actions` | `core/zui_assist/` | `30-assist:04-plans`, `30-assist:08-models`, `29-agents:08-probes` | |
| `30-assist:10-users-own-agent` | `core/zui_assist/`, `agent/` | `30-assist:04-plans`, `29-agents:10-mcp-and-skill` | |
| `30-assist:11-sample` | `examples/samples/` | `30-assist:07-history`, `30-assist:09-actions`, `30-assist:10-users-own-agent`, `11-polish:10-samples` | |
| `17-draw:07-vocabulary` | `core/src/`, `draw/`, `gpu/` | `17-draw:06-effects`, `18-gpu:08-retire-sokol`, `17-draw:08-stacking-contexts`, `17-draw:15-outline-icons` | |
| `11-polish:50-decorated-designs` | `core/src/`, `draw/`, `themes/`, `text/fonts/` | `11-polish:49-more-designs-from-tokens`, `17-draw:07-vocabulary` | |
| `21-windowing:04-wayland-wire` | `hosts/native/linux/` | `17-draw:03-cpu-reference`, `19-present:03-hosts-keep-time`, `18-gpu:06-vulkan` | |
| `28-embed:04-compositor-layers` | `hosts/`, `gpu/` | `28-embed:01-embedding-in-spec`, `21-windowing:02-popup-surfaces`, `21-windowing:04-wayland-wire`, `18-gpu:03-direct3d` | |
| `31-compute:09-sample` | `examples/samples/` | `31-compute:04-frame-budget`, `31-compute:05-record-into`, `31-compute:06-compute-streams`, `31-compute:07-threads`, `31-compute:08-adopted-loss`, `11-polish:10-samples` | |
| `28-embed:05-minimap-sample` | `examples/samples/` | `28-embed:03-across-processes`, `28-embed:04-compositor-layers`, `11-polish:10-samples` | |
| `21-windowing:05-x11-wire` | `hosts/native/linux/` | `21-windowing:04-wayland-wire` | |
| `21-windowing:06-link-nothing` | `hosts/native/build.zig`, `gpu/` | `21-windowing:05-x11-wire`, `18-gpu:04-opengl`, `18-gpu:06-vulkan` | |
| `21-windowing:07-terminal-cells` | `renderers/terminal/`, `text/` | `19-present:06-units-for-cells`, `12-font-system:04-shaping`, `16-defects:04-terminal-host` | |
| `21-windowing:08-data-transfer` | `core/src/`, `hosts/` | `20-input:03-frame-requests` | |
| `22-web:01-one-run-path` | `hosts/web/`, `examples/template/` | `18-gpu:05-webgl2`, `20-input:04-hosts-adopt` | |
| `22-web:02-single-threaded` | `hosts/web/` | `22-web:01-one-run-path` | |
| `22-web:03-text-and-keys` | `hosts/web/` | `22-web:01-one-run-path` | |
| `29-agents:11-the-web` | `core/zui_agent/`, `hosts/web/` | `29-agents:06-scripts`, `22-web:01-one-run-path` | |
| `23-accessibility:02-linux` | `hosts/native/linux/` | `23-accessibility:01-semantics` | |
| `23-accessibility:03-web` | `hosts/web/` | `23-accessibility:01-semantics`, `22-web:01-one-run-path` | |
| `23-accessibility:04-windows` | `hosts/native/windows/` | `23-accessibility:01-semantics` | |
| `22-web:04-location-and-documents` | `hosts/web/`, `core/src/` | `22-web:01-one-run-path`, `23-accessibility:03-web` | |
| `24-mobile:01-android` | `hosts/` | `18-gpu:06-vulkan`, `19-present:04-loss-and-resize`, `21-windowing:03-touch-and-pen` | |
| `25-audio:01-audio` | `SPEC.md`, a package the item names | `15-charter:01-scope-in-spec` | |
| `14-macos:05-metal` | `gpu/metal/` | `18-gpu:02-shaders`, `14-macos:01-macos-host` | waiting on `14-macos:01-macos-host`, set aside |
| `24-mobile:02-ios` | `hosts/` | `14-macos:05-metal`, `21-windowing:03-touch-and-pen` | waiting on `14-macos:05-metal` |
| `34-consumers:02-first-installs` | `plugins/zui/`, `examples/template/` | `34-consumers:01-scaffold-and-skills` | no release tagged yet, at the owner's choice: the installs are tried against `main` |
| `34-consumers:03-evals` | `plugins/zui/`, `examples/template/` | `34-consumers:02-first-installs` | waiting on `34-consumers:02-first-installs` |
| `34-consumers:04-guides-on-web` | `hosts/web/`, `.github/workflows/` | | |
| `34-consumers:06-more-parts` | `examples/template/`, `scaffold/`, `plugins/zui/` | `34-consumers:03-evals` | waiting on `34-consumers:03-evals` |
| `34-consumers:05-directories` | `plugins/zui/` | `34-consumers:03-evals` | waiting on `34-consumers:03-evals` |
| `34-consumers:07-later-skills` | `plugins/zui/`, `examples/template/` | | `zui-fast` can start; the rest waits on `33-adaptive:07-quality-bar` and stage 30 |

The queue is in the platform plan's waves
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.1), as
`15-charter:02-enter-the-roadmap` ordered it, with the audit's §8
applied to stage 11's rows, D-16 under *Made* in
`docs/roadmap/decisions.md`. On 2026-11-29 the owner had the queue
audited and reordered within what each row waits for, "The queue,
audited" under *Made*:

- **What is small and waits for nothing, first:** stage 11's open row,
  `26-profile:02-collector`, whose last check is the tour's run, and
  `27-locale:04-pseudo-locale`, which needs only the catalogs.
- **Appearance from factors and bases,** added on 2026-12-03 at the
  owner's request, as far forward as its rows can stand:
  `11-polish:64-appearance-in-spec` to `11-polish:75-pinned-colors` wait
  only on one another, so they come ahead of wave 1, behind the two rows
  that wait on CI. `11-polish:65-factors-and-presets` and
  `11-polish:66-colors-from-bases` follow the spec side by side, and
  each later row follows one or both.
- **Wave 1, the oracle:** `17-draw:05-renderers-on-draw`, then
  `11-polish:41-pixel-hashes` and `11-polish:43-test-card-review`,
  redone on the reference, so that wave 2's backends are written under
  them. `11-polish:44-test-card-on-the-web` is retired into
  `18-gpu:05-webgl2`. `17-draw:10-vector-research` follows
  `17-draw:05-renderers-on-draw` at once, so that what paths need of a
  backend is known before the backends are written, and
  `17-draw:08-stacking-contexts` comes between them, where the owner
  placed it on choosing contexts, since the research and
  `17-draw:09-color-filter` build on its rule.
- **`26-profile`'s analyzer and viewer** after wave 1, so wave 2's
  backends are measured with them; its startup, scripted and guided runs
  after the present and input contracts they need.
- **Wave 2, the GPU,** in the order that leaves the least to do twice:
  the present contract and `28-embed`'s beside the GPU contract; the
  shaders; Direct3D and OpenGL; `17-draw:06-effects` on those two, so
  that an effect is written once, on backends that stay; WebGL 2;
  `18-gpu:08-retire-sokol` as soon as the three backends allow, with
  `11-polish:10-samples` and `11-polish:12-developer-experience-audit`
  behind it, so that a sample names the renderers and hosts that will
  remain; and the application loop. The drawing added on 2026-11-29,
  `17-draw:09-color-filter` and the paths of `17-draw:11-paths-in-spec`
  to `17-draw:16-anchored-shapes` (15 and 16 added by
  `17-draw:10-vector-research`), comes after sokol has left, so that no
  renderer about to leave is taught it.
- **`31-compute`,** added on 2026-12-01 at the owner's request:
  `31-compute:01-in-spec` ahead of `18-gpu:03-direct3d`, so the Direct3D
  12 and Vulkan backends are written to adopt a program's device and to
  wait only on their own work from the start; its device, timing,
  drawing into the program's frame and threads after `18-gpu:06-vulkan`,
  where the device it adopts first exists on both APIs; its budget,
  streams and loss after the hosts keep time, `28-embed`'s shared
  textures and loss and resize; its sample beside `28-embed`'s.
- **Wave 3, time,** but for the rows nothing waits on,
  `18-gpu:07-webgpu`, `19-present:05-damage` and
  `28-embed:03-across-processes`, which follow wave 4's `20-input`,
  since half the queue waits on the second breaking change.
- **Wave 4, the second breaking change:** `20-input`, with
  `20-input:05-system-settings` after the hosts adopt it; then the rows
  held back from wave 3, and `23-accessibility:01-semantics`, brought
  forward from wave 6, since `29-agents` and `30-assist` read and act by
  semantics.
- **`32-stats`,** added on 2026-12-05 at the owner's request, as one
  block between `26-profile`'s scripted and guided runs and the rows
  held back from wave 3, where it splits no group: after
  `20-input:02-core-modules-adopt`, which its key combination waits for,
  and beside the profiler, whose clock it shares.
- **`33-adaptive`,** added on 2026-12-07 at the owner's request: its
  spec ahead of `20-input:02-core-modules-adopt`, whose last slices take
  what it adds to the record; `21-windowing:10-fullscreen` as soon as
  the hosts adopt the new input; the rest as one block after touch, pen
  and game input, which it adapts to, and ahead of wave 5.
  `16-defects:42-dialog-sheet-by-width` waits for nothing.
- **The tour's controls, reviewed,** added on 2026-12-14 at the owner's
  request: `16-defects:80-slider-track-and-ticks` to
  `16-defects:85-steady-snapping` and `11-polish:77-alignment-pass` to
  `11-polish:90-motion-feel` ahead of `17-draw:06-effects`, behind the
  rows that wait on CI, Windows or the owner, since they wait for
  nothing but one another and the owner is reviewing the tour's look
  now; the defects first, which the alignment pass would otherwise
  measure around. `11-polish:88-daylight-by-place` waited on open
  decision 6, made on 2026-12-18. The maps, `11-polish:91-static-maps`
  and `11-polish:92-interactive-maps`, follow
  `17-draw:14-views-on-paths`, whose paths they draw with, and waited on
  open decision 5, made on 2026-12-18.
- **The tour, reviewed again,** added on 2026-12-23 at the owner's
  request: `16-defects:98-steady-corners` to
  `16-defects:113-blank-window-at-launch` and
  `11-polish:105-photos-fill-row` to `11-polish:111-field-selection`,
  behind `34-consumers:09-guides-gaps` and ahead of the rows that wait
  on open decisions 7 to 10, since they wait for little but one another.
  What changes many screens comes first: steady corners, first frames
  and scrollbars, so that a look the owner approves after them holds.
  Then, as one block, `35-inspector`, which helps with every item after
  it, and the research of `36-selection` and `37-key-bindings`, whose
  building items take their places when the owner has chosen.
- **`29-agents`,** added on 2026-11-29 at the owner's request, after the
  second breaking change, which changes the record it drives, and ahead
  of what remains, since an agent that sees and drives an application
  checks every item after it; `29-agents:11-the-web` after the web
  host's one way to run.
- **The rest of wave 4,** `21-windowing`'s operations, popups, touch,
  pen and game input; then **wave 5, text,** after which
  `27-locale:05-every-script`, `11-polish:06-text-editing` and
  `11-polish:31-rich-text-reordering` follow.
- **`30-assist`,** added with `29-agents`, after text: a feature for an
  application's users, behind what every application needs first.
- **Wave 6, the wire and the reach:** `17-draw:07-vocabulary` and
  `11-polish:50-decorated-designs`, `28-embed`'s layers beside the
  windowing they build on, the web, accessibility's bridges, mobile and
  audio, ending with the two rows that wait on macOS hardware.

A row whose prerequisites come earlier in the queue has an empty status;
a row the plan holds says `waiting on` the item it waits for, and the
item that finishes the last of them clears it. Items of one wave that do
not depend on one another may be worked in parallel. Each new group's
file gives every item its Grounding, Plan and Done when from the audit,
whose line numbers are as of `dbdf313` and are confirmed when the item
is taken.

macOS is set aside in
[`docs/roadmap/14-macos/`](docs/roadmap/14-macos/README.md), and none of
it is built until the owner chooses to take up macOS, but for
`14-macos:05-metal`, whose shaders CI compiles from `18-gpu:02-shaders`
on; its row, and `24-mobile:02-ios`'s, wait at the end of the queue.
Until then, a progress report leaves them out.

Statuses: `next` (the first open row), `in progress` (a slice has
landed), `waiting on <what>` (blocked by something the next session
cannot do: a decision, CI, a push), or empty (not started). A finished
item's row is removed, its own **Status** says it is done, and it moves
to `docs/progress/` as CLAUDE.md says. An item whose remaining work is
waiting on CI or a person counts as done for the rows that wait for it,
as long as what they need from it has landed.

Things to know:

- **Judge each item against its parent commit,** in benchmarking mode:
  `zig build bench-compare -- HEAD --require-quiet` compares the working
  tree with the last commit. A base from before `4294abe`
  (`01-measure:07-shuffled-scenarios`) is compared one whole run at a
  time, and one from before `c24f34b`
  (`01-measure:09-layout-as-random-factor`) in a single code layout,
  which where the code lands can move by several percent, so older bases
  such as `a6d8e34` are history, not a judge.
- **Measure one thing at a time.** Compile nothing while a measurement
  runs. `bench-compare` writes its progress to stderr, which `zig build`
  drops once the step succeeds; the report says which mode ran. The
  noise bands live in `.zig-cache/bench-compare/noise-floor.json`, keyed
  by the machine's fingerprint; `--calibrate` again after changing the
  setup.
- **The spec is written before the code.** Every item implements
  sections of SPEC.md that exist, or, as the first item of each of the
  platform plan's groups does, writes them first; an item that finds the
  spec wrong changes it in the same commit, with the reason.
- **The code has the spec's shape where the feature exists.** What is
  still missing is listed in ARCHITECTURE.md §7 with the item that adds
  it. With `TaskPool` deleted, outside data reaches a frame only through
  sources: `zui_async`'s (`02-frame-record:12-zui-async`) or the
  application's own (`02-frame-record:11-sources-in-core`).
- **A core change reaches every renderer and host at once.** Every
  package names `core/` by path, and `zig build test-all` tests them all
  with the change; the sokol renderer's tour, run from `hosts/native/`,
  checks the idle budget with `--measure-idle` and the trace with
  `-Dzui-tracy=true`, and the web host's checks, run from `hosts/web/`,
  draw and run the tour in a browser.
- **`bench --check-targets` checks §20.2's budgets,** including
  declaration for the box tree, judged in benchmarking mode (Turbo Boost
  off, the `performance` governor), the mode `bench-compare` measures
  in. Times vary by machine; instruction counts (`zig build counts`,
  `01-measure:03-instruction-counts-in-ci`) do not, and CI fails on more
  than 2% growth over the parent commit; the simulated misses beside
  them (`01-measure:10-simulated-misses`) show direction and never fail.
  They need Valgrind, so on Windows take them in a Linux container.

## How stages ship

- **Measure first.** Stage 1 gave every later change an instruction
  count no machine can move. Its times did not hold: unpinned, judged by
  a hand-set 2%, and in one code layout, they could not tell a change of
  a few percent from where the code landed. `01-measure:05-pinned-runs`
  to `01-measure:10-simulated-misses` made them trustworthy before the
  audit's work was judged by them.
- **Fix the foundation before building on it.** When an item's counts or
  budgets fail because of the code under it rather than its own, that
  code is profiled and fixed first, as items of their own.
  `08-effects:01-gradients-shadows-glow` is why the audit's findings
  went ahead of stage 8.
- **Two breaking changes, each made once.** Stage 2 changed the shape of
  `Context`, the frame record, input and outside data together, and
  stage 3 added the contracts on top, before any native host or wire
  format could freeze the old shapes. Every backend, `zui_testing` and
  `core/bench/` were updated in the same week, and the notes said what
  to change. The second is stage 20: the record, the events, the
  requests, the semantics and the wire change once, designed whole in
  `20-input:01-contract`, and nothing changes them piecemeal before it.
- **Bridge, then replace.** Every stage leaves every target running;
  what it replaces stays until its replacement passes the same checks,
  and then leaves in the same item with its build steps, CI legs and
  documents.
- **Prove each contract twice.** An adapter proved it in stage 3; a
  native host proved it again in stage 4, because a contract with one
  implementation is not yet a contract. The GPU contract is proved by
  the CPU reference and one real backend before the others are written,
  and the present contract by two hosts.
- **After stage 3, new commands never break renderers.** Optional
  commands are lowered by the core for renderers that do not declare
  them, which is why effects can come in stage 8.
- **A module before core.** A feature that can be built on the public
  API is; the core gains only what a module proves it cannot do without.
- **Items may land early** once their prerequisites have.
  `06-text-and-layout:01-single-line-fast-path` and
  `06-text-and-layout:02-whole-string-cache`, for example, need only
  stage 1.
- **A speedup ships with its measurement,** and one that is not measured
  does not ship.
