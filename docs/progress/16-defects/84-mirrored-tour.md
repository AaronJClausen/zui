## 16-defects:84-mirrored-tour — Right to left mirrors the tour's layout, its text and its hit regions together

Choosing right to left in the tour changes almost nothing. The one
change seen is wrong: a segmented control's sliding indicator moves to
the opposite end while its labels and hit regions stay where they were,
so the selection shows on one option and a click lands on another.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- The tour's setting is `settings.direction`
  (`apps/tour/src/screens/settings.zig:167`), which queues an
  `EnvironmentChange{ .direction = .right_to_left }`
  (`apps/tour/src/tests.zig:555`). The tour's root declares
  `.mirrored = tour.messages.mirrored()` (`apps/tour/src/tour.zig:386`),
  `.yes` or `.no` by the language, never `.inherit`, so the
  environment's direction never reaches the tour's layout.
- Stage 6 built right-to-left layout in the core
  (`docs/progress/06-text-and-layout/`); `zui_widgets` reads
  `ui.environment().direction` in places, as the time picker does for
  its arrow keys (`timeSegmentKeys`,
  `core/zui_widgets_data/zui_widgets_data.zig:1793`).
- `segmented` (`core/zui_widgets/zui_widgets.zig:4995`) places its
  indicator by arithmetic of its own, which mirrors, while its segments
  are laid out by the core, which does not, here: `slidingIndicator`
  (`core/zui_widgets/zui_widgets.zig:4740` at `96311c97`) and
  `rovingChoice` read `ui.environment().direction`, as fourteen places
  in `zui_widgets` and `zui_widgets_data` did, rather than the mirroring
  of the element they are declared in.

**Plan.**

- Find why the environment's direction does not reach layout: whether
  the tour, `zui_app` or the core drops it, or the core mirrors only
  where an element asks.
- Mirror every row, alignment, padding and floating offset by the
  direction, once, in the core, and remove the widgets' own mirroring
  where it double-counts, the segmented control's first.
- Keep what must not mirror unmirrored: numbers, media controls, charts'
  time axes, the clock.

**Done when.**

- [ ] a `zui_testing` test of each tour screen in right to left finds
  every row's children in reverse order and each segmented control's
  indicator under the segment that is selected and hit
- [ ] `zui_design.permutations`' `direction = .right_to_left` axis draws
  mirrored in the review, its images approved by the owner

**Waits for** nothing.

**Spec.** §7.2, §8, §19.2.

**Status.** Done: the owner accepted the right-to-left menus, dropdowns
and popovers on 2026-12-21, opening from their opener's right corner;
counts within 2% and `bench-compare` calling no change. The owner's
further asks went to `11-polish:102-overlay-motion-origin` and
`11-polish:103-overlay-fallback-placement`. The owner accepted the other
180 right-to-left permutations on 2026-12-18, and flagged in
`zui_themes.fluent`'s review that a menu, a dropdown's list and a
popover still opened from their opener's left corner, so they ran off
the stage's right edge. The cause was a double count: the core reflects
a floating element across its target where its parent mirrors, and the
overlays' placement (`placeBeside`, and `placeAtPoint` for a context
menu) already chose the mirrored corner and side in physical terms, so
the core turned them back. That placement now hands the core the
reflection of its physical placement (`Beside.unmirrored`: anchor and
attach point reflected, the horizontal offset and slide negated), so a
menu and a popover line up with their opener's right edge and run left,
`leading` and `trailing` beside it swap, and a context menu runs left
from the pointer, flipping right where the left has no room. A
dropdown's list, which the core already mirrored, now also moves along
the window's side to stay inside it, in either direction. Earlier in
this item: the core already mirrored rows, alignments, paddings and
floating offsets once, by `mirrored`; what was wrong was that the tour's
root overrode the environment with the language's direction, and that
widgets steered by the environment's `direction` rather than the
element's. The core gained `ui.mirrored()`, the open element's mirroring
as layout will resolve it (a walk up the open stack, paid only by the
widgets that ask), and every widget that read the environment's
direction reads it instead; the sliding indicator's arithmetic does not
double-count, since the core reflects its offset from the start side.
The tour keeps `settings.layout_direction`, null following the language,
which its root and the setting both use. A clock's face and a number
stepper's number and unit are `.mirrored = .no`; the charts already
were. Tests: in `core/zui_widgets/overlays_tests.zig`, a menu, a
dropdown's list and a popover open below their opener from its left
corner left to right and from its right right to left, and move along
the window's side to stay inside it in both directions; right to left a
popover's leading side is the right; a context menu opens leftward from
the pointer, and rightward where the left has no room; each failed
before the fix. The tour's every screen right to left, rows in reverse
by `zui_testing.frame_queries.rowOutOfOrder` and each segmented
control's thumb under its checked segment; the setting mirroring the
tour, a click on the thumb keeping the choice; the segmented control by
the element's mirroring against the environment's; `ui.mirrored()`; the
clock face and the number stepper unmirrored. `counts` at the previous
slice: no scenario changed, the box tree's declare 441 762 and endFrame
1 268 034 instructions, as before.

Counts against the run's start, 7155f084, with the whole run landed:
within 2% in core and draw, the largest +0.51% (`depth 64`'s declare),
the box tree's declare −0.81% and endFrame +0.46%.
