## 16-defects:84-mirrored-tour — Right to left mirrors the tour's layout, its text and its hit regions together

Choosing right to left in the tour changes almost nothing. The one
change seen is wrong: a segmented control's sliding indicator moves to
the opposite end while its labels and hit regions stay where they were,
so the selection shows on one option and a click lands on another.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- The tour's setting is `settings.direction`
  (`apps/tour/src/screens/settings.zig:167`), which queues an
  `EnvironmentChange{ .direction = .right_to_left }`
  (`apps/tour/src/tests.zig:555`).
- Stage 6 built right-to-left layout in the core
  (`docs/progress/06-text-and-layout/`); `zui_widgets` reads
  `ui.environment().direction` in places, as the time picker does for
  its arrow keys (`core/zui_widgets_data/zui_widgets_data.zig:1795`).
- `segmented` (`core/zui_widgets/zui_widgets.zig:4995`) places its
  indicator by arithmetic of its own, which mirrors, while its segments
  are laid out by the core, which does not, here.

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

**Status.** Not started.
