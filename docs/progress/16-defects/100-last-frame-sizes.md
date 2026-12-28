## 16-defects:100-last-frame-sizes — Nothing on a fresh screen moves a frame late

A slider's dots, a tab's indicator, a settings column and the room
beside a scrollbar are each placed from the frame before, so they are
missing or misplaced whenever a screen is first shown.
`16-defects:99-first-frame-placement` mends overlays; this mends
everything else of the kind, and keeps it mended.

**Where it is wrong.** Mostly at the source, in the widgets; some of the
tour's screens do the same at their call sites.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- A slider's ticks are not drawn in their first frame and are then
  offset by the last frame's width
  (`core/zui_widgets/zui_widgets.zig:3964`), so they are wrong in any
  frame in which that width changed. The thumb is placed by grow weights
  and is right at once (`core/zui_widgets/zui_widgets.zig:3931`).
- The appearance panel's rows rearrange by the last frame's room
  (`core/zui_appearance/zui_appearance.zig:407`), which is probably
  where the owner saw the dots move. A test comparing each tick's place
  frame by frame settles it.
- A scroll area has no gutter: its scrollbar now lies over the content.
  What still changed in the second frame was the room that a table, a
  code view, the tour's window and stage and the telemetry log leave for
  a bar once last frame's sizes say it overflows.
- Measured before that by `11-polish:95-shared-column-track` in the
  tour's Settings at five window sizes: a page that overflows is 24
  units wider in its first frame, before the gutter it then had
  appeared, in Appearance at 1440 × 900 and in Accessibility and
  Developer in smaller windows, and what grows on it narrows after; and
  in a window 900 wide some of the panel's controls move below their
  labels in the second frame. The columns of controls no longer move.
- Others that take a size from the frame before: the tab indicator
  (`core/zui_widgets/zui_widgets.zig:5283`), `choice` (`:5710`), toasts
  (`:6819`), the table
  (`core/zui_widgets_data/zui_widgets_data.zig:206`), the split pane
  (`:687`), the toolbar (`:795`), and the code view, sparkline, chart,
  timeline and node graph
  (`core/zui_widgets_views/zui_widgets_views.zig:175`, `:329`, `:449`,
  `:690`, `:825`).
- In the tour: `inspections.zig:535`, `harbour_map.zig:429`,
  `dashboard.zig:509`, `captain_portal.zig:793`, `schedule.zig:546`,
  `telemetry.zig:478` and `incidents.zig:380` under
  `apps/tour/src/screens/`.
- SPEC.md §6.7 already says that what adapts to its size should not read
  `rectOf`.

**Plan.**

- **A check first.** `zui_testing` opens every screen of the tour and
  every component's `glance` permutations, and lists each element with
  no animation that moves or changes size between the first frame and
  the third. The list goes in this file, and its length is the measure.
- **Place by share, not by size:** ticks, the indicator and a timeline's
  marks by fractions the layout resolves.
- **Room for a bar:** what keeps clear of a scrollbar does so from the
  first frame its view overflows.
- **Then the rest,** one by one: through
  `11-polish:95-shared-column-track` where the cause is a sibling's
  width, and an addition to the core only where no share or track can
  say it.

**Done when.**

- [x] the check finds nothing but the exceptions named below, on every
  screen and permutation, and stays in `test`
- [x] a tick's center is right in the first frame and in the frame of a
  width's change
- [x] `counts` within 2%
- [x] the owner's look at the tour, moving between screens

**Waits for** `16-defects:99-first-frame-placement` and
`11-polish:95-shared-column-track`.

**Spec.** §6.7, §8, §19.2.

**The first list.** `zui_testing.findLateMoves` compares a screen's
first frame with its second and its third, all drawn at one instant
without motion. At `bf9ca9aa` it listed 79,286 changes over the tour's
14 screens, each in two windows, at scales of 1 and 1.25, in both
directions, opened first and after another; and 21,918 over every
component's `glance` permutations at both scales. By screen, most were
the marks of plots and graphs:

| Screen | Changes | Mostly |
|---|---|---|
| Cargo flow | 30,772 | the node graph's nodes, edges and grid |
| Request a berth | 19,500 | the tide chart, the list of requests |
| Dashboard | 12,560 | the tide chart |
| Harbour map | 4,454 | the map, its panes, the page's width |
| Inspections | 3,500 | the grid's columns, the page's width |
| Clickable chaos | 3,064 | cards moved by room for a bar |
| Vessels, Manifests | 1,872 | the tables' columns, the toolbar |
| Voyage plan, Incidents | 1,792 | the delay's choice, the replay |
| Settings, Telemetry | 1,304 | rows named anew, the grid's chart |
| Schedule, Handbook | 384 | the tabs' indicator |

Among components: the scroll area, tabs, segmented control, slider,
menu, table, command palette, toolbar, timeline, code view, chart and
node graph.

**What remains,** each a named exception in
`apps/tour/src/late_moves_tests.zig` or `apps/review/src/tests.zig`,
which also fail when an exception is no longer needed:

- Every scrollbar and edge fade: it lies over the content, moves none of
  it, and is drawn once a frame has measured both.
- Placed by a size only a finished frame has: the marks of a chart
  (`dashboard.tide.chart`, `telemetry.grid_chart`,
  `captain.speed_chart`, `captain.tide_chart`, `preview.chart`), a node
  graph (`cargo_flow.canvas`, `preview.node_graph`) and
  `harbour_map.map`.
- A form chosen by the room: a toolbar's overflow (`manifests.toolbar`,
  `preview.toolbar`), the delay reason's `choice` and what stands below
  it (`captain.progress`), and how many ticks a timeline draws
  (`incidents.timeline`), whose places are right.
- Rows chosen by the view's size: the tables (`manifests.containers`,
  `vessels.table`), whose first frame declares rows for the whole
  window, one of them wide enough to widen a column; `inspections.grid`;
  and the code view's way back to the latest line (`preview.log`).
- The application's or a preview's own state: `status_bar` in Telemetry
  and Harbour map, whose feed is sent from the next frame;
  `inspections.side`, whose photograph starts to load when it is first
  shown; and `preview.command_palette`, which opens with an empty query
  its preview then fills.

**Status.** Done: built, and accepted by the owner on 2026-12-27. The
core gained `ui.padWhenOverflowing` and `ui.keepAsWideAs` (SPEC.md
§8.1), whose frame is sized twice only when a followed length changes. A
slider's ticks, a timeline's marks and the replay's approach stand by
shares; the indicator of tabs and segments is as wide as its tab; the
table, the code view, the tour's window, stage and telemetry log, and
the dropdown's list follow sizes; a menu's icons share a width track.
`counts` against `bf9ca9aa`: every scenario's instructions within 0.01%,
but the two message lookups' `endFrame`, two instructions more in 758
(0.26%). A chart and a toolbar drawn from their size in the first frame
would need content declared after layout, which is not planned. A
table's columns, found out of line on the way, are
`16-defects:119-table-columns-line-up`.
