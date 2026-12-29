# Progress

What is finished. When an item is done or retired, its row moves here
from its group's *Items* table in `docs/roadmap/<group>/README.md`, and
its file moves from `docs/roadmap/<group>/` to `docs/progress/<group>/`
unchanged, but for a closing **Changes** section when what was built
differs from its plan. A group whose last item closes moves its
`README.md` here too. What remains is in
[`ROADMAP.md`](../../ROADMAP.md). The letter IDs items once had, and
labels later renamed, are in [`former-ids.md`](former-ids.md).

## 01-measure: Measure

Done: [the group](01-measure/README.md).

| Item | Status |
|---|---|
| [`01-measure:01-bench-compare`](01-measure/01-bench-compare.md) `zig build bench-compare -- <ref>` | done |
| [`01-measure:02-startup-benchmarks`](01-measure/02-startup-benchmarks.md) Startup benchmarks | done |
| [`01-measure:03-instruction-counts-in-ci`](01-measure/03-instruction-counts-in-ci.md) Instruction counts in CI | done |
| [`01-measure:04-tracer-contract`](01-measure/04-tracer-contract.md) The tracer contract | done |
| [`01-measure:05-pinned-runs`](01-measure/05-pinned-runs.md) Pinned runs, with the machine's state recorded | done |
| [`01-measure:06-confidence-intervals`](01-measure/06-confidence-intervals.md) Confidence intervals and a measured noise floor | done |
| [`01-measure:07-shuffled-scenarios`](01-measure/07-shuffled-scenarios.md) Each scenario on its own, in a shuffled order | done |
| [`01-measure:08-hardware-counters`](01-measure/08-hardware-counters.md) Hardware counters per phase | done |
| [`01-measure:09-layout-as-random-factor`](01-measure/09-layout-as-random-factor.md) Code and memory layout as a random factor | done |
| [`01-measure:10-simulated-misses`](01-measure/10-simulated-misses.md) Simulated cache and branch misses in `counts` | done |
| [`01-measure:11-across-systems-and-hardware`](01-measure/11-across-systems-and-hardware.md) Measuring across operating systems and hardware | done |

## 02-frame-record: The frame record

Done: [the group](02-frame-record/README.md).

| Item | Status |
|---|---|
| [`02-frame-record:01-async-audit`](02-frame-record/01-async-audit.md) The async and parallel audit | done |
| [`02-frame-record:02-completions-at-begin-frame`](02-frame-record/02-completions-at-begin-frame.md) Task completions at `beginFrame` | done |
| [`02-frame-record:03-context-config`](02-frame-record/03-context-config.md) `Context(config)` and the text contract | done |
| [`02-frame-record:04-record-parameters`](02-frame-record/04-record-parameters.md) The frame record's parameters: time, scale and zoom | done |
| [`02-frame-record:05-input-event-log`](02-frame-record/05-input-event-log.md) Input as an ordered event log | done |
| [`02-frame-record:06-end-frame-always-returns`](02-frame-record/06-end-frame-always-returns.md) `endFrame` always returns a frame | done |
| [`02-frame-record:07-delete-task-pool`](02-frame-record/07-delete-task-pool.md) Delete `TaskPool` | done |
| [`02-frame-record:08-next-frame`](02-frame-record/08-next-frame.md) `nextFrame()` | done |
| [`02-frame-record:09-letter-spacing`](02-frame-record/09-letter-spacing.md) Letter spacing, through a measurement key | done |
| [`02-frame-record:10-environment-and-host-requests`](02-frame-record/10-environment-and-host-requests.md) The environment and host requests | done |
| [`02-frame-record:11-sources-in-core`](02-frame-record/11-sources-in-core.md) Sources in the core | done |
| [`02-frame-record:12-zui-async`](02-frame-record/12-zui-async.md) `zui_async` | done |
| [`02-frame-record:13-backends-on-stage-2-api`](02-frame-record/13-backends-on-stage-2-api.md) The backends on the stage-2 API | done |

## 03-contracts: The contracts

Done: [the group](03-contracts/README.md).

| Item | Status |
|---|---|
| [`03-contracts:01-renderer-contract`](03-contracts/01-renderer-contract.md) The renderer contract and the generated commands | done |
| [`03-contracts:02-host-contract`](03-contracts/02-host-contract.md) The host contract | done |
| [`03-contracts:03-conformance-suites`](03-contracts/03-conformance-suites.md) Conformance suites | done |
| [`03-contracts:04-features`](03-contracts/04-features.md) `Features` | done |
| [`03-contracts:05-zui-app`](03-contracts/05-zui-app.md) `zui_app` | done |
| [`03-contracts:06-raylib-adapter-host`](03-contracts/06-raylib-adapter-host.md) The raylib adapter host | done |

## 04-native-host: A native host

Done: [the group](04-native-host/README.md).

| Item | Status |
|---|---|
| [`04-native-host:01-windows-host`](04-native-host/01-windows-host.md) The Windows host | done |
| [`04-native-host:02-system-material`](04-native-host/02-system-material.md) The desktop showing through the window | done |
| [`04-native-host:03-app-text-contract`](04-native-host/03-app-text-contract.md) `zui_app` with a separate text contract | done |

## 05-wire: The wire

Done: [the group](05-wire/README.md).

| Item | Status |
|---|---|
| [`05-wire:01-relay`](05-wire/01-relay.md) Relay | done |
| [`05-wire:02-zui-wire`](05-wire/02-zui-wire.md) `zui_wire` | done |
| [`05-wire:03-replay-in-testing`](05-wire/03-replay-in-testing.md) Replay in `zui_testing` | done |
| [`05-wire:04-rendering-elsewhere`](05-wire/04-rendering-elsewhere.md) Rendering somewhere else | done |
| [`05-wire:05-watching-files`](05-wire/05-watching-files.md) Watching files | done |
| [`05-wire:06-wire-payload-types`](05-wire/06-wire-payload-types.md) The wire's renderer declares its context's payload types | done |

## 06-text-and-layout: Text and layout

Done: [the group](06-text-and-layout/README.md).

| Item | Status |
|---|---|
| [`06-text-and-layout:01-single-line-fast-path`](06-text-and-layout/01-single-line-fast-path.md) The single-line fast path | done |
| [`06-text-and-layout:02-whole-string-cache`](06-text-and-layout/02-whole-string-cache.md) The whole-string cache | done |
| [`06-text-and-layout:03-static-styles`](06-text-and-layout/03-static-styles.md) Static styles | done |
| [`06-text-and-layout:04-box-tree-layout-budget`](06-text-and-layout/04-box-tree-layout-budget.md) The box tree's layout and emission within budget | done |
| [`06-text-and-layout:05-box-tree-declaration-budget`](06-text-and-layout/05-box-tree-declaration-budget.md) The box tree's declaration within budget | done |
| [`06-text-and-layout:06-line-break-segmentation`](06-text-and-layout/06-line-break-segmentation.md) Line-break segmentation | done |
| [`06-text-and-layout:07-grow-basis`](06-text-and-layout/07-grow-basis.md) A grow basis | done |
| [`06-text-and-layout:08-aspect-ratio-and-natural-sizes`](06-text-and-layout/08-aspect-ratio-and-natural-sizes.md) Aspect ratio and natural sizes | done |
| [`06-text-and-layout:09-dividers-and-decorated-images`](06-text-and-layout/09-dividers-and-decorated-images.md) Dividers and decorated images | done |
| [`06-text-and-layout:10-floating-options`](06-text-and-layout/10-floating-options.md) Floating options | done |
| [`06-text-and-layout:11-right-to-left`](06-text-and-layout/11-right-to-left.md) Right-to-left layout | done |
| [`06-text-and-layout:12-wrap`](06-text-and-layout/12-wrap.md) Wrap | done |
| [`06-text-and-layout:13-image-tint-and-corners`](06-text-and-layout/13-image-tint-and-corners.md) The backends draw images' tint and corner radius | done |
| [`06-text-and-layout:14-layer-sort`](06-text-and-layout/14-layer-sort.md) The layer sort | done |
| [`06-text-and-layout:15-id-rect-table`](06-text-and-layout/15-id-rect-table.md) A narrow id → rect table | done |
| [`06-text-and-layout:16-one-hit-test-per-press`](06-text-and-layout/16-one-hit-test-per-press.md) One hit test per press | done |
| [`06-text-and-layout:17-wrapped-lines-cached`](06-text-and-layout/17-wrapped-lines-cached.md) Wrapped lines kept with the string cache | done |
| [`06-text-and-layout:18-string-cache-keys-apart`](06-text-and-layout/18-string-cache-keys-apart.md) The string cache's keys apart from its values | done |
| [`06-text-and-layout:19-flat-child-lists`](06-text-and-layout/19-flat-child-lists.md) Flat child lists | retired |
| [`06-text-and-layout:20-text-commands-point-at-style`](06-text-and-layout/20-text-commands-point-at-style.md) Text commands that point at their style | retired |

## 07-gestures: Gestures

Done: [the group](07-gestures/README.md).

| Item | Status |
|---|---|
| [`07-gestures:01-gesture-arbitration`](07-gestures/01-gesture-arbitration.md) Gestures: arbitration, intents, momentum, custom recognizers | done |
| [`07-gestures:02-drag-and-drop`](07-gestures/02-drag-and-drop.md) Drag and drop between elements | done |

## 08-effects: Effects

Done: [the group](08-effects/README.md).

| Item | Status |
|---|---|
| [`08-effects:01-gradients-shadows-glow`](08-effects/01-gradients-shadows-glow.md) Gradients, shadows and glow | done |
| [`08-effects:02-backdrop-blur`](08-effects/02-backdrop-blur.md) Backdrop blur | done |
| [`08-effects:03-corners-of-undrawn-decoration`](08-effects/03-corners-of-undrawn-decoration.md) Effects in the corners of a decoration that draws nothing | done |
| [`08-effects:04-transforms`](08-effects/04-transforms.md) Transforms | done |
| [`08-effects:05-materials`](08-effects/05-materials.md) Materials | done |
| [`08-effects:06-hdr-and-wide-gamut`](08-effects/06-hdr-and-wide-gamut.md) HDR and wide gamut | done |

## 09-seeing-the-ui: Seeing the UI

Done: [the group](09-seeing-the-ui/README.md).

| Item | Status |
|---|---|
| [`09-seeing-the-ui:01-zui-debug`](09-seeing-the-ui/01-zui-debug.md) `zui_debug` | done |
| [`09-seeing-the-ui:02-semantics-and-accessibility`](09-seeing-the-ui/02-semantics-and-accessibility.md) Semantics and accessibility actions | done |
| [`09-seeing-the-ui:03-safety-sweeps`](09-seeing-the-ui/03-safety-sweeps.md) Safety sweeps | done |
| [`09-seeing-the-ui:04-demo-in-browser`](09-seeing-the-ui/04-demo-in-browser.md) The demo in a browser | done |

## 10-reach: Reach

Done: [the group](10-reach/README.md).

| Item | Status |
|---|---|
| [`10-reach:01-linux-host`](10-reach/01-linux-host.md) Linux | done |
| [`10-reach:02-web-host`](10-reach/02-web-host.md) Web | done |
| [`10-reach:03-services`](10-reach/03-services.md) Services | done |
| [`10-reach:04-window-decorations`](10-reach/04-window-decorations.md) Window decorations | done |
| [`10-reach:05-many-windows`](10-reach/05-many-windows.md) Many windows | done |
| [`10-reach:06-platform-owned-loop`](10-reach/06-platform-owned-loop.md) Hosts whose platform owns the loop | done |
| [`10-reach:07-x11-ibus`](10-reach/07-x11-ibus.md) The input method on X11 over IBus's D-Bus protocol | done |
| [`10-reach:08-ring-edges-agree`](10-reach/08-ring-edges-agree.md) WebGL and sokol agree on a ring's inner edge | done |
| [`10-reach:09-turned-edges-agree`](10-reach/09-turned-edges-agree.md) WebGL and sokol agree on a turned box's edges | done |
| [`10-reach:10-light-lab-on-llvmpipe`](10-reach/10-light-lab-on-llvmpipe.md) Break It's line blocks within llvmpipe's tolerance | done |
| [`10-reach:11-terminate-while-hidden`](10-reach/11-terminate-while-hidden.md) A Linux window on a hidden workspace ends on SIGTERM | done |

## 11-polish: Polish

In progress: [the group](../roadmap/11-polish/README.md).

| Item | Status |
|---|---|
| [`11-polish:01-zui-motion`](11-polish/01-zui-motion.md) `zui_motion` | done |
| [`11-polish:02-exit-animations`](11-polish/02-exit-animations.md) Exit animations | done |
| [`11-polish:03-zui-color`](11-polish/03-zui-color.md) `zui_color` | done |
| [`11-polish:04-skin-contract`](11-polish/04-skin-contract.md) The skin contract | done |
| [`11-polish:05-default-skin`](11-polish/05-default-skin.md) The default skin | retired: merged into `11-polish:19-default-design` |
| [`11-polish:07-zui-icons`](11-polish/07-zui-icons.md) `zui_icons` | done |
| [`11-polish:08-zui-themes`](11-polish/08-zui-themes.md) `zui_themes` | done |
| [`11-polish:09-template-project`](11-polish/09-template-project.md) The template project | done |
| [`11-polish:10-samples`](11-polish/10-samples.md) Samples | done: a settings screen in two designs, a live feed, an inspector in a second window, and an app drawn in another process, each with headless tests |
| [`11-polish:11-profiling-guide`](11-polish/11-profiling-guide.md) A profiling guide | done |
| [`11-polish:13-design-vocabulary`](11-polish/13-design-vocabulary.md) The design vocabulary and the appearance contract | done |
| [`11-polish:14-zui-design`](11-polish/14-zui-design.md) `zui_design`: tokens from seeds and preferences | done |
| [`11-polish:15-type-scale`](11-polish/15-type-scale.md) The type scale | done |
| [`11-polish:16-corner-shapes`](11-polish/16-corner-shapes.md) Corner shapes | done |
| [`11-polish:17-nested-corners`](11-polish/17-nested-corners.md) Nested corners | done |
| [`11-polish:18-system-accent`](11-polish/18-system-accent.md) The system's accent color | done |
| [`11-polish:19-default-design`](11-polish/19-default-design.md) The default design | done |
| [`11-polish:20-appearance-audit`](11-polish/20-appearance-audit.md) The appearance audit | done |
| [`11-polish:21-permutations`](11-polish/21-permutations.md) Every permutation of a component | done |
| [`11-polish:22-appearance-review`](11-polish/22-appearance-review.md) The appearance review | done |
| [`11-polish:23-design-workbench`](11-polish/23-design-workbench.md) The design workbench | done |
| [`11-polish:24-the-tour`](11-polish/24-the-tour.md) The tour, redone | done |
| [`11-polish:25-focus-ring-on-fills`](11-polish/25-focus-ring-on-fills.md) A focus ring that shows on a filled control | done |
| [`11-polish:26-small-targets`](11-polish/26-small-targets.md) Targets of at least 24 units in the tour | done |
| [`11-polish:27-essential-inputs`](11-polish/27-essential-inputs.md) Essential inputs | done |
| [`11-polish:28-containers-and-navigation`](11-polish/28-containers-and-navigation.md) Containers and navigation | done |
| [`11-polish:29-overlays`](11-polish/29-overlays.md) Overlays | done |
| [`11-polish:30-feedback-and-media`](11-polish/30-feedback-and-media.md) Feedback and media | done |
| [`11-polish:32-zui-widgets-data`](11-polish/32-zui-widgets-data.md) `zui_widgets_data` | done |
| [`11-polish:33-pickers`](11-polish/33-pickers.md) Pickers | done |
| [`11-polish:34-zui-widgets-views`](11-polish/34-zui-widgets-views.md) `zui_widgets_views` | done |
| [`11-polish:35-italics`](11-polish/35-italics.md) Italics | done |
| [`11-polish:36-motion-in-core`](11-polish/36-motion-in-core.md) Motion in the core | done |
| [`11-polish:37-tour-preferences-menu`](11-polish/37-tour-preferences-menu.md) The tour's preferences in a menu on the top bar | done |
| [`11-polish:38-test-card`](11-polish/38-test-card.md) The test card | done |
| [`11-polish:39-frame-snapshots`](11-polish/39-frame-snapshots.md) Frame snapshots | done |
| [`11-polish:40-terminal-snapshots`](11-polish/40-terminal-snapshots.md) Terminal snapshots | done |
| [`11-polish:41-pixel-hashes`](11-polish/41-pixel-hashes.md) The test card's pixels against the reference | done: `test-card -- --check` compares every scene with the CPU reference's, offscreen at four scales and in the window, in CI too, writing the drawn, approved and diff images on a mismatch |
| [`11-polish:42-scripted-input`](11-polish/42-scripted-input.md) Scripted input on the test card | done |
| [`11-polish:43-test-card-review`](11-polish/43-test-card-review.md) The test card's review mode | done: `test-card -- --review` in `hosts/native/` shows each scene the reference draws differently from its approved files, and a key approves it, writing that scene's files alone |
| [`11-polish:44-test-card-on-the-web`](11-polish/44-test-card-on-the-web.md) The test card in the web checks | retired: folded into `18-gpu:05-webgl2` |
| [`11-polish:45-focus-ring-done-right`](11-polish/45-focus-ring-done-right.md) A focus ring that sits evenly, above its neighbours, only for navigation without a pointer | done |
| [`11-polish:46-dropdown-above-its-overlay`](11-polish/46-dropdown-above-its-overlay.md) A dropdown's list above the overlay it opens in | done |
| [`11-polish:47-design-switcher`](11-polish/47-design-switcher.md) The tour switches between designs | done: every screen in every design, audited in pixels and cells, and dumped in cells |
| [`11-polish:48-designs-for-kinds-of-application`](11-polish/48-designs-for-kinds-of-application.md) Six designs from tokens | done: six designs, each in the tour and clean in the review, with the Table, Link and NumberStepper fixed |
| [`11-polish:49-more-designs-from-tokens`](11-polish/49-more-designs-from-tokens.md) More designs from tokens | done: nine designs, none moved to `11-polish:50-decorated-designs` |
| [`11-polish:51-follow-the-system`](11-polish/51-follow-the-system.md) Every preference can follow the system | done |
| [`11-polish:52-port-model`](11-polish/52-port-model.md) The port the tour simulates | done |
| [`11-polish:53-readouts`](11-polish/53-readouts.md) Readouts that keep their width, and the status bar | done |
| [`11-polish:54-tour-shell`](11-polish/54-tour-shell.md) Berthline's shell and its settings | done |
| [`11-polish:55-schedule-and-harbour`](11-polish/55-schedule-and-harbour.md) The schedule and the harbour map on the port | done |
| [`11-polish:56-captain-portal`](11-polish/56-captain-portal.md) The captain portal | done |
| [`11-polish:57-operations-pages`](11-polish/57-operations-pages.md) Dashboard, vessels, manifests, inspections and cargo flow | done |
| [`11-polish:58-telemetry`](11-polish/58-telemetry.md) Telemetry and the grid's balance | done |
| [`11-polish:59-incidents-and-stress`](11-polish/59-incidents-and-stress.md) Incidents, stress scenarios and the watch window | done |
| [`11-polish:60-rules-that-spread`](11-polish/60-rules-that-spread.md) Port rules that spread, the handbook, About zui and the easter egg | done |
| [`11-polish:61-tour-host-services`](11-polish/61-tour-host-services.md) Copy, Export and Import through the host | done |
| [`11-polish:62-port-model-gaps`](11-polish/62-port-model-gaps.md) Damage claims, reefer set points and the yard's flows in the port model | done |
| [`11-polish:63-color-adjustments-and-high-contrast`](11-polish/63-color-adjustments-and-high-contrast.md) Color adjustments and high contrast, named as choices | done |
| [`11-polish:64-appearance-in-spec`](11-polish/64-appearance-in-spec.md) Appearance from factors and bases, in the spec | done |
| [`11-polish:65-factors-and-presets`](11-polish/65-factors-and-presets.md) Factors, and designs and densities as names for them | done |
| [`11-polish:66-colors-from-bases`](11-polish/66-colors-from-bases.md) Every color computed from its bases | done |
| [`11-polish:67-appearance-settings`](11-polish/67-appearance-settings.md) Appearance settings an application composes | done |
| [`11-polish:68-tour-on-settings`](11-polish/68-tour-on-settings.md) The tour's settings on `zui_appearance` | done |
| [`11-polish:69-border-width`](11-polish/69-border-width.md) Border width as a factor | done |
| [`11-polish:70-contrast-dial`](11-polish/70-contrast-dial.md) Contrast as a dial | done |
| [`11-polish:71-page-color`](11-polish/71-page-color.md) A page color the user chooses | done |
| [`11-polish:72-surface-kinds`](11-polish/72-surface-kinds.md) Surfaces by depth, tint, strength and material | done |
| [`11-polish:73-translucent-surfaces`](11-polish/73-translucent-surfaces.md) Translucent and blurred surfaces, and their dial | done: Fluent's chrome and overlays at an alpha of 0.9 and a blur of 30, text solved over black and white, every recorded role unchanged at a transparency of 0, `counts` +0.00%; accepted by the owner in the review and in the tour |
| [`11-polish:74-automatic-colors`](11-polish/74-automatic-colors.md) A whole design from an accent alone | done: the neutral optional, the status chroma following the accent's between 0.10 and 0.16, chroma by lightness and even depth steps; 100 resolves of the default +0.4%; the seven quiet designs' status colors approved by the owner |
| [`11-polish:75-pinned-colors`](11-polish/75-pinned-colors.md) A design's own color for a role | done |
| [`11-polish:78-balanced-padding`](11-polish/78-balanced-padding.md) A container's padding is balanced on its two axes | done: a part that pads both axes pads the larger at most twice the smaller, at every spacing and text scale; the group box's body and the command palette's headings brought within it; accepted by the owner |
| [`11-polish:79-steady-dropdown-width`](11-polish/79-steady-dropdown-width.md) A dropdown is as wide as its widest option | done: the field prefers its widest option (`Sizing.fitPreferring`) and shrinks with the room, its label an `.ellipsis` text; `counts` within 2% (at most +1.59%); accepted by the owner |
| [`11-polish:81-choice-by-count`](11-polish/81-choice-by-count.md) A choice of few options is a segmented control | done: `choice` and `choiceIndex` draw segments for four options or fewer that fit, the limit the owner kept, and a dropdown otherwise |
| [`11-polish:84-month-and-year`](11-polish/84-month-and-year.md) A calendar reaches a far month in a few clicks | done: the heading's month and year open a grid of months and a paged grid of years, typed digits go to a year; thirty years away in five actions by pointer and by keyboard |
| [`11-polish:86-calendar-jumps`](11-polish/86-calendar-jumps.md) A calendar jumps to today, the selection and a range's ends | done: a row of buttons under the heading, each shown only when its target exists and is out of view; accepted by the owner |
| [`11-polish:89-time-entry`](11-polish/89-time-entry.md) More ways to enter a time | done: `TimePickerOptions.mode`, typed, steps or drum columns with a 12-hour column, each taking every other's keys; accepted by the owner |
| [`11-polish:90-motion-feel`](11-polish/90-motion-feel.md) An application's motion has a feel and a pace the user chooses | done: a motion style (none, smooth, bouncy), a pace target and degrees of reduced motion, every motion's time from them; accepted by the owner in the tour |
| [`11-polish:93-toast-stack`](11-polish/93-toast-stack.md) Stacked toasts share one width and spread out on hover | done |
| [`11-polish:94-toggles-at-the-end`](11-polish/94-toggles-at-the-end.md) A toggle sits at the end of its line | done |
| [`11-polish:98-placeholder-until-typed`](11-polish/98-placeholder-until-typed.md) A placeholder stays until something is typed | done |
| [`11-polish:99-audit-over-streams`](11-polish/99-audit-over-streams.md) The audit measures text over a stream or an image | done: `stands_for` on streams, images and materials; the audit measures text over them against both colors and lists what it could not measure |
| [`11-polish:102-overlay-motion-origin`](11-polish/102-overlay-motion-origin.md) An overlay grows from the corner it is anchored to | done |
| [`11-polish:103-overlay-fallback-placement`](11-polish/103-overlay-fallback-placement.md) An overlay that does not fit moves until it does | done |
| [`11-polish:77-alignment-pass`](11-polish/77-alignment-pass.md) Every part aligned at every setting | done: the audit finds nothing in any component or tour screen; a tour frame takes 8% to 33% more instructions, which `11-polish:112-padded-text` would cut; accepted by the owner |
| [`11-polish:82-sibling-input-sizes`](11-polish/82-sibling-input-sizes.md) Controls side by side share a width, and keep it | done: accepted by the owner in the tour |
| [`11-polish:95-shared-column-track`](11-polish/95-shared-column-track.md) Controls share a column's width in the frame they appear | done: `ui.shareWidth`; no slowdown without a track; accepted by the owner |
| [`11-polish:80-dropdown-window`](11-polish/80-dropdown-window.md) A dropdown whose field is a window onto its options | done: `.window`, a sliding column in three treatments, `drum` the default; accepted by the owner |
| [`11-polish:83-date-range-shapes`](11-polish/83-date-range-shapes.md) A chosen range of dates is one seamless shape | done: one band a row, a short fade across rows, the end a click moves dimmed on hover; accepted by the owner |
| [`11-polish:85-today-marker`](11-polish/85-today-marker.md) Today is marked so it reads as today | done: a fill inside a ring, with a tooltip; accepted by the owner, but for its number's place, `16-defects:115-today-number-centering` |
| [`11-polish:87-clock-face`](11-polish/87-clock-face.md) A clock shows the time chosen, by day or night | done: twelve ticks over a band, moving hands and phase icons; accepted by the owner |
| [`11-polish:96-icon-font-everywhere`](11-polish/96-icon-font-everywhere.md) Every app draws its icons | done: every app loads the icon font and `Diagnostics.missing_icons` is 0; accepted by the owner |
| [`11-polish:97-hit-area-apart`](11-polish/97-hit-area-apart.md) A control's hit area grows without its look | done: `hit_size` grows a region without its look; `init` 1.2% slower, kept; accepted by the owner |
| [`11-polish:112-padded-text`](11-polish/112-padded-text.md) A label centered by its ink costs no element of its own | done: `ui.paddedText`; every command of the tour's 14 screens where it was, to the bit; accepted by the owner |
| [`11-polish:113-compact-terminal-text`](11-polish/113-compact-terminal-text.md) Body text takes one row in a terminal | done: a line of body text takes one row in every design; accepted by the owner |
| [`11-polish:105-photos-fill-row`](11-polish/105-photos-fill-row.md) Photos grow to fill their row | done: columns share the room in whole device pixels, and a resize keeps the leading photo in view; accepted by the owner |
| [`11-polish:107-settings-groups`](11-polish/107-settings-groups.md) Settings grouped by what they change | done: five groups, and no accessibility page in the tour; accepted by the owner |
| [`11-polish:108-reduced-motion-words`](11-polish/108-reduced-motion-words.md) A motion setting that says what it does | done: *Animations* offers All, No slow ones, Quick ones only and Off, beside a sample of the motion; accepted by the owner |

## 12-font-system: The font system

In progress: [the group](../roadmap/12-font-system/README.md).

| Item | Status |
|---|---|
| [`12-font-system:01-contract`](12-font-system/01-contract.md) The text contract | done |
| [`12-font-system:02-own-face`](12-font-system/02-own-face.md) zui's own face | done |
| [`12-font-system:07-underline`](12-font-system/07-underline.md) Underlined and struck text | done |
| [`12-font-system:09-underline-gaps`](12-font-system/09-underline-gaps.md) Underlines that break around descenders | done |

## 15-charter: Charter

Done: [the group](15-charter/README.md).

| Item | Status |
|---|---|
| [`15-charter:01-scope-in-spec`](15-charter/01-scope-in-spec.md) The new scope, in the spec | done |
| [`15-charter:02-enter-the-roadmap`](15-charter/02-enter-the-roadmap.md) This plan, in the roadmap | done |
| [`15-charter:03-module-graph`](15-charter/03-module-graph.md) Modules that may build on modules | done |

## 16-defects: Defects

In progress: [the group](../roadmap/16-defects/README.md).

| Item | Status |
|---|---|
| [`16-defects:01-core-limits`](16-defects/01-core-limits.md) The limits the core does not yet keep | done |
| [`16-defects:02-windows-host`](16-defects/02-windows-host.md) The Windows host | done: 94 tests pass on Windows in Debug and ReleaseSafe; the tour's 300 frames clean |
| [`16-defects:03-linux-host`](16-defects/03-linux-host.md) The Linux host | done |
| [`16-defects:04-terminal-host`](16-defects/04-terminal-host.md) The terminal host | done |
| [`16-defects:05-glyph-atlas`](16-defects/05-glyph-atlas.md) The glyph atlas, until it is replaced | done |
| [`16-defects:06-environment-on-linux-and-web`](16-defects/06-environment-on-linux-and-web.md) The environment the Linux and web hosts leave out | done |
| [`16-defects:07-warm-glyphs`](16-defects/07-warm-glyphs.md) A warm text's glyphs laid out once, not every frame | done; its budget moved to `16-defects:14-builder-glyph-path` |
| [`16-defects:08-flat-sparkline`](16-defects/08-flat-sparkline.md) A flat sparkline above about 8 draws NaN geometry | done |
| [`16-defects:09-tree-row-ids-on-32-bit`](16-defects/09-tree-row-ids-on-32-bit.md) A tree row's id is the same on 32-bit and 64-bit targets | done |
| [`16-defects:10-tall-scroll-content`](16-defects/10-tall-scroll-content.md) A scrolling element's content height is not its preferred height | done |
| [`16-defects:11-node-graph-label-contrast`](16-defects/11-node-graph-label-contrast.md) A selected node's port labels pass the contrast audit | done |
| [`16-defects:12-scripted-text-on-wayland`](16-defects/12-scripted-text-on-wayland.md) Text the test card's script types reaches its field on Wayland | done |
| [`16-defects:13-test-compile-time`](16-defects/13-test-compile-time.md) The tests that take minutes to compile | done |
| [`16-defects:14-builder-glyph-path`](16-defects/14-builder-glyph-path.md) A warm glyph built into a primitive in a few dozen instructions | done: the text wall in 102 µs, the box tree in 12.6 µs, in benchmarking mode |
| [`16-defects:15-node-graph-focus-ring-on-an-edge`](16-defects/15-node-graph-focus-ring-on-an-edge.md) A node's focus ring stands out from a selected edge beneath it | done: 36 audits of the selected preview, none with a finding |
| [`16-defects:16-wire-payload-check-quota`](16-defects/16-wire-payload-check-quota.md) The wire's payload check takes a source of any size | done: a source of 300 fields, and of 2,000 measured once |
| [`16-defects:17-dashboard-layers`](16-defects/17-dashboard-layers.md) The Dashboard draws within the sokol renderer's layers once its trends fill | done: 46 layers at 1440×900 and above, from 1,248 |
| [`16-defects:18-idle-check-and-the-minute-wake`](16-defects/18-idle-check-and-the-minute-wake.md) The web page's idle check holds while the port's clock turns | done: `test-site` and `test-host` pass 10 runs in 10 |
| [`16-defects:19-cells-audit`](16-defects/19-cells-audit.md) Dashboard and Harbour map audit clean in cells | done: 0 findings in 19 designs, light and dark, in cells |
| [`16-defects:21-profile-tests-under-load`](16-defects/21-profile-tests-under-load.md) profile's tests judge timings of their own, not the machine's | done: the tests pass 3 runs in 3 with every core busy, and `test-all` runs side by side |
| [`16-defects:22-x11-incr-clipboard-race`](16-defects/22-x11-incr-clipboard-race.md) On X11 the INCR clipboard test answers only the host | done: 60 runs in 60 under load, from 3 failures in 60 |
| [`16-defects:23-review-run-by-exit-code`](16-defects/23-review-run-by-exit-code.md) The review's run fails by its exit code | done: a `--frames` run of the review exits with an error when a frame was not clean; CI's step no longer greps |
| [`16-defects:24-raylib-smoke`](16-defects/24-raylib-smoke.md) raylib's runs are one smoke step | done: `zig build smoke` in `renderers/raylib/` runs the tour, the test card and the review, and CI calls it |
| [`16-defects:25-local-ci-cross-check-of-packages`](16-defects/25-local-ci-cross-check-of-packages.md) Local CI checks the snapshot packages for Windows and macOS | done: `check-all -Dpackages=apps/test_card,apps/review` passes for both targets |
| [`16-defects:26-affected-packages-matrix-option`](16-defects/26-affected-packages-matrix-option.md) The script that picks the jobs has no option without a user | done: `--matrix` is gone, 18 tests pass |
| [`16-defects:27-lint-job-name`](16-defects/27-lint-job-name.md) The lint job is named for what it runs | done: the name lists the scripts' tests |
| [`16-defects:28-gate-caches`](16-defects/28-gate-caches.md) The gate and test-all share no cache between checkouts and fetch nothing | done: each package uses its own `.zig-cache`; the gate's worktree uses the environment's global cache |
| [`16-defects:29-sampled-loads-under-load`](16-defects/29-sampled-loads-under-load.md) core's sampled-loads test holds on a loaded machine | done: a precise-loads event that counted nothing is reported in `CAPS`; three side-by-side gates passed, `test-all` 102 to 107 s from 169 s |
| [`16-defects:32-windows-profile-tests`](16-defects/32-windows-profile-tests.md) profile's tests that name functions fail on Windows | done: 35 pass, 16 skip, none fails on Windows; waits' call stacks walked there with `RtlCaptureStackBackTrace`, an unwalkable platform no longer counted as cut short |
| [`16-defects:31-gate-on-windows`](16-defects/31-gate-on-windows.md) The gate runs on Windows | done: on Windows and Linux the gate runs to its end, and a second gate waits on the lock and passes (Linux: 112 s and 99 s) |
| [`16-defects:33-render-thread-tests-under-load`](16-defects/33-render-thread-tests-under-load.md) zui_app's and zui_testing's timing tests fail on a loaded machine | done: 800 runs in 800 of each under load, from 78, 41 and 9 failures |
| [`16-defects:34-input-outruns-display`](16-defects/34-input-outruns-display.md) Input draws frames faster than the display shows them | done: the inspector-open tour under 1,000 moves a second on Wayland, 980 frames a second before, 144 after on 144 Hz; X11 and Windows bounded by their present |
| [`16-defects:35-host-settings-unset`](16-defects/35-host-settings-unset.md) Every native example and test sets the host settings `init` reads | done: every host starts from defaults; the Windows suite passes in Debug and ReleaseSafe |
| [`16-defects:36-linux-host-leftovers`](16-defects/36-linux-host-leftovers.md) The Linux host's drops, keys, buffers and handlers | done: six of seven findings fixed, each by a test that failed first |
| [`16-defects:37-linux-service-answers`](16-defects/37-linux-service-answers.md) The Linux services' text, paths, watches and locales | done: text and paths are UTF-8, a refused watch is a `.rescan` |
| [`16-defects:38-windows-host-leftovers`](16-defects/38-windows-host-leftovers.md) The Windows host's session end, handles, titles and watches | done: a session end, stale handles, cut titles and a dead watch fixed, each with a test; three findings were no bug |
| [`16-defects:39-web-host-leftovers`](16-defects/39-web-host-leftovers.md) The web host's memory, zoom, refresh and limits | done: ten lost contexts leave the tour's memory as it was, from 7.9 MB more |
| [`16-defects:40-sea-state-pacing`](16-defects/40-sea-state-pacing.md) `test-host` holds while Sea state 9 moves | done: the check compares animation frames, and passes 10 runs in 10 idle and 10 in 10 with every core busy |
| [`16-defects:41-path-record-tails`](16-defects/41-path-record-tails.md) A fill band's record has no unwritten bytes | done: every primitive fills its record, so `draw`'s tests pass in ReleaseFast on wasm32-wasi |
| [`16-defects:42-dialog-sheet-by-width`](16-defects/42-dialog-sheet-by-width.md) A narrow desktop window turns dialogs into sheets | done: a sheet only where a touch opened it in a window under 600 units, kept until it closes |
| [`16-defects:44-square-radio-buttons`](16-defects/44-square-radio-buttons.md) Whether radio buttons should be round | done: a defect; a continuous corner at half the side is a squircle, so the ring and dot are drawn round |
| [`16-defects:45-control-height-at-large-text`](16-defects/45-control-height-at-large-text.md) Whether controls should grow with the text scale | done: a defect; past a text scale of 1 a control grows with its line of text, 58 units tall at 2 for a medium one at comfortable spacing |
| [`16-defects:46-appearance-rows-narrow`](16-defects/46-appearance-rows-narrow.md) Whether appearance settings should fit a narrow window | done: a defect; a row without the room puts its control under its label, then in a narrower form, and the panel fits 360 units at text scales of 1 and 2 |
| [`16-defects:47-diagnostics-check-duplicates`](16-defects/47-diagnostics-check-duplicates.md) `Diagnostics.check` fails on a duplicate id | done: `check()` fails on a duplicate id, exactly when `ok()` is false |
| [`16-defects:48-driver-stop-twice`](16-defects/48-driver-stop-twice.md) A second `Driver.stop` after one that did not finish | done: a second stop retries one the render thread did not answer, as the docs now say |
| [`16-defects:49-tick-speed`](16-defects/49-tick-speed.md) A vessel moves by its speed whatever the tick | done: one conversion of speed to a tick's distance, checksums unchanged |
| [`16-defects:50-stale-source-readings`](16-defects/50-stale-source-readings.md) A telemetry source wanted again shows no reading from before it stopped | done: readings from before a stop are skipped, pinned by a test that failed before |
| [`16-defects:51-card-settling-frames`](16-defects/51-card-settling-frames.md) The test card settles in the frames its reason gives | done: three frames, the third for what the input left behind, as its doc now says |
| [`16-defects:52-colored-text-overflow`](16-defects/52-colored-text-overflow.md) Formatted text past its buffer keeps what fits | done: formatted text keeps what fits, the cut shown in the performance panel |
| [`16-defects:53-sort-columns`](16-defects/53-sort-columns.md) The profile viewer's sort columns follow their tables | done: the sorts find their columns by cell function, at comptime |
| [`16-defects:54-dropped-environment`](16-defects/54-dropped-environment.md) The review drops exactly the environment it sets | done: the dropped tags are computed from what the review sets |
| [`16-defects:55-bsd-loader-libc`](16-defects/55-bsd-loader-libc.md) The Vulkan and OpenGL backends build on the BSDs | done: libc linked wherever the loader is opened with `dlopen` |
| [`16-defects:56-validation-log-race`](16-defects/56-validation-log-race.md) The Vulkan validation log is safe from a producer's thread | done: the validation log is locked; ThreadSanitizer's 3 races are gone |
| [`16-defects:57-chamfer-inset-copy`](16-defects/57-chamfer-inset-copy.md) The CPU reference takes the chamfer inset from the scene builder | done: the reference takes the scene builder's `chamfer_inset` |
| [`16-defects:58-shared-message`](16-defects/58-shared-message.md) One failure message for every GPU backend | done: one `zui_gpu.Message` for every backend |
| [`16-defects:59-shared-card-drawing`](16-defects/59-shared-card-drawing.md) One test-card harness for the GPU backends | done: one harness, `gpu/src/test_card_drawing.zig`; every scene passes on Direct3D 12, WARP included |
| [`16-defects:60-shared-counting-allocator`](16-defects/60-shared-counting-allocator.md) One counting allocator for every benchmark and test | done: one `zui_testing.CountingAllocator` |
| [`16-defects:61-feature-tour-gpu`](16-defects/61-feature-tour-gpu.md) The feature tour shows the drawing stage and the GPU as they work | done: entries for `zui_draw`, `zui_gpu`, its backends and `zui_gpu_renderer`; section 08 names nothing that draws today |
| [`16-defects:62-windows-watched-names`](16-defects/62-windows-watched-names.md) The Windows file watch reports only UTF-8 names | done: a lone surrogate is a `.rescan`, by one rule in `shared/watched_name.zig` |
| [`16-defects:63-gpu-contract-checks`](16-defects/63-gpu-contract-checks.md) One set of contract checks for every GPU backend | done: `zui_gpu.validation` holds every check; Direct3D 12 passes in every optimize mode and on WARP |
| [`16-defects:64-gpu-test-support`](16-defects/64-gpu-test-support.md) One test window and test support for the GPU backends | done: `zui_gpu_test_windows` and `zui_gpu_test_support`; Win32 windows pass on Direct3D 12 and Vulkan |
| [`16-defects:65-widget-shared-rules`](16-defects/65-widget-shared-rules.md) The widget modules share their focus, rows and keys | done: each rule once in `zui_widgets`; core's tests and the review's check pass |
| [`16-defects:66-shared-build-helpers`](16-defects/66-shared-build-helpers.md) Packages take core's options and the test card's modules from one place | done: every package but the template on `core/build.zig`'s `CoreOptions`, the test card's modules from `zui_draw`; every package's tests pass, an empty cache fetches nothing |
| [`16-defects:67-app-text-adapter`](16-defects/67-app-text-adapter.md) The apps share one Text adapter | done: `zui_app.Text`, its messages pinned under `core/`; every app's tests pass |
| [`16-defects:68-shared-bench-policy`](16-defects/68-shared-bench-policy.md) Core and draw measure by one policy | done: one Callgrind gate, one `Spread`, `zui_profile`'s `/sys` parsers; counts +0.00% in core and draw |
| [`16-defects:69-linux-wait-loop`](16-defects/69-linux-wait-loop.md) The Linux hosts end a wait by one loop | done: `frame_pacing.waitStep`, Wayland's compose reset on close; idle 17.1 ms over 10 s, 6 frames, 5 wakes |
| [`16-defects:70-host-shared-rules`](16-defects/70-host-shared-rules.md) The hosts count visibility and keep chrome regions by one rule | done: both rules in `hosts/native/shared/`, tested on Windows |
| [`16-defects:71-shared-test-helpers`](16-defects/71-shared-test-helpers.md) Suites and test files share their helpers | done: `zui_testing.frame_queries`, `harness.zig`'s host helpers, `support.zig`; the documents checked against what landed |
| [`16-defects:72-gpu-renderer-paths`](16-defects/72-gpu-renderer-paths.md) Paths reach the GPU renderer | done: a path reaches the GPU backends as rectangles, counted as lowered |
| [`16-defects:73-comptime-repair-checks`](16-defects/73-comptime-repair-checks.md) A comptime design is checked at every dial | done: a middle dial or a chosen page repairs at comptime, pinned by two tests |
| [`16-defects:74-appearance-typefaces`](16-defects/74-appearance-typefaces.md) A typeface change resolves the design again | done: a change of typefaces alone resolves the design again |
| [`16-defects:75-tracy-app-zones`](16-defects/75-tracy-app-zones.md) An application traces its own zones through zui_tracy | done: `zui_tracy.Zone` opens an application's zone; no copied structs in the guide |
| [`16-defects:76-terminal-release-run`](16-defects/76-terminal-release-run.md) The terminal renderer runs in a release mode | done: the terminal renderer runs in ReleaseSafe and ReleaseFast each night |
| [`16-defects:77-clean-trim-docstring`](16-defects/77-clean-trim-docstring.md) clean.py says who trims the caches | done: the docstring says `--trim` is run by hand |
| [`16-defects:78-direct3d-materials`](16-defects/78-direct3d-materials.md) Direct3D 12 draws materials in a window | done: a material was lowered in HDR windows, and is drawn in both |
| [`16-defects:79-table-super-modifier`](16-defects/79-table-super-modifier.md) A table adds to its selection by one documented key | done: Ctrl or Command adds to the selection, pinned by a test |
| [`16-defects:80-slider-track-and-ticks`](16-defects/80-slider-track-and-ticks.md) A slider's ticks stay in its clip, and its track meets under the thumb | done: the ticks clipped by the slider's list and shaped as its `indicator`, the track's halves meeting at the thumb's center at every value; accepted by the owner in the tour |
| [`16-defects:81-stepper-glyph-centering`](16-defects/81-stepper-glyph-centering.md) A number stepper's − and + sit in the middle of their buttons | done: the signs are `plus` and `minus` icons, centered within half a unit at every spacing, text scale and direction; the calendar's arrows listed in `11-polish:77-alignment-pass` |
| [`16-defects:82-dropdown-item-corners`](16-defects/82-dropdown-item-corners.md) A dropdown's hovered item takes the corners of its open list | retired into `16-defects:92-concentric-corners`; list items take their own radius and the list encloses them |
| [`16-defects:83-soft-corners-overflow`](16-defects/83-soft-corners-overflow.md) Large corners leave a container's children inside it | retired into `16-defects:92-concentric-corners`; its cap built and its sweep kept |
| [`16-defects:84-mirrored-tour`](16-defects/84-mirrored-tour.md) Right to left mirrors the tour's layout, its text and its hit regions together | done: menus, dropdowns and popovers open from the opener's right corner right to left, accepted by the owner; counts within 2% |
| [`16-defects:85-steady-snapping`](16-defects/85-steady-snapping.md) Snapping keeps a part's gaps and line widths the same wherever it lands | done: a fixed axis snaps its origin and rounds its size, a floating child sits by its nearer inset in its fixed parent; box tree +0.83%, the cells scenarios +6.3% and +3%, accepted by the owner |
| [`16-defects:86-vulkan-window-validation`](16-defects/86-vulkan-window-validation.md) The GPU renderer's Vulkan windows pass the validation layer | done: a window's presents are waited for before its swapchain is destroyed; the layer's messages reach the test; conformance passes on Wayland and X11; the scRGB white is `16-defects:88-wayland-sdr-white` |
| [`16-defects:87-card-script-hover`](16-defects/87-card-script-hover.md) The test card's script passes its hover step every run | done: the Linux hosts drop the display server's input while the script runs; 50 of 50 under every pointer condition, with every core busy and without |
| [`16-defects:88-wayland-sdr-white`](16-defects/88-wayland-sdr-white.md) The GPU renderer reads the SDR white on Wayland | done: read through `wp_color_manager_v1`; Hyprland's reference white of 80 cd/m² presents at 1 |
| [`16-defects:90-concentric-focus-rings`](16-defects/90-concentric-focus-rings.md) A focus ring near its container's corner follows that corner | retired into `16-defects:92-concentric-corners`, whose sweep tests a focus ring and its container |
| [`16-defects:91-chamfer-cut-size`](16-defects/91-chamfer-cut-size.md) A chamfered corner cuts in proportion, so small parts keep their sides | retired into `11-polish:101-corner-system`; its interim rule stays in the code until then |
| [`16-defects:92-concentric-corners`](16-defects/92-concentric-corners.md) Nested corners are concentric, the corner size a target | retired into `11-polish:101-corner-system`; its interim rule stays in the code until then; `bench-compare` called no change |
| [`16-defects:94-silent-input-queries`](16-defects/94-silent-input-queries.md) Asking about input an element cannot receive is reported | done: with `zui-debug`, an input query about an element with no hit region is counted and named; counts within 2% without it |
| [`16-defects:95-full-radius-circles`](16-defects/95-full-radius-circles.md) A fully round part is a circle in every corner shape | retired into `11-polish:101-corner-system`; its interim rule stays in the code until then; the test card's images approved |
| [`16-defects:97-window-sized-streams`](16-defects/97-window-sized-streams.md) A window-sized stream works with the defaults | done: a 1920×1080 stream made and shown with default options by both renderers, each refusal naming its option |
| [`16-defects:96-concealed-text`](16-defects/96-concealed-text.md) A concealed field does not show what is typed | done: a password or pin field draws a mask per character, its caret, clicks and selection on the masked run, its semantic value the masks alone; `state.concealed` waits on `20-input` |
| [`16-defects:108-date-beside-time`](16-defects/108-date-beside-time.md) A date and a time side by side share a middle | done: the delay report's row is centered; tests find the middles within half a pixel and the controls apart once they wrap, and the alignment check finds such a row |
| [`16-defects:93-systemic-snapping`](16-defects/93-systemic-snapping.md) One snapping rule, so designed alignment survives to the pixel | done: the layout rounds lengths to whole device steps; the sweep finds nothing at any scale, and the owner accepted the tour |
| [`16-defects:89-menu-check-marks`](16-defects/89-menu-check-marks.md) A checkable menu item shows a check the size of its text | done: a check at the text's size at every text scale; accepted by the owner |
| [`16-defects:114-unchecked-in-audit`](16-defects/114-unchecked-in-audit.md) A color marked unchecked is listed, not failed | done: `zui_design.auditListing` lists text and focus rings in or over a marked color with its reason and contrast, in the element the caller names, and fails none; the same color elsewhere still fails |
| [`16-defects:117-inspections-sweep-flake`](16-defects/117-inspections-sweep-flake.md) The tour's placement sweep passes every time | done: photos landed between the two frames compared; the harness waits for every decode; 57 of 57 runs passed with every core busy, where 12 of 70 had failed |
| [`16-defects:101-scrollbar-look`](16-defects/101-scrollbar-look.md) A scrollbar as wide as its thumb | done: the thumb alone is drawn, over a strip that always takes the pointer and no space, and a finger's turns into a handle; what becomes of a control beneath it is `11-polish:116-controls-under-scrollbar` |
| [`16-defects:98-steady-corners`](16-defects/98-steady-corners.md) A part's corners hold still while its children change | done: a part's declared radius is the one that holds, by a mark its look sets; no instruction more in any scene counted; accepted by the owner |
| [`16-defects:99-first-frame-placement`](16-defects/99-first-frame-placement.md) An overlay opens where it will stay | done: `Floating.beside`: the layout chooses an overlay's side in the frame it opens; up to 0.08% more instructions with overlays open, none without; accepted by the owner |
| [`16-defects:100-last-frame-sizes`](16-defects/100-last-frame-sizes.md) Nothing on a fresh screen moves a frame late | done: `ui.padWhenOverflowing` and `ui.keepAsWideAs`, and marks placed by shares; a chart and a toolbar still settle in their second frame; accepted by the owner |
| [`16-defects:102-scroll-areas`](16-defects/102-scroll-areas.md) Everything can be reached in a narrow window, by a fitting scrollbar | done: every pane of the tour has a bar on each axis it scrolls; a sweep at 480, 640 and 800 units wide finds everything within reach; accepted by the owner |
| [`16-defects:103-uncheck-transition`](16-defects/103-uncheck-transition.md) A toggle turns off as smoothly as it turns on | done: the checkbox, chip, radio option and switch animate one value both ways; accepted by the owner |
| [`16-defects:104-checkbox-check`](16-defects/104-checkbox-check.md) A checked box shows a check | done: the design's icon, a drawn path without the icon font, and "✓" where paths are not drawn; accepted by the owner |
| [`16-defects:115-today-number-centering`](16-defects/115-today-number-centering.md) Today's number is in the middle of its day | done: today's number is centered in the whole day, and the audit finds a label larger than the box that centers it; accepted by the owner |
| [`16-defects:118-label-overflow`](16-defects/118-label-overflow.md) A label fits the box that centers it | done: a lone label longer than the box that centers it reaches as far past both ends, and the sweeps leave no kind of label out; at most 0.33% more instructions; accepted by the owner |
| [`16-defects:119-table-columns-line-up`](16-defects/119-table-columns-line-up.md) A table's columns line up with its header | done: a cell or title too long for its column ends in an ellipsis, so a column's width never comes from its text; 0.80% more instructions for a table with no text cut, 11.4% where many cells are cut |
| [`16-defects:105-manifests-table`](16-defects/105-manifests-table.md) The manifests' table sorts by what it shows, and sits clear of the tree | done: *ID* sorts by the text shown, 1.1 million rows in 30 ms off the frame, and a new *Order* column is the default; accepted by the owner |
| [`16-defects:106-photo-tile-corners`](16-defects/106-photo-tile-corners.md) A photo's four corners and its rings are the same on every tile | done: photos take the `image` role's corners, their rings are drawn outside and the picture stays put hovered or chosen; accepted by the owner |
| [`16-defects:107-time-columns-look`](16-defects/107-time-columns-look.md) The time columns belong to their field | done: a `ColumnBed` gives the columns their field's surface and concentric corners, and the typed list lies in a panel; accepted by the owner |
| [`16-defects:109-drag-cursor`](16-defects/109-drag-cursor.md) The cursor follows the drag, not what is under it | done: a held pointer keeps the cursor of what it holds until the release, with open and closed hands on every host; accepted by the owner |
| [`16-defects:110-steady-field-text`](16-defects/110-steady-field-text.md) A field's text holds still as the caret moves | done: the value is one text and the caret floats over it; accepted by the owner |
| [`16-defects:111-system-over-slider`](16-defects/111-system-over-slider.md) System overrides a slider without moving it | done: `Choices.kept` holds the user's value while the system's is followed; accepted by the owner |

## 17-draw: Drawing

In progress: [the group](../roadmap/17-draw/README.md).

| Item | Status |
|---|---|
| [`17-draw:01-primitives-in-spec`](17-draw/01-primitives-in-spec.md) The primitives and their mathematics, in the spec | done |
| [`17-draw:02-scene-builder`](17-draw/02-scene-builder.md) The scene builder | done: the text wall in 102 µs and the box tree in 12.6 µs, in benchmarking mode |
| [`17-draw:03-cpu-reference`](17-draw/03-cpu-reference.md) The CPU reference renderer | done |
| [`17-draw:04-conformance-on-the-reference`](17-draw/04-conformance-on-the-reference.md) Conformance against the reference | done |
| [`17-draw:05-renderers-on-draw`](17-draw/05-renderers-on-draw.md) The renderers on the drawing stage | done: every renderer that draws pixels is on `zui_draw`, and the tour and the test card run in a window on Windows on Direct3D 12 |
| [`17-draw:06-effects`](17-draw/06-effects.md) Effects on the new pipeline | done: every effect matches the reference on Direct3D 12, Vulkan, OpenGL, OpenGL ES and WebGL 2, and a wide blur costs what a narrow one does |
| [`17-draw:08-stacking-contexts`](17-draw/08-stacking-contexts.md) Stacking contexts | done: counts within 2%; the box tree's declaration +2.6% and the documents view +3.0%, accepted by the owner |
| [`17-draw:10-vector-research`](17-draw/10-vector-research.md) Research: lines, curves, shapes and trails | done: joined segments and fills in bands recommended; the chart's 31,984 segments drawn in 0.082 ms, 500 node-graph edges in 0.084 ms, on the RTX 2060 SUPER |
| [`17-draw:11-paths-in-spec`](17-draw/11-paths-in-spec.md) Paths and their mathematics, in the spec | done: the budgets approved by the owner as provisional, for `17-draw:12-reference-paths` to confirm |
| [`17-draw:17-cpu-renderer`](17-draw/17-cpu-renderer.md) The CPU renderer | done: every scene of the test card identical to its approved image through GDI, `wl_shm`, MIT-SHM and `PutImage`; the GPU renderer's fallback, the tour and the test card run through it on Windows, Wayland and X11 with every GPU backend switched off |
| [`17-draw:19-layers-and-shading`](17-draw/19-layers-and-shading.md) Offscreen layers and application shading | done: open decision 7 settled by the owner; built by eight items of `17-draw` and `18-gpu` |

## 18-gpu: The GPU

In progress: [the group](../roadmap/18-gpu/README.md).

| Item | Status |
|---|---|
| [`18-gpu:01-contract`](18-gpu/01-contract.md) The GPU contract | done |
| [`18-gpu:02-shaders`](18-gpu/02-shaders.md) The shaders | done: every stage by hand in GLSL, GLSL ES, SPIR-V, HLSL, WGSL and MSL, each compiled or validated in CI |
| [`18-gpu:03-direct3d`](18-gpu/03-direct3d.md) Direct3D | done: Direct3D 12 loaded at run time, offscreen and in Win32 windows through DirectComposition, passing the renderer suite in SDR and scRGB on a GPU and, in CI, on WARP |
| [`18-gpu:04-opengl`](18-gpu/04-opengl.md) OpenGL and OpenGL ES | done: OpenGL 3.3 and OpenGL ES 3 through EGL loaded at run time, offscreen and in Wayland and X11 windows, every test-card scene within 2 levels of the reference on NVIDIA and llvmpipe; without EGL the GPU renderer falls back to the CPU renderer; content streams moved to `28-embed:02-shared-textures` |
| [`18-gpu:05-webgl2`](18-gpu/05-webgl2.md) WebGL 2 | done: the page drawn by `zui_gpu`'s shaders on zui's own WebGL 2 backend, passing the GPU and renderer suites in headless Chromium, the tour and the test card within 1 level of the reference |
| [`18-gpu:08-retire-sokol`](18-gpu/08-retire-sokol.md) sokol, retired | done: no package, build file or CI job names sokol, and the template project draws with the GPU renderer |
| [`18-gpu:10-cheap-primitives`](18-gpu/10-cheap-primitives.md) Primitives cheap on a software rasterizer | done: narrow programs by kind, corners and border on WebGL 2, which sets `Capabilities.prefers_narrow_programs`; a tour frame under SwiftShader 335 ms to 45 ms, against `frame_drawer.mjs`'s 47; every other backend one program and its draws as before |
| [`18-gpu:09-gpu-renderer`](18-gpu/09-gpu-renderer.md) The GPU renderer | done: Direct3D 12 on Windows, OpenGL and OpenGL ES on Wayland and X11, every `hosts/native/` target on it with no `zui_sokol`, and the CPU renderer when no backend starts (`ZUI_GPU_BACKENDS=none`) |

## 19-present: Presentation

In progress: [the group](../roadmap/19-present/README.md).

| Item | Status |
|---|---|
| [`19-present:01-contract`](19-present/01-contract.md) The present contract | done |
| [`19-present:02-the-app-loop`](19-present/02-the-app-loop.md) The application loop | done |
| [`19-present:06-units-for-cells`](19-present/06-units-for-cells.md) Units a terminal can snap to | done |
| [`19-present:07-pushed-host-pacing`](19-present/07-pushed-host-pacing.md) A pushed host's frame clock is checked | done |

## 20-input: Input

In progress: [the group](../roadmap/20-input/README.md).

| Item | Status |
|---|---|
| [`20-input:01-contract`](20-input/01-contract.md) The larger vocabulary, in the spec | done |
| [`20-input:02-core-modules-adopt`](20-input/02-core-modules-adopt.md) The core, the modules and the wire adopt it | done: every event, origin, setting and the text-input session in the core, the widgets on them, and the wire at version 3 |
| [`20-input:03-frame-requests`](20-input/03-frame-requests.md) Requests declaration can make | done: `ui.call` asks for a host's service in declaration, `zui_app` carries it out after the frame and a replay does not; `limits.max_service_calls` is 0 by default, which compiles it out |
| [`20-input:05-system-settings`](20-input/05-system-settings.md) The interaction settings the system gives | done: each host reports what its platform gives, and the caret, held buttons, double clicks and scroll bars follow it |

## 26-profile: Profiling

In progress: [the group](../roadmap/26-profile/README.md).

| Item | Status |
|---|---|
| [`26-profile:01-profiler-in-spec`](26-profile/01-profiler-in-spec.md) The profiler, in the spec | done |
| [`26-profile:02-collector`](26-profile/02-collector.md) The collector and the raw trace | done |
| [`26-profile:03-io-and-waits`](26-profile/03-io-and-waits.md) I/O and waits | done |
| [`26-profile:04-counters-and-sampling`](26-profile/04-counters-and-sampling.md) Hardware counters, sampling and hot paths | done |
| [`26-profile:06-machine-setup`](26-profile/06-machine-setup.md) A steady machine, and back | done: Linux and Windows restored as they were |
| [`26-profile:07-viewer`](26-profile/07-viewer.md) The viewer | done: opened after a profiled run of the tour; 36,000 frames opened in 77 ms |
| [`26-profile:11-field-fixes`](26-profile/11-field-fixes.md) The profiler's field defects | done: an idle tour's slowest frame 2,000 ms to 6.5 ms, 12 missed to none; rings given back as tasks end; the run named, with its commit from git; the state slots' and text caches' high-water marks reported |

## 27-locale: Localization

In progress: [the group](../roadmap/27-locale/README.md).

| Item | Status |
|---|---|
| [`27-locale:01-localization-in-spec`](27-locale/01-localization-in-spec.md) Localization, in the spec | done |
| [`27-locale:02-catalogs`](27-locale/02-catalogs.md) Message catalogs | done |
| [`27-locale:03-plurals-and-formatting`](27-locale/03-plurals-and-formatting.md) Plurals, numbers and dates | done |
| [`27-locale:04-pseudo-locale`](27-locale/04-pseudo-locale.md) A pseudo-locale | done |

## 28-embed: Content drawn elsewhere

In progress: [the group](../roadmap/28-embed/README.md).

| Item | Status |
|---|---|
| [`28-embed:01-embedding-in-spec`](28-embed/01-embedding-in-spec.md) Content drawn elsewhere, in the spec | done |
| [`28-embed:02-shared-textures`](28-embed/02-shared-textures.md) Textures shared on one device | done: streams in the core, `zui_draw`, the CPU and GPU renderers and `zui_app`, shared with a producer on another thread on Direct3D 12, Vulkan, OpenGL and OpenGL ES, and copied from its pixels everywhere |
| [`28-embed:06-streams-in-checks`](28-embed/06-streams-in-checks.md) Streams in the harness and in look | done: `zui_testing.Driver` draws a stream's producer after each frame that places it; the template's harness and `look` draw a screen with a `.cpu` stream |

## 29-agents: Agents in development

In progress: [the group](../roadmap/29-agents/README.md).

| Item | Status |
|---|---|
| [`29-agents:01-agents-in-spec`](29-agents/01-agents-in-spec.md) Agents in development, in the spec | done |

## 30-assist: Agents for an application's users

In progress: [the group](../roadmap/30-assist/README.md).

| Item | Status |
|---|---|
| [`30-assist:01-assist-in-spec`](30-assist/01-assist-in-spec.md) Agents for users, in the spec | done |
| [`30-assist:05-journal`](30-assist/05-journal.md) The journal: undoing a run and taking a piece back | done, but for the grant half of its third fact, with `30-assist:02-grants` |
| [`30-assist:08-models`](30-assist/08-models.md) The model contract | done |

## 31-compute: Sharing the GPU with a program's compute

In progress: [the group](../roadmap/31-compute/README.md).

| Item | Status |
|---|---|
| [`31-compute:01-in-spec`](31-compute/01-in-spec.md) Sharing the GPU, in the spec | done |
| [`31-compute:02-adopt-a-device`](31-compute/02-adopt-a-device.md) A device the program made | done: Direct3D 12 and Vulkan start on a program's device and wait only on their own work; WARP, and NVIDIA's driver on X11, wait for the program's other queue themselves when a swapchain is resized |
| [`31-compute:07-threads`](31-compute/07-threads.md) The threads zui runs on | done |

## 32-stats: Live frame statistics

In progress: [the group](../roadmap/32-stats/README.md).

| Item | Status |
|---|---|
| [`32-stats:01-stats-in-spec`](32-stats/01-stats-in-spec.md) Live frame statistics, in the spec | done |
| [`32-stats:03-ring-and-format`](32-stats/03-ring-and-format.md) The ring and its format | done: a reader on another thread gets or counts every sample, clean under ThreadSanitizer; 19 ns a sample at `basic` |

## 33-adaptive: Adaptive applications

In progress: [the group](../roadmap/33-adaptive/README.md).

| Item | Status |
|---|---|
| [`33-adaptive:01-adaptive-in-spec`](33-adaptive/01-adaptive-in-spec.md) Adaptive applications, in the spec | done |

## 34-consumers: Agents that build applications

In progress: [the group](../roadmap/34-consumers/README.md).

| Item | Status |
|---|---|
| [`34-consumers:01-scaffold-and-skills`](34-consumers/01-scaffold-and-skills.md) A scaffold, guides and skills for agents outside | done |
| [`34-consumers:08-reference-images`](34-consumers/08-reference-images.md) Comparing with a reference image | done: `png.read` reads every color type, interlaced and 16-bit, from ImageMagick and Chromium; the template compares a view with a reference PNG by named areas |
| [`34-consumers:09-guides-gaps`](34-consumers/09-guides-gaps.md) What the guides leave out | done: materials, `focusShown`, streams' capacities and `.unchecked` are in the guides, and an agent given only the guides drew a moving shader backdrop with a material |

## 35-inspector: The inspector

In progress: [the group](../roadmap/35-inspector/README.md).

| Item | Status |
|---|---|
| [`35-inspector:01-inspector-in-spec`](35-inspector/01-inspector-in-spec.md) The inspector, in the spec | done: SPEC.md §19.7; approved by the owner |
