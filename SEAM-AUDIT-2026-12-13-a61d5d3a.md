# Seam Audit

| | |
|---|---|
| Commit | `a61d5d3a25bc9e8b439aea407288fe1ce58b937e` (`main`) |
| Working tree | clean |
| Date | 2026-12-13 |
| Scope | the whole repository: twins across packages, the GPU backends, the native hosts, the widget modules, the build files, the benchmarks and the test suites |
| Ran | the seam scanner (1073 files, 16,399 functions, 423 skipped as generated or not parsed); seven readers, one per set of twins, each reading every twin in full and checking drift with `git log -S`; the bugs below confirmed by reading again. No build, test or measurement was run |

## Summary

zui's layering holds: the contracts in `core/`, the drawing stage in
`draw/`, the backends behind `zui_gpu`, rules every native host shares
in `hosts/native/shared/`. Where it leaks is between siblings of one
layer: five GPU backends, two Linux hosts and a Windows one, three
widget modules, four apps and some twenty build files each carry their
own copy of a rule. Some copies have already drifted, and two of those
drifts are bugs:

- **The Windows file watch reports names that are not UTF-8**, which
  `zui.FileChange` forbids. The Linux host was fixed in `8fbb0efb`, and
  the fix never reached Windows (finding 2).
- **The GPU backends enforce different contracts.** OpenGL and the
  recording backend index their tables on create with no capacity check,
  which is undefined behaviour in ReleaseFast. Only Direct3D 12 and
  Vulkan check that a pipeline draws into a target of its own format,
  and only the recording backend checks the fence rules `contract.zig`
  states (finding 1).

The rest cost reading and invite the next drift: three copies of the
focus-ring rule, two of the virtual-row window, a test-card build module
re-made in five packages after `draw/` began exporting it, four app
font-system adapters (two of them missing a compile-error case), two
Callgrind gates that promise CI the same 2% rule, and two readers of
`/sys` that disagree on a machine's cores and caches.

The queue already holds four findings of this kind:
`16-defects:57-chamfer-inset-copy`, `16-defects:58-shared-message`,
`16-defects:59-shared-card-drawing` and
`16-defects:60-shared-counting-allocator`. The Linux hosts' duplicated
window bookkeeping is in `21-windowing:05-x11-wire`'s *Done when*. This
audit leaves those to their items.

## Map

**Modules.** `core/` (`zui` and the `zui_*` modules, in a graph
`core/module_graph.zig` checks), `draw/` (the scene builder and CPU
reference), `gpu/` (`zui_gpu`: contract, recording backend, conformance)
and `gpu/{gl,vulkan,direct3d,webgl}/`,
`renderers/{cpu,gpu,webgl,terminal}/`,
`hosts/native/{linux,windows,shared}/`, `hosts/web/`, `text/`,
`themes/`, the apps (`apps/{tour,review,test_card,profile}/`), and
`examples/`. Every package names `core/` by path.

**Main flows and how often they run.**

```text
OS event -> host translate (per event) -> Inbox (copy, lock) -> zuiPoll drains into the record (per frame)
record -> declare (per element: widget helpers, decorationOf, focusShown) -> endFrame -> commands (per frame)
commands -> zui_draw scene builder (per command) -> zui_gpu backend execute (per pass, per draw: contract checks) -> present
host wait: FrameDue.of + frame_pacing.decide + pollWantedAt, each locking every window's frame_lock (per turn of the wait)
file watch: OS change (occasional) -> changeOf / joinedIfItCanBeNamed -> FileChange -> sink
```

The GPU contract checks run per draw and per pass, and the widget
helpers per element. Both run every frame. The bench, counts, machine,
build and test code runs once per run. Frequencies are read from the
code. No benchmark covers the GPU backends' execute path or the widget
modules.

**State ownership.** Each GPU backend owns its resource tables
(`textures`, `buffers`, `pipelines`, `swapchains`, `fences`), sized by
its own copy of `reserveTable`. `zui_gpu.Gpu` owns handle allocation
once (`HandleSet`, `gpu/src/gpu.zig:163-221`). Each Linux host owns its
windows, and a window's `frame_lock` guards its frame answers, which
`linux/frame_pacing.zig` judges. On Windows, `ChromeSnapshot` sits
behind an SRW lock because the UI and window threads both touch it.

**Edges not resolved.** Code compiled only for another target was read,
not compiled: `hosts/native/windows/`, `gpu/direct3d/`, and the Windows
and macOS paths of `core/bench/machine.zig`. The scanner skipped 423
files, generated ones among them (`themes/src/colors_recorded.zig`,
shaders). Comptime-generic dispatch (`anytype` renderers, hosts and
texts) was followed by name, not by a language server.

## Findings

### 1. Five GPU backends check the contract five ways

- **Where:** `expectRunning`, `countStaged`/`stage`, the
  `*At`/`textureSlot` lookups, `targetOf`, `expectRange`, `expectRegion`
  and `violation` in `gpu/direct3d/src/direct3d12.zig:1235-1312`,
  `gpu/vulkan/src/vulkan.zig:1933-2005`,
  `gpu/gl/src/open_gl.zig:941-1047`, `gpu/webgl/src/web_gl2.zig:542-624`
  and `gpu/src/recording.zig:372-516`. The pass and draw caps are at
  d3d12:1004, vk:1598, gl:794, webgl:468 and rec:332. Write bounds are
  at d3d12:711, vk:1128, gl:582, webgl:271 and rec:283. `reserveTable`
  is at d3d12:345, vk:699, gl:251, webgl:137 and rec:124, all five
  identical. The test helpers `materialPipeline`, `rectangle`,
  `writeInstances`, `Tables` and `Uniforms` are in
  `gpu/{direct3d,vulkan,gl}/src/tests.zig` (around 274-369).
  `expectNoValidationErrors` is in `gpu/direct3d/src/tests.zig:42`,
  `gpu/vulkan/src/tests.zig:41` and
  `gpu/direct3d/src/conformance.zig:98`.
- **Today (observed):** each backend validates every call itself.
- **Differences:**
  - The pipeline's `target_format` against its target's format is
    checked only by Direct3D 12 (`direct3d12.zig:1061`) and Vulkan
    (`vulkan.zig:1663`). OpenGL predates the check (`f6ea5b11`), and the
    recording backend stores the format (`recording.zig:243`) but never
    compares it. **Drift.** The owner decided on 2026-12-13 that it is a
    contract rule.
  - The fence rules (`gpu/src/contract.zig:247-250`: a value waited for
    is signalled by no pass of the same execute, and each value is more
    than the last) are checked only by the recording backend
    (`recording.zig:337,341`). **Drift from the stated contract.** The
    owner decided on 2026-12-13 that every backend with fences checks
    them. WebGL 2 refusing every fence is **required**: it has no
    `zui_sharing`.
  - A handle past capacity on create: Direct3D 12, Vulkan and WebGL 2
    raise a `violation`. OpenGL's `zuiCreateBuffer` (`open_gl.zig:564`)
    and the recording backend's creates
    (`recording.zig:187,237,249,273,299`) index the table directly,
    while OpenGL's own texture create goes through `textureSlot`.
    **Drift, and a bug:** a safety panic in safe builds, undefined
    behaviour in ReleaseFast (observed).
  - A destroy after device loss returns early in OpenGL and the
    recording backend, while the other three clear the slot first.
    **Unknown, harmless** (inferred): `expectRunning` runs before the
    "made twice" check.
  - The order of the checks, the self-sampling identity (pointer, name
    or index), and OpenGL making its context current in `expectRunning`
    are **required** mechanism.
- **Cost:** a contract rule changed in one backend is silently accepted
  by the others. Of the two real drifts, one is undefined behaviour in a
  release build. `Gpu.execute` (`gpu.zig:431-438`) and each backend both
  count draws per pass, which costs O(passes) per frame.
- **Change:** one policy with separate adapters. Add
  `gpu/src/validation.zig`, exported from `zui_gpu`: pure checks on
  plain data (range and use, region and byte count, write bounds, the
  execute's capacities, draw bindings, target format, fence order). Each
  returns a reason that a backend turns into its `violation`. Add a
  `Table(Entry)` with `reserve`, `slot` and `at`, and the "past
  capacity" and "not made" messages, replacing the five `reserveTable`
  copies and every direct index. Move the test helpers into a test-only
  support file `zui_gpu` exports.
- **Must not change:** the backends' panics in safe builds and their
  messages, apart from the new rules. No added work per draw: the
  helpers are `inline` or comptime-generic.
- **Verify:** `zig build test` in `gpu/` (no GPU), `gpu/gl/` (EGL,
  llvmpipe) and `gpu/vulkan/` (lavapipe or a device). `zig build check`
  in `gpu/direct3d/`, then its `test` on Windows. `gpu/webgl/`'s `test`,
  then `hosts/web`'s `test-gpu` with Node and Chromium.

### 2. The Windows file watch reports names that are not UTF-8

- **Where:** `hosts/native/windows/file_watch.zig:147` `changeOf`, and
  `hosts/native/linux/file_watch.zig:266` `joinedIfItCanBeNamed`. The
  contract is in `core/src/host.zig:92-93` (`FileChange.path`: "in
  UTF-8").
- **Today (observed):** Windows converts with
  `std.unicode.wtf16LeToWtf8`, which passes a lone surrogate through as
  WTF-8 bytes. Linux returns `.rescan` for a name that is not UTF-8.
- **Differences:**
  - Not UTF-8 means `.rescan`: **drift**. Commit `8fbb0efb` changed only
    the Linux file.
  - inotify watches per directory, against a recursive
    `ReadDirectoryChangesW` on a thread: **required**.
  - `\` turned into `/` on Windows: **required**.
  - The capacity, 4, is the same in both.
- **Cost:** an application decoding `pathBytes()` as UTF-8 meets invalid
  bytes on Windows alone.
- **Change:** one policy with separate adapters. Add
  `hosts/native/shared/watched_name.zig`: given a directory and a name
  as bytes, it returns the joined path or `.rescan` when the name is not
  UTF-8 or does not fit. Windows converts strictly, and a failure
  becomes `.rescan`.
- **Must not change:** separators, the path capacity, and the kinds
  reported.
- **Verify:** `zig build test` in `hosts/native/`. The shared file is
  tested on every OS from `zui_host.zig`'s `test` block. The Windows
  adapter runs on Windows.

### 3. The widget modules re-make the same rules

- **Where (observed by the widgets reader):**
  - `decorationOf`, `focusShown` and `singleLine`:
    `core/zui_widgets/zui_widgets.zig:6905/6896/6888`,
    `core/zui_widgets_data/zui_widgets_data.zig:2056/2065/2069` and
    `core/zui_widgets_views/zui_widgets_views.zig:1212/1221/1225`.
  - `faded`: `zui_widgets.zig:1940` and `zui_widgets_data.zig:2930`.
  - The virtual-row window (`Rounding`, `rowsBefore`, `heightOf`,
    `spacer`): data:2942-2952 and 2075, views:1456-1466 and 1250.
  - `actionSteps`: data:2024 and views:1113.
  - `keyboard_scroll_step = 40`: `zui_widgets.zig:1933` and
    `zui_widgets_views.zig:1719`.
  - The roving choice: `tabs` (4517), `radioGroup` (4798) and
    `segmented` (4877).
  - The overlay scrim and `entrance`/`animate`:
    `zui_widgets.zig:5883-5903,6835,6861` and
    `zui_widgets_data.zig:978-1000,2040,2048`.
  - The list-source adapters: data:2992-3013 and views:1470-1491.
- **Today:** the bodies are identical, apart from the style type the
  data and views modules see from outside.
- **Differences:**
  - The `TextStyle` against `Ui.TextStyle` parameter: **required**.
  - The `DataOf`/`ViewsOf` error prefixes: **chosen**, pinned in
    `core/build.zig:160,164`.
  - `tabs` takes Home/End, while `segmented` and `radioGroup` do not:
    **unknown**. The owner decided on 2026-12-13 to keep the behaviour
    as a named parameter.
  - The palette enters without the dialog's scale: **unknown**. Same
    decision.
  - Page sizes (`page_share` 0.9, `view - line_height`,
    `rows(view) - 1`): the table's row snap is **required**; the rest
    are left as they are.
  - `isListOfRows` does not check the element type where `isListOfLines`
    does: **unknown**, but it is caught later by `checkRows`.
- **Cost:** the focus ring, the culling of virtual rows, the
  accessibility adjust steps and the keyboard step are one visual or
  behavioural policy each, and the copies can disagree. No test presses
  the arrows or Home/End on `tabs` or `segmented`
  (`core/zui_widgets/tests.zig:742-744` only declares them).
- **Change:** merge them. `zui_widgets` exports the helpers (the module
  graph already lets data and views import it,
  `core/build.zig:359-360`), plus `visibleRows`, `actionSteps`,
  `keyboard_scroll_step`, `page_share`, `entrance`, a `scrim`, a private
  `rovingChoice` with `home_end` as a parameter, and a comptime
  `ItemSource`. `of` stays apart.
- **Must not change:** every pixel and every key's effect. No added work
  per element: the helpers are value builders.
- **Verify:** `zig build test-unit-2` in `core/`, and
  `test-compile-errors` for the adapters' messages. Approved
  permutations are compared by the review (`apps/review`'s `check`).

### 4. Build files copy core's options and draw's test-card modules

- **Where:**
  - `CoreOptions` is in 21 `build.zig` files (for example
    `apps/tour/build.zig:127`, `renderers/gpu/build.zig:126` and
    `hosts/web/build.zig:435`). `coreModule` is in 10, and
    `linkThroughLlvmOnLinux` in 9.
  - `draw/build.zig:97` exports `test_card_headless` and
    `zui_card_check`, and `renderers/cpu/build.zig:100` uses them. The
    same module is re-made in `renderers/gpu/build.zig:77`,
    `hosts/web/build.zig:244` and
    `gpu/{direct3d:61,gl:74,vulkan:75}/build.zig`.
  - The approved-images embed is written six times: `draw:256`,
    `renderers/cpu:77`, `renderers/gpu:90` and `gpu/*`.
- **Differences:**
  - 19 of the 21 `CoreOptions` bodies are byte-identical. `hosts/native`
    names its method `dependencyArguments` (**unknown**, cosmetic).
  - The template's shorter `zui-debug` text is **chosen**: the template
    is copied into users' apps.
  - The test-card module: **drift**. `d3d3ef89` moved the CPU renderer
    onto draw's export and left the other five.
- **Cost:** a sixth core option missed in one package splits `zui`
  ("file exists in modules 'zui' and 'zui0'"), and a new import in
  `apps/test_card/src/headless.zig` breaks five builds.
- **Change:** draw also exports `test_card_approved_images`, and the
  five packages take both modules from `b.dependency("zui_draw", …)`. As
  the owner decided on 2026-12-13, a `pub` helper in `core/build.zig`
  (`CoreOptions`, `coreModule`, `linkThroughLlvmOnLinux`) is piloted in
  one package and checked with an empty cache, then spread. The template
  keeps its own copy.
- **Must not change:** one `zui` module per build, and lazy fetching
  (`zig build --help --global-cache-dir <empty>` fetches nothing).
- **Verify:** `zig build check-all` and `test-all` from the root, the
  empty-cache check, and `renderers/cpu`'s and `gpu/gl`'s `conformance`
  with a display.

### 5. Four copies of the app font-system adapter, two missing a case

- **Where:** `apps/review/src/text.zig`, `apps/test_card/src/text.zig`,
  `apps/profile/src/text.zig`, and `checkFontSystem` in
  `apps/tour/src/shared.zig:249`. The compile-error cases are in
  `apps/*/tests/compile_errors/text_*.zig`.
- **Differences:**
  - The app's name in each message: **chosen**, since each app's
    `compile_error_cases` pins it.
  - `text_without_fingerprint` exists only for the tour and the test
    card, although review and profile check `zuiFingerprint` too.
    **Drift:** that message is untested in two apps.
- **Change:** one `Text` generic over the font system, the renderer and
  the app's name, in `zui_app`, as the owner decided on 2026-12-13. Its
  messages are pinned once under `core/`, and each app keeps a one-line
  alias. The apps' `text_*` cases go.
- **Must not change:** what an app accepts as its `Text`.
- **Verify:** `zig build test-compile-errors` in `core/`, and
  `zig build test` in each app.

### 6. Two Callgrind gates and two timing loops for one benchmark policy

- **Where:**
  - `core/bench/counts.zig` and `draw/bench/counts.zig`:
    `countUnderCallgrind` (89/62), `writeJson` (219/188, identical),
    `compare`, `summaryLine`, `cache_geometry` and `growth_tolerance`.
  - Two p95s: `draw/bench/bench.zig:68` takes `times[n*95/100]`, and
    core uses `statistics.percentile` (`core/bench/statistics.zig:121`).
  - `pinAndRaisePriority` and the `--core` text: copied from
    `core/bench/bench.zig:566-571,903-909` into
    `draw/bench/bench.zig:117-146`.
  - `report.zig`'s `counter_suffixes` against `counters.Event.label()`.
  - Two CI jobs copied (`.github/workflows/ci.yml:158-199` and
    `205-247`).
- **Differences:**
  - The phases and scenarios: **required**. Draw times the scene builder
    alone.
  - `can_fail_compare` against `gated`: a rename in `605f3365`.
  - The p95 definition and the missing two-cluster warning in draw:
    **unknown**. The owner decided on 2026-12-13 to use core's
    statistics.
  - Each tool's warm-up: **chosen**, documented in each usage header.
- **Cost:** CI promises one rule ("fails on more than 2% growth") from
  two copies. Two numbers called "p95" are computed two ways.
- **Change:** one policy with separate adapters. Add
  `core/bench/callgrind_counts.zig` as a module beside
  `zui_bench_statistics` and `zui_bench_machine`, holding the constants,
  `Events`, `countUnderCallgrind`, `Count`, `summaryLine`, `compare`, a
  flat-JSON writer and a `main` generic over the scenarios and phases.
  Each package keeps only its `runCounted`. Draw takes `Spread` from
  `zui_bench_statistics`, and `pinAndRaisePriority` moves to
  `core/bench/machine.zig`. `counter_suffixes` is derived from
  `counters.Event`.
- **Must not change:** the JSON keys of each package (`compare` and CI
  read them), and the 2% tolerance.
- **Verify:** `zig build counts -- --compare <file>` in `core/` and
  `draw/` (x86_64 Linux with Valgrind, available here).
  `zig build bench` in both, and `check-bench-tools`.

### 7. Two readers of /sys disagree on the same machine

- **Where:**
  - `core/bench/machine.zig`: `linuxPresentCpus` (310),
    `linuxPhysicalCores`, `readLinuxCaches`, `x86BrandString` and
    `cpuid`.
  - `core/zui_profile/machine.zig`: `presentCpus` (around 190),
    `readCaches`, `cacheBytes` and `readProcessorBrand`.
- **Differences (observed):**
  - Present CPUs: `last - first + 1` against `last -| first + 1`. Bench
    panics in safe builds on a range like `5-3`. **Drift.**
  - Physical cores: bench counts distinct sibling lists and gives up on
    any failed read. Profile counts first siblings, skips failures and
    caps at 1024. **Unknown.**
  - Caches: bench reads only a `K` suffix and stops at the first missing
    index, its L1 is any non-instruction cache, and its L3 is level 3
    only. Profile reads `K`/`M`, continues past a missing index,
    requires `Data` for L1, and takes the highest level for L3.
    **Unknown.**
  - Units (KiB against bytes) and allocation (arena against fixed
    `Text(n)`): **required** by each output.
  - The governor: bench reads the pinned core's. **Chosen.**
- **Cost:** a bench result and a profile trace of one machine report
  different cores and caches.
- **Change:** pure parsers taking strings (`parsePresentCpus`,
  `parseCacheSize`, `isFirstSibling`, the cache-level choice, the brand
  from CPUID) owned by `zui_profile`, with profile's answers, as the
  owner decided on 2026-12-13. Bench calls them, keeps its own I/O and
  units, and keeps the pinned core's governor.
- **Verify:** new unit tests of the parsers under
  `zig build test-unit-2` in `core/`, and `zig build bench` and
  `check-bench-tools`.

### 8. The Linux hosts write the same wait loop twice

- **Where:** `pacingFacts`, `takesFrame`, `openWindowFacts`,
  `soonestRefreshAfter`, `awaitsPollAtOnce`, `zuiFrameClock` and
  `zuiWait` in `hosts/native/linux/wayland_host.zig` (374, 384, 843,
  872, 246, 974, 852) and `hosts/native/linux/x11_host.zig` (198, 208,
  733, 761, 173, 1014, 742). `reportVisibility` is at W:1026, X:1046 and
  `hosts/native/windows/host.zig:1283`.
- **Differences:**
  - The extra deadlines (Wayland's client key repeat and data device,
    X11's clipboard, drop and IBus held keys): **required**.
  - `display_error` against `connection_lost`: **unknown**, naming.
  - The "seen" test in `reportVisibility`: **required**, since each OS
    reports it its own way.
  - On closing the focused window, X11 resets `keyboard.compose`, while
    Wayland relies on `wl_keyboard.leave`. **Unknown**, possible drift
    (both resets arrived in `a3b3a2ad`).
- **Cost:** `36a1e0d3` ("Decide when a Linux wait ends in one place")
  moved the rules, but the loop around them is still written twice. Each
  turn of the wait builds the pacing facts three times, each time
  locking every window's `frame_lock` (inferred).
- **Change:**
  `frame_pacing.waitStep(now, facts, frame_due, other_deadline)` in
  `hosts/native/linux/frame_pacing.zig`, with the facts built once per
  turn. Visibility counting goes in
  `hosts/native/shared/application_visibility.zig`, the host passing its
  predicate. A conformance test on each Linux backend: closing the
  focused window mid-compose leaves no compose state.
- **Must not change:** when a wait ends, and 0% CPU at idle.
- **Verify:** `zig build test` in `hosts/native/` (the pure rules need
  no display, the conformance suites need Wayland and an X server),
  `zig build smoke` there, and the idle CPU of the tour.

### 9. The chrome snapshot's policy is written for each OS

- **Where:** `ChromeSnapshot` (`publish`, `kindAt`,
  `windowManagerKindAt`) in `hosts/native/linux/chrome.zig:6-61` and
  `hosts/native/windows/chrome.zig:6-59`, and the filtering at
  `hosts/native/windows/host.zig:583-585`.
- **Differences:**
  - The lock (SRW on Windows), the coordinate type (i32 against f32) and
    the double-click handling on Linux: **required**.
  - The capacity of 256 with drops counted, the last region on top, and
    a resize kind that a non-resizable window ignores: the same policy.
- **Change:** `hosts/native/shared/chrome_regions.zig`, generic over the
  coordinate type. Each host keeps its own lock and rounding.
- **Verify:** `zig build test` in `hosts/native/`, and the Windows test
  on Windows.

### 10. Conformance harnesses repeat their helpers

- **Where:**
  - `typedText`, `reportedEnvironment`, `titleBarRegions`,
    `systemMaterialOf`, `secondsWaitedFor` and `instantBefore` in
    `hosts/native/linux/conformance.zig` (164, 1990, 2004, 2577, 801,
    991\) and `x11_conformance.zig` (147, 1341, 1349, 2645, 410, 406),
    with two of them also in `windows/conformance.zig`.
  - GPU test windows: `gpu/gl/src/conformance.zig:50-239` and
    `gpu/vulkan/src/conformance.zig:121-320` (Wayland and X11, identical
    but for Vulkan's `if (is_windows) unreachable`), and
    `gpu/direct3d/src/conformance.zig:15-85` and
    `gpu/vulkan/src/conformance.zig:57-120` (Win32).
  - `renderers/cpu/src/linux_test_windows.zig:87-133` re-declares the
    Wayland bindings of `renderers/cpu/src/wayland.zig` in the same
    package.
- **Differences:**
  - Direct3D 12 skipping itself off Windows and its `surface()`:
    **chosen**.
  - `postTo` enters events through each backend's own entry points:
    **required**, left apart.
- **Change:**
  - The host helpers become methods of `PolledRecord`, or functions
    generic over the host, in `core/zui_testing/harness.zig`.
  - The GPU test windows move to a test-only module in `gpu/`, as the
    owner decided on 2026-12-13, so `zui_testing` stays free of platform
    libraries.
  - The CPU renderer's test window imports `wayland.zig`'s bindings.
- **Verify:** `zig build test` in `core/` for the harness, and
  `conformance` in `hosts/native/`, `gpu/gl/`, `gpu/vulkan/` and
  `renderers/cpu/` (with a display, and with `ZUI_HOST_BACKEND=x11`).
  `gpu/direct3d/`'s on Windows.

### 11. Test helpers copied between test files

- **Where:**
  - `nodeOf`, `textCommand`, `rectangleColorAt`,
    `rectangles`/`rectanglesOf`, `waitFor` and `mouse` in
    `core/zui_widgets/{containers,feedback,inputs,overlays}_tests.zig`,
    `core/zui_widgets_data/tests.zig`,
    `core/zui_widgets_views/tests.zig` and
    `core/zui_appearance/tests.zig`.
  - `auditGlance`/`auditGlanceIn`, in seven copies.
  - `fixed` in
    `core/src/tests/{layers,chrome,drag_drop,exit_animations,gestures,wrapping,mirroring}.zig`.
  - `at_wait_ns` and `other_thread_wake_ns` in
    `core/zui_testing/host_conformance.zig:93-94` and
    `loop_conformance.zig:10-11`, and two poll-blocked checks in
    `loop_conformance.zig:300-315,461-467`.
- **Differences:**
  - `rectangles` compares with `color.eql`, `rectanglesOf` with
    `std.meta.eql`: **unknown**.
  - The views copy of `auditGlance` prints `permutation.preview` and
    `finding.element`, and the other six print neither: **drift**.
  - `fixed` returns `zui.Layout` in five files and `zui.Sizing2` in two.
- **Change:**
  - The frame queries go to `zui_testing`, as `Driver` methods or a
    `frame_queries.zig`.
  - `auditGlance` has no legal shared home: `zui_testing` imports only
    `zui` (`core/build.zig:346`). So its seven copies stay, all printing
    what views prints.
  - `fixed` and `fixedColumn` go to `core/src/tests/support.zig`.
  - The two conformance constants are shared, and the poll check becomes
    one function.
- **Verify:** `zig build test-unit-1` and `test-unit-2` in `core/`.

### 12. Small copies

- **Tour clock.** `Clock.of` is copied into
  `apps/tour/src/screens/schedule.zig:231-253` from
  `dashboard.zig:235-256`, which five other screens already import.
  Delete the copy. Verify with `zig build test` in `apps/tour/`.
- **Freestanding test runners.** Nine `freestanding_test_runner.zig`
  files are compile-only stubs, so they are left apart (see *Leave
  alone*).

## Leave alone

- **The CPU renderer's Wayland, X11 and shm bindings against the native
  host's.** The renderer opens the client libraries at run time
  (`f6f7421a`, `renderers/cpu/README.md:105`), while the host links
  them. `zui_host` depends on `zui_gpu_renderer`, which depends on
  `zui_cpu_renderer`, so the renderer cannot import the host. Their
  private event queue, pixel format and descriptor handover differ by
  need.
- **`keys.zig` on Linux and Windows.** Different tables for different
  key codes.
- **`picture_producer.zig` in three backends.** API mechanism, already
  held to one rule by `expectProducerConforms`.
- **`lose` and `validationErrorCount`** in each backend. These are
  mechanism.
- **Each GPU backend's `build.zig` differences** (libc, which OS
  compiles the conformance tests).
- **The bodies of `host_conformance.zig` and `loop_conformance.zig`.**
  Three contracts. The 45 "renamed twins" are intended parallels that
  already share their pacing rules.
- **`golden.zig` and `layers.zig`.** The repeats are the
  `support.Harness` boilerplate that `Harness.init(*self)` requires.
- **`apps/tour/src/kit.zig` and `examples/template/src/kit.zig`.** Not
  twins.
- **`approve_snapshots.zig` in review and the test card.** They write
  different things.
- **The nine freestanding test runners.** Compile-only stubs. Sharing
  them saves little, and truetype's `fuzz` is required.
- **The Linux hosts' composition, environment and `zuiApply` code.**
  Thin over `Inbox`, `TextSession` and `ReportedEnvironment`, which are
  already shared. Rebuilding `TextSession.of` every frame (up to 1 KiB)
  is small. Skip it only if a profile shows a cost.
- **Wayland and Windows frame holding.** One rule over two mechanisms,
  which already share `refresh_timing`.
- **The four queued items** (`16-defects:57` to `:60`) and
  `21-windowing:05-x11-wire`'s window bookkeeping.

## Questions

All settled with the owner on 2026-12-13:

| Question | Decision |
|---|---|
| Which GPU rules every backend enforces | the target format and the fence rules (not fences on WebGL 2) |
| Sharing build helpers from `core/build.zig` | pilot in one package, then spread; the template keeps its copy |
| Behaviour when the widget code is shared | none changes: Home/End and the entry scale become named parameters |
| Bench p95 and the /sys readers | shared, with `statistics.percentile` and zui_profile's reading |
| The GPU test windows' home | a test-only module in `gpu/` |
| The apps' `Text` adapter | merged into `zui_app` |

Left open, for the tests to decide: whether Wayland keeps compose state
after closing the focused window (finding 8). The test is written first;
the host is fixed only if it fails.
