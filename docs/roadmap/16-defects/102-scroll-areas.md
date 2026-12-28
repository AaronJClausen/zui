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
- The title bar and the status bar are at least about 730 units wide, so
  in a narrower window the whole body was as wide as they are, and what
  lay past the window's edge had no way to it, the stage's own scroll
  included (`apps/tour/src/tour.zig`, found while building this).
- The data table already has both axes and both bars
  (`core/zui_widgets_data/zui_widgets_data.zig:216`).
- The Inspections grid draws a track of its own
  (`apps/tour/src/screens/inspections.zig:867`).

**Plan.** Every area has the one bar of `16-defects:101-scrollbar-look`,
which lies over the content's edge, takes no space and takes the pointer
across 24 units there, so there is no gutter and no narrow look to
choose between. The rule, which goes in the widgets' guide too: text
read or worked in at length, and a small control at a row's end, keep
clear of the bar, by `scrollbarRoom` and by the strip's 24; a row that
is a control across its whole width runs beneath it.

| Place | What it gets |
|---|---|
| the window, narrower than its bars | a sideways scroll, with a bar |
| the stage | a bar sideways |
| Dashboard's, Settings' and the captain's form's pages; the Handbook's guides and settings | their controls at the right edge clear of the strip |
| Manifests' and Vessels' tables; the engine log; the telemetry log | a bar on both axes, and the last row able to scroll clear of the sideways one |
| the Inspections grid; the Schedule's timeline | the widget's bar, the grid's own track deleted |
| Dashboard's activity; the vessel's history; every `openScrollingCard`; Telemetry's, Inspections' and Cargo's sides; the Schedule's lists; the dues panels | a bar, where today there is none |
| the rail; the performance panel; the harbour panel; the captain's requests, route, progress and side; Manifests' tree and properties; the time picker's list; the inspector | checked, and changed only where the bar covers a small control or text |

- `codeView` gains the sideways bar.
- `33-adaptive` later rearranges these screens for narrow windows. This
  item makes what exists reachable, and rearranges nothing.

**Done when.**

- [x] a sweep of every screen at 480, 640 and 800 units wide finds each
  focusable element and text reachable by scrolling, and a bar on each
  axis that overflows
- [ ] no area scrolls without a bar, but where its call site says why
- [ ] the owner's look at each place in the table

**Waits for** `16-defects:101-scrollbar-look`.

**Spec.** §8.3, §19.2.

**Status.** Built; the owner's look remains, and two areas in zui's
modules, below.

*Done.* `Shell.scrollPane` and `Shell.scrollingCard` (`kit.zig`) open a
pane with a bar on each axis it scrolls, and every pane of the tour that
had none is one; `openScrollingCard` and the Inspections grid's own
track are gone. The window scrolls sideways when narrower than its bars.
The controls and texts the bar covered are cleared by the strip's 24 or
by `scrollbarRoom`, each of those `16-defects:101-scrollbar-look` listed
but the rail's rows, which run beneath it. The telemetry log scrolls
both ways, as wide as the longest line kept. `codeView` has a bar along
its bottom, beside the gutter, and room beneath its last line; it is as
wide as the widest line it has shown, since it does not measure the
lines out of view.

*Measured.* `apps/tour/src/reach_tests.zig` declares every screen, and
the sections, tabs and selections inside them, at 480, 640 and 800 units
wide and 700 and 620 high, and finds every focusable element and text
within reach, a bar on each axis that overflows, and no small control
beneath a vertical strip nor text beneath its bar. It passes. It leaves
out what is panned to, the vessels on the map and the nodes of the cargo
graph, and the status bar's one line on paused telemetry, whose call
site says why it has no bar. Below about 600 high, Manifests is taller
than the window, whose height nothing scrolls.

*Remains.*

- The owner's look at each place in the table.
- The time picker's list (`core/zui_widgets_data/`) and the inspector
  (`core/zui_debug/`) scroll with no bar, and neither says why, so the
  second box is not ticked. Every area of the tour meets it.
- A table's last row in view still lies beneath its sideways strip, and
  its rows still end 24 short of the edge rather than `scrollbarRoom`
  (`core/zui_widgets_data/zui_widgets_data.zig`, `table`).
- The times beneath a `timeline` reach about 5 units past its box; the
  Schedule pads its last row for them.
- The room for a sideways strip is read from the last frame's
  rectangles, so it comes a frame after the overflow.
