# 16-defects: Defects

Stage 16 of SPEC.md §21, in wave 0 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.4): the limits the core does
not yet keep; the Windows, Linux and terminal hosts' lost, stranded and
doubled events and settings; the glyph atlas until stage 12 replaces it.
Wrong today whatever else is decided. None depends on anything, and each
is small enough for one sitting.

**Done when:** a frame past `max_render_commands` sweeps clean; a pinch
on a custom recognizer zooms once it declines; the terminal is restored
after a signal or a panic; one oversize glyph costs only itself; core's
unit tests compile and run in under 45 seconds after an edit.

**Status.** In progress: `16-defects:01-core-limits`,
`16-defects:03-linux-host`, `16-defects:04-terminal-host` and
`16-defects:05-glyph-atlas` are done, and so is
`16-defects:06-environment-on-linux-and-web`, added on 2026-11-27;
`16-defects:07-warm-glyphs` to `16-defects:12-scripted-text-on-wayland`,
added on 2026-11-28 and 2026-11-29, are done;
`16-defects:02-windows-host` is done, its tests run on Windows;
`16-defects:13-test-compile-time`, added on 2026-11-28, and
`16-defects:14-builder-glyph-path`, added on 2026-11-28, are done;
`16-defects:17-dashboard-layers`, added on 2026-11-29, is not started;
and `16-defects:15-node-graph-focus-ring-on-an-edge`,
`16-defects:16-wire-payload-check-quota` and
`16-defects:18-idle-check-and-the-minute-wake`, added on 2026-11-29, are
done; `16-defects:19-cells-audit`, added on 2026-11-29, is done; and
`16-defects:20-pipeline-in-stages`, added on 2026-11-29 from an audit of
the testing and CI pipeline, is planned and not started;
`16-defects:34-input-outruns-display`, added on 2026-12-02 from a
profiled run of the tour, is done; and
`16-defects:35-host-settings-unset` to `16-defects:40-sea-state-pacing`,
added on 2026-12-07 from the comment audit of `hosts/`, are done, but
for `16-defects:35-host-settings-unset`, whose suite is to run on
Windows, and `16-defects:38-windows-host-leftovers`, not started; and
`16-defects:41-path-record-tails`, added on 2026-12-07 from CI run
47958531169, is done; and `16-defects:42-dialog-sheet-by-width`, added
on 2026-12-07 from the brainstorm of stage 33, is done; and
`16-defects:44-square-radio-buttons` to
`16-defects:46-appearance-rows-narrow`, added on 2026-12-07 from the
template's images, each to find out first whether it is a defect, are
done; and `16-defects:47-diagnostics-check-duplicates` and
`16-defects:48-driver-stop-twice`, added on 2026-12-11 from the comment
audit of `core/src`, are not started; and `16-defects:49-tick-speed` to
`16-defects:54-dropped-environment`, added on 2026-12-12 from the
comment audit of `apps/`, each to find out first whether it is a defect,
are not started; and `16-defects:55-bsd-loader-libc` to
`16-defects:61-feature-tour-gpu`, added on 2026-12-12 from the comment
audit of `draw/` and `gpu/`, the first three to find out first whether
each is a defect, the rest to merge copies and correct the feature tour,
are not started, but for the last, which is done; and
`16-defects:62-windows-watched-names` to
`16-defects:71-shared-test-helpers`, added on 2026-12-13 from
`SEAM-AUDIT-2026-12-13-a61d5d3a.md`, are not started; and
`16-defects:72-gpu-renderer-paths` to
`16-defects:79-table-super-modifier`, added on 2026-12-13 from the
documentation audit of `docs/`, each to find out first whether it is a
defect, are not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `16-defects:20-pipeline-in-stages` A pipeline that runs each check once, at the stage that can catch it | waiting on CI: every package of `PIPELINE-AUDIT-2026-11-29-c93dd25.md` landed; §7's first runs to read |
| `16-defects:30-windows-runner-exit` core's test runner exits on Windows in ReleaseFast | in progress: a hang of `zui_app` reproduced on Windows, its stacks taken and fixed; three full-matrix runs to pass |
| `16-defects:35-host-settings-unset` Every native example and test sets the host settings `init` reads | waiting on Windows: built, its conformance suite to run there |
| `16-defects:38-windows-host-leftovers` The Windows host's session end, handles, titles and watches | not started |
| `16-defects:43-small-packages-time` The small packages' CI job fits its ten minutes cold | waiting on CI: the first run of a UTC day, whose cold cache must leave `themes: tests and checks` and the small packages' job under 10 minutes |
| `16-defects:47-diagnostics-check-duplicates` `Diagnostics.check` fails on a duplicate id | not started |
| `16-defects:48-driver-stop-twice` A second `Driver.stop` after one that did not finish | not started |
| `16-defects:49-tick-speed` A vessel moves by its speed whatever the tick | not started |
| `16-defects:50-stale-source-readings` A telemetry source wanted again shows no reading from before it stopped | not started |
| `16-defects:51-card-settling-frames` The test card settles in the frames its reason gives | not started |
| `16-defects:52-colored-text-overflow` Formatted text past its buffer keeps what fits | not started |
| `16-defects:53-sort-columns` The profile viewer's sort columns follow their tables | not started |
| `16-defects:54-dropped-environment` The review drops exactly the environment it sets | not started |
| `16-defects:55-bsd-loader-libc` The Vulkan and OpenGL backends build on the BSDs | not started |
| `16-defects:56-validation-log-race` The Vulkan validation log is safe from a producer's thread | not started |
| `16-defects:57-chamfer-inset-copy` The CPU reference takes the chamfer inset from the scene builder | not started |
| `16-defects:58-shared-message` One failure message for every GPU backend | not started |
| `16-defects:59-shared-card-drawing` One test-card harness for the GPU backends | not started |
| `16-defects:60-shared-counting-allocator` One counting allocator for every benchmark and test | not started |
| `16-defects:62-windows-watched-names` The Windows file watch reports only UTF-8 names | waiting on Windows |
| `16-defects:63-gpu-contract-checks` One set of contract checks for every GPU backend | waiting on Windows |
| `16-defects:64-gpu-test-support` One test window and test support for the GPU backends | waiting on Windows |
| `16-defects:65-widget-shared-rules` The widget modules share their focus, rows and keys | in progress |
| `16-defects:66-shared-build-helpers` Packages take core's options and the test card's modules from one place | not started |
| `16-defects:67-app-text-adapter` The apps share one Text adapter | not started |
| `16-defects:68-shared-bench-policy` Core and draw measure by one policy | not started |
| `16-defects:69-linux-wait-loop` The Linux hosts end a wait by one loop | not started |
| `16-defects:70-host-shared-rules` The hosts count visibility and keep chrome regions by one rule | not started |
| `16-defects:71-shared-test-helpers` Suites and test files share their helpers | not started |
| `16-defects:72-gpu-renderer-paths` Paths reach the GPU renderer | not started |
| `16-defects:73-comptime-repair-checks` A comptime design is checked at every dial | not started |
| `16-defects:74-appearance-typefaces` A typeface change resolves the design again | not started |
| `16-defects:75-tracy-app-zones` An application traces its own zones through zui_tracy | not started |
| `16-defects:76-terminal-release-run` The terminal renderer runs in a release mode | not started |
| `16-defects:77-clean-trim-docstring` clean.py says who trims the caches | not started |
| `16-defects:78-direct3d-materials` Direct3D 12 draws materials in a window | not started |
| `16-defects:79-table-super-modifier` A table adds to its selection by one documented key | not started |
