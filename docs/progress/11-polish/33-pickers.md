## 11-polish:33-pickers — Pickers

Choosing a color, a date, a time or a file: D10 of the default design's
plan.

**Grounding** (at `1aa1061`). Dropped files arrive as an event
(`files_dropped`, `core/src/input.zig:239`), and dragged payloads
through `ui.draggedOver`. Formatting dates for a locale is out of scope
(ARCHITECTURE.md §6), so the pickers take their month and weekday names
from the application. The specs are `color_picker`, `calendar`,
`date_picker`, `time_picker` and `drop_zone` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.** In `zui_widgets_data`: `colorPicker` (a field of lightness and
chroma, a hue strip, alpha, swatches), `calendar` and `datePicker` over
a plain date the module defines, with ranges, `timePicker` stepped by
minutes, and `dropZone`, which accepts files and payloads by type.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:32-zui-widgets-data`.

**Spec.** §18, §19.

**Status.** Done, in one slice. `zui_widgets_data` imports `zui_color`
(its row in `ZuiModules`; the graph stays acyclic) and defines `Date`
(days counted as Howard Hinnant's civil algorithms count them, weekday,
`addDays`, `addMonths`, ISO 8601 text), `DateRange`, `Time`, `DateNames`
(English by default, the first weekday and the buttons' labels the
application's) and `Drop(Payload)`. It adds `colorPicker` (a field of
lightness up and chroma across in OKLCh, 12 columns by 4 rows of
gradients, with a line along sRGB's edge; a hue strip and an opacity
strip over a checkerboard, each 12 tall and taking the pointer across
its target floor; swatches; hex and OKLCh fields; a grey keeps its hue;
a `*zui.Color` or a `*zui.ExtendedColor`), `calendar` (six weeks under
the weekdays' names, today ringed, every key of a date grid, mirrored
right to left, ranges chosen by two choices either way round and banded,
`earliest` and `latest`), `datePicker` (an ISO 8601 field and the
calendar in a popover, opened by its button or Alt+Down, closed by a
choice), `timePicker` (hour and minute segments stepped by Up and Down
and `step_minutes`, typed digits, Left and Right between them, and a
list of the day's times declaring only those in view, the nearest
scrolled to) and `dropZone` (files through `accept`'s extensions and
media families, a refused drop shown in the danger color for 1.5 s, a
`Payload` dragged over and released, and a link returning `.browse`). 24
more `Part` tags in `data_parts`, styled by `DesignSkin`; previews for
all five; `core/tests/instantiate.zig` declares each through three skins
and a dragged payload in a context of its own; two compile errors pinned
(`widgets_data_drop_zone_payload_without_gestures`,
`widgets_data_color_picker_not_a_color`). 28 `zui_testing.Driver` tests
cover the dates' arithmetic, `accepts`, every key, click, drag, action
and state of the five, and every part reaching the skin, including a
payload dragged over the zone; every `glance` permutation and preview
audits clean in every scheme and density. Found on the way: a selected
swatch ringed in the focus color read to the audit as a focus ring
against its neighbour, so it is ringed in `on_surface` and the swatches
are spaced by `s`; the time segments were narrower than the target
floor, so each is at least that wide. The tour's new Voyage screen
(`apps/tour/src/screens/voyage.zig`) plans a voyage with all five.
ARCHITECTURE.md §7's row for the data components lists where the specs
are not met. `counts` against `a3eed25`: every scenario +0.00%.
Verified: core `test` in three modes and for `x86-linux`; `check`
native, `wasm32-freestanding` and `powerpc-linux`; the tour's `test` in
three modes, `check` and `check -Dtarget=x86_64-windows`; the terminal's
`tour -- --dump --every-screen`; raylib's
`tour -- --hidden --frames 600 --cycle 50` (`diagnostics ok: true`) and
`--measure-idle` (0 wakes); `hosts/native`'s
`tour -- --frames 300 --cycle 30` (0 layer overflows, 0 glyph atlas
overflows, `diagnostics ok: true`); `hosts/web`'s `test-demo` in Debug
and ReleaseSafe; `test-all`, `check-all`, `fmt` and `fmt-md`.
