## 16-defects:118-label-overflow — A label fits the box that centers it

A label that a control centers has room for its line at every text size,
so it sits in the middle and not a pixel or two low.

**Grounding** (found on 2026-12-27 by the check that
`16-defects:115-today-number-centering` added).

- The layout centers only content that fits; a longer label starts where
  the box's room does (`Centering.of`, `core/src/layout.zig`), so it
  hangs low by half of what does not fit.
- `zui_testing.findMisplacements` reports such a label as `overflow`. In
  the review, at larger text: `Avatar` and `AvatarStack`, whose initials
  outgrow the circle; the `Calendar`'s days, 0.4 to 0.8 of a pixel short
  of their number's line and its ink 1 to 1.5 pixels off; the
  `TimePicker`'s separator, 32 units in a room of 24. `CodeView`'s rows
  are about 4 pixels short at every text size.
- In the tour: the avatar's initials on every screen at larger text, and
  the labels of buttons and chips on many ("Undo", "Next unsorted",
  "View options", "Grid"), some at the regular size.
- The review's sweep lets those five components pass by name
  (`with_overflowing_labels`, `apps/review/src/tests.zig`), and the
  tour's leaves the kind out (`apps/tour/src/misplacement_tests.zig`).

**Plan.** Measure each case first: a control whose room is short of its
line takes its height from the line, as the design's sizes do; padding
that `centeredText` adds around a line counts as part of it. Weigh
against that a lone label that overflows evenly on both sides, decided
in the layout, which would mend every case at once and an application's
own.

**Done when.**

- [ ] `with_overflowing_labels` is gone, the tour's sweep leaves no kind
  out, and both pass
- [ ] no control grows at regular text without the owner's look

**Waits for** `11-polish:112-padded-text`, which makes a padded label
one element.

**Spec.** §8.2, §18.5, §18.8.

**Status.** Not started.
