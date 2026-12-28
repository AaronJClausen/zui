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
added on 2026-12-07 from the comment audit of `hosts/`, are done; and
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
are done; and `16-defects:62-windows-watched-names` to
`16-defects:71-shared-test-helpers`, added on 2026-12-13 from
`SEAM-AUDIT-2026-12-13-a61d5d3a.md`, are done; and
`16-defects:72-gpu-renderer-paths` to
`16-defects:79-table-super-modifier`, added on 2026-12-13 from the
documentation audit of `docs/`, each to find out first whether it is a
defect, are done; and `16-defects:80-slider-track-and-ticks` to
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
the same day, are not started; and `16-defects:98-steady-corners` to
`16-defects:113-blank-window-at-launch`, added on 2026-12-23 from the
owner's second review of the tour, are not started; and
`16-defects:115-today-number-centering`, from the owner's review of the
calendar, `16-defects:116-ci-job-headroom` and
`16-defects:117-inspections-sweep-flake`, added on 2026-12-27, are not
started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `16-defects:20-pipeline-in-stages` A pipeline that runs each check once, at the stage that can catch it | waiting on CI: every package of `PIPELINE-AUDIT-2026-11-29-c93dd25.md` landed; §7's first runs to read |
| `16-defects:30-windows-runner-exit` core's test runner exits on Windows in ReleaseFast | in progress: a hang of `zui_app` reproduced on Windows, its stacks taken and fixed; three full-matrix runs to pass |
| `16-defects:43-small-packages-time` The small packages' CI job fits its ten minutes cold | waiting on CI: the first run of a UTC day, whose cold cache must leave `themes: tests and checks` and the small packages' job under 10 minutes |
| `16-defects:98-steady-corners` A part's corners hold still while its children change | waiting on the owner: built; the look at menus, dropdown lists and cards as the pointer and the selection move |
| `16-defects:99-first-frame-placement` An overlay opens where it will stay | not started |
| `16-defects:100-last-frame-sizes` Nothing on a fresh screen moves a frame late | not started; waits on `16-defects:99-first-frame-placement` and `11-polish:95-shared-column-track` |
| `16-defects:101-scrollbar-look` A scrollbar as wide as its thumb | waiting on the owner: built as chosen on 2026-12-27; the look at the library's own bar, and whether a finger's tap on the undrawn strip pages |
| `16-defects:102-scroll-areas` Everything can be reached in a narrow window, by a fitting scrollbar | not started; waits on `16-defects:101-scrollbar-look` |
| `16-defects:103-uncheck-transition` A toggle turns off as smoothly as it turns on | waiting on the owner: built; the look at the checkbox, chip, radio option and switch turning off, in the review or the tour |
| `16-defects:104-checkbox-check` A checked box shows a check | waiting on the owner: built; the look at the checkbox's check in the review |
| `16-defects:105-manifests-table` The manifests' table sorts by what it shows, and sits clear of the tree | not started |
| `16-defects:106-photo-tile-corners` A photo's four corners and its rings are the same on every tile | not started |
| `16-defects:107-time-columns-look` The time columns belong to their field | not started |
| `16-defects:109-drag-cursor` The cursor follows the drag, not what is under it | not started |
| `16-defects:110-steady-field-text` A field's text holds still as the caret moves | not started |
| `16-defects:111-system-over-slider` System overrides a slider without moving it | not started |
| `16-defects:112-color-picker-clipping` The color picker stays inside itself | not started |
| `16-defects:113-blank-window-at-launch` An application's window opens with its content | not started; open decision 14, its first slice finds the cause and measures |
| `16-defects:115-today-number-centering` Today's number is in the middle of its day | waiting on the owner: built; the look at the review's `today_*` previews at larger text |
| `16-defects:116-ci-job-headroom` CI's jobs fit their ten minutes with room to spare | waiting on CI: a push and three full-matrix runs, each whole job under 480 s but for those "not acquired by Runner"; and in a second run, the Weston packages restored from the cache |
| `16-defects:118-label-overflow` A label fits the box that centers it | not started |
