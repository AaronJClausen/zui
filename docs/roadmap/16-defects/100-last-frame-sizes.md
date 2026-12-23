## 16-defects:100-last-frame-sizes — Nothing on a fresh screen moves a frame late

A slider's dots, a tab's indicator, a settings column and a scrollbar's
gutter are each placed from the frame before, so they are missing or
misplaced whenever a screen is first shown.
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
  (`core/zui_appearance/zui_appearance.zig:407`), on a page whose gutter
  appears in its second frame (`core/zui_widgets/zui_widgets.zig:4938`),
  which is probably where the owner saw the dots move. A test comparing
  each tick's place frame by frame settles it.
- Measured by `11-polish:95-shared-column-track` in the tour's Settings
  at five window sizes: a page that overflows is 24 units wider in its
  first frame, before its gutter appears, in Appearance at 1440 × 900
  and in Accessibility and Developer in smaller windows, and what grows
  on it narrows after; and in a window 900 wide some of the panel's
  controls move below their labels in the second frame. The columns of
  controls no longer move.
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
- **A steady gutter:** a scroll area reserves it from its first frame.
- **Then the rest,** one by one: through
  `11-polish:95-shared-column-track` where the cause is a sibling's
  width, and an addition to the core only where no share or track can
  say it.

**Done when.**

- [ ] the check finds nothing, on every screen and permutation, and
  stays in `test`
- [ ] a tick's center is right in the first frame and in the frame of a
  width's change
- [ ] `counts` within 2%
- [ ] the owner's look at the tour, moving between screens

**Waits for** `16-defects:99-first-frame-placement` and
`11-polish:95-shared-column-track`.

**Spec.** §6.7, §8, §19.2.

**Status.** Not started.
