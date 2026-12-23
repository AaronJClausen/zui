## 16-defects:102-scroll-areas — Everything can be reached in a narrow window, by a fitting scrollbar

In a narrow window, content runs off the side with no way to it, or with
no sign that there is one; and some panes have a bar that covers what
they show. Every scroll area gets the axes it needs and the look that
suits its place.

**Where it is wrong.** Both. The code view has no sideways bar at the
source; the stage and the panes that scroll without a bar are the tour's
call sites.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The tour's stage scrolls sideways with no bar and no fade
  (`apps/tour/src/tour.zig:440`), and most screens rely on it when
  narrow, their columns being of fixed widths.
- `codeView` scrolls sideways and shows only a vertical bar
  (`core/zui_widgets_views/zui_widgets_views.zig:210`). The telemetry
  log does not wrap and scrolls only vertically, so long lines are cut
  (`apps/tour/src/screens/telemetry.zig:512`).
- The data table already has both axes and both bars
  (`core/zui_widgets_data/zui_widgets_data.zig:216`).
- The Inspections grid draws a track of its own
  (`apps/tour/src/screens/inspections.zig:867`).

**Plan.** The rule, which goes in the widgets' guide too: content that
is read or worked in at length has a gutter, so nothing covers it; a
side pane, a list in a card or a popover has the narrow look.

| Place | Look |
|---|---|
| the stage | gutter, sideways |
| Dashboard's, Settings' and the captain's form's pages; the Handbook's guides and settings | gutter |
| Manifests' and Vessels' tables; the engine log; the telemetry log | gutter, both axes |
| the Inspections grid; the Schedule's timeline | gutter, the grid's own track deleted |
| the rail; the performance panel; the harbour panel; the captain's requests, route, progress and side | narrow |
| Dashboard's activity; the vessel's history; every `openScrollingCard`; Telemetry's, Inspections' and Cargo's sides; the Schedule's lists; the dues panels | narrow, where today there is none |
| Manifests' tree and properties; the time picker's list; the inspector | narrow |

- `codeView` gains the sideways bar.
- `33-adaptive` later rearranges these screens for narrow windows. This
  item makes what exists reachable, and rearranges nothing.

**Done when.**

- [ ] a sweep of every screen at 480, 640 and 800 units wide finds each
  focusable element and text reachable by scrolling, and a bar on each
  axis that overflows
- [ ] no area scrolls without a bar, but where its call site says why
- [ ] the owner's look at each place in the table

**Waits for** `16-defects:101-scrollbar-look`.

**Spec.** §8.3, §19.2.

**Status.** Not started.
