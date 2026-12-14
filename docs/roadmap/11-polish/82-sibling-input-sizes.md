## 11-polish:82-sibling-input-sizes — Controls side by side share a width, and keep it

Inputs in one container, such as a column of settings, should take
widths alike where they reasonably can, and above all keep their width
from frame to frame.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- `labeledRowWith` (used at `apps/tour/src/screens/settings.zig:166`)
  lays each control out at its own natural width.

**Plan.** A way for a container to align its controls' widths: each
column of controls takes the widest's natural width, within limits, so a
dropdown, a stepper and a segmented control in one list line up; and a
control's width is its widest state's
(`11-polish:79-steady-dropdown-width` for dropdowns), so a change of
value moves nothing. Built on the core's layout where it can be, in
`zui_widgets` otherwise.

**Done when.**

- [ ] a test finds the controls of a settings list ending on one edge,
  and none of them changing width as each value changes
- [ ] the tour's Settings shows it, accepted by the owner

**Waits for** `11-polish:79-steady-dropdown-width`,
`11-polish:81-choice-by-count`.

**Spec.** §8, §19.2.

**Status.** Not started.
