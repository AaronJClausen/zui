## 11-polish:82-sibling-input-sizes — Controls side by side share a width, and keep it

Inputs in one container, such as a column of settings, should take
widths alike where they reasonably can, and above all keep their width
from frame to frame.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `labeledRowWith` (`core/zui_widgets/zui_widgets.zig:3388`, used
  through the tour's Settings, `apps/tour/src/screens/settings.zig`)
  lays each control out at its own natural width.
- The core's layout (`core/src/layout.zig`, SPEC.md §8) has no way for a
  container to give a column of children one width: no grid or shared
  track, only each child's own `Sizing`, of which `Sizing.fitPreferring`
  is the nearest.

**Plan.** A way for a container to align its controls' widths: each
column of controls takes the widest's natural width, within limits, so a
dropdown, a stepper and a segmented control in one list line up; and a
control's width is its widest state's
(`11-polish:79-steady-dropdown-width` for dropdowns), so a change of
value moves nothing. Built on the core's layout where it can be, in
`zui_widgets` otherwise.

**Done when.**

- [x] a test finds the controls of a settings list ending on one edge,
  and none of them changing width as each value changes
- [x] the tour's Settings shows it, accepted by the owner

**Waits for** `11-polish:79-steady-dropdown-width`,
`11-polish:81-choice-by-count`, `11-polish:95-shared-column-track`.

**Spec.** §8, §19.2.

**Status.** Done; the owner accepted the tour's Settings on 2026-12-24.
`11-polish:95-shared-column-track` is built: `controlColumn`'s slots
share a width track, so they end on one edge from the first frame, and
what follows says how it was before. On 2026-12-18 the owner found the
controls ending on one edge, but moving there a frame after the page
appears, since the column learns its width from the frame before; the
owner chose a shared track in the layout, with any control free to keep
a width of its own. What was built and asked for review: in Profile,
Appearance's Display, Notifications, Units and time, Simulation,
Performance and Developer's stress tests, each group's controls ending
on one edge, and no control moving as its value changes (the zoom's
percentage, a segment chosen). Built in `zui_widgets`, not the core's
layout: `controlColumn` returns a `ControlColumn` whose `row` opens a
labeled row and a slot `fitPreferring` the widest control's width in the
last frame, kept in `ui.state`, the control at its end, and `endRow`
closes it; `room` is the width beside the labels, which the tour passes
to each `choice`. A segment is now as wide as the wider of its selected
and unselected looks. Containers that do not opt in lay out as before.
The test is `core/zui_widgets`' "a control column ends its rows'
controls on one edge, and none changes width as its value changes".
Controls that grow (sliders, text fields) are given widths of their own
in a column; the controls take their own width at the column's end
rather than stretching to it, which the owner may want otherwise. The
widgets guide names `controlColumn`.
