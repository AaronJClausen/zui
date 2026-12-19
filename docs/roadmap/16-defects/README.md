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
`SEAM-AUDIT-2026-12-13-a61d5d3a.md`, are done, but for `:62`, `:63`,
`:64` and `:70`, whose tests wait on Windows; and
`16-defects:72-gpu-renderer-paths` to
`16-defects:79-table-super-modifier`, added on 2026-12-13 from the
documentation audit of `docs/`, each to find out first whether it is a
defect, are not started; and `16-defects:80-slider-track-and-ticks` to
`16-defects:85-steady-snapping`, added on 2026-12-14 from the owner's
review of the tour, are not started; and
`16-defects:86-vulkan-window-validation`, added on 2026-12-14 when the
Vulkan validation layer was installed, and
`16-defects:87-card-script-hover`, added the same day from a failed run
of the native smoke test, are not started; and
`16-defects:89-menu-check-marks` and
`16-defects:90-concentric-focus-rings`, added on 2026-12-18 from the
owner's review of `zui_themes.fluent`, and
`16-defects:91-chamfer-cut-size`, added the same day from the owner's
look at the tour, and `16-defects:92-concentric-corners`, which the
owner chose the same day over `16-defects:83-soft-corners-overflow`'s
cap, and `16-defects:93-systemic-snapping`, from the owner's review the
same day, and `16-defects:94-silent-input-queries`, from open decision 1
the same day, are not started.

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
| `16-defects:59-shared-card-drawing` One test-card harness for the GPU backends | waiting on Windows: its tests run only there |
| `16-defects:62-windows-watched-names` The Windows file watch reports only UTF-8 names | waiting on Windows |
| `16-defects:63-gpu-contract-checks` One set of contract checks for every GPU backend | waiting on Windows |
| `16-defects:64-gpu-test-support` One test window and test support for the GPU backends | waiting on Windows |
| `16-defects:70-host-shared-rules` The hosts count visibility and keep chrome regions by one rule | waiting on Windows: its tests run only there |
| `16-defects:78-direct3d-materials` Direct3D 12 draws materials in a window | not started |
| `16-defects:82-dropdown-item-corners` A dropdown's hovered item takes the corners of its open list | waiting on `16-defects:92-concentric-corners`: flagged by the owner at every shape |
| `16-defects:84-mirrored-tour` Right to left mirrors the tour's layout, its text and its hit regions together | in progress: the right-to-left permutations accepted but for overlays opening from the wrong corner, next |
| `16-defects:89-menu-check-marks` A checkable menu item shows a check the size of its text | not started |
| `16-defects:90-concentric-focus-rings` A focus ring near its container's corner follows that corner | waiting on `16-defects:92-concentric-corners` |
| `16-defects:91-chamfer-cut-size` A chamfered corner cuts in proportion, so small parts keep their sides | not started |
| `16-defects:92-concentric-corners` Nested corners are concentric, the corner size a target | not started |
| `16-defects:93-systemic-snapping` One snapping rule, so designed alignment survives to the pixel | not started |
| `16-defects:94-silent-input-queries` Asking about input an element cannot receive is reported | not started |
| `16-defects:95-full-radius-circles` A fully round part is a circle in every corner shape | not started |
| `16-defects:96-concealed-text` A concealed field does not show what is typed | not started |
| `16-defects:97-window-sized-streams` A window-sized stream works with the defaults | not started |
