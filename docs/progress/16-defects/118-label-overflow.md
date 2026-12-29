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

- [x] `with_overflowing_labels` is gone, the tour's sweep leaves no kind
  out, and both pass
- [x] no control grows at regular text without the owner's look

**Waits for** `11-polish:112-padded-text`, which makes a padded label
one element.

**Spec.** §8.2, §18.5, §18.8.

**Measured.** What each label lacked, before any change:

| Label | Short of its room | At regular text |
|---|---|---|
| the tour's avatar initials | up to 1.7 pixels at each end | yes |
| `Avatar` and `AvatarStack` | 0.5 to 1 unit at each end, 4 for large initials | no |
| `CodeView`'s rows | 1.8 units at each end, 2.7 at 150% | yes |
| `Calendar`'s days | under a pixel | no |
| the tour's buttons and chips, compact | under a pixel | no |
| `TimePicker`'s step buttons | a line of 32 or more units in 24 | no |

The `TimePicker`'s case was the signs of its four step buttons, not the
separator between its columns.

**The two remedies.**

- **A, the control takes its height from its line.** It costs no
  instructions, but the avatars and the code view's rows would grow at
  regular text, by the space that centers their ink though the ink
  itself fits, and an application's own labels would stay low.
- **B, the layout centers a lone label over what it overflows.** It
  changes no size and mends an application's labels too. It costs a
  branch for each parent that centers and an exception in the invariant
  that children start inside their parent's content box, which the owner
  allowed on 2026-12-28.

B is built, and A only for the step buttons, whose sign's whole line did
not fit at larger text. B is for a child alone in its parent: tried for
each child of a row, it moved the captions of the schedule's front
warning and not the readouts beside them, off one baseline by 2 pixels.

**Status.** Done: built, and accepted by the owner with every component
in the review on 2026-12-28.

- One rule, `centersOverflowingLabel` in `core/src/layout.zig`, says
  which labels these are for the layout and for the safety sweep, which
  still fails a label that overflows unevenly. `findMisplacements` finds
  an evenly overflowing label in the middle and reports `overflow` for
  one that is not, such as a label beside a mark in a box too short.
- A step button is as tall as its sign's line, and 24 units at regular
  text as before.
- A code view that tags levels keeps its lines where they were. Its tag
  is a drawn box about 26 units tall in a row of 24, so it starts at the
  row's top, and its lines and numbers with it; centering the numbers
  alone put them a pixel above their lines. These rows still hang about
  a unit low. Holding the tag to the row's 24 units would center them,
  but changes the tag at regular text, which needs the owner's look.
- Tests: a long label at scales 1, 1.25, 1.5 and 2, along and across the
  flow, mirrored and not, in a wrapper and in a centered group; what
  still starts where its space does; the invariant kept and broken;
  every control's height at regular text at the five spacings, as at
  `8d5b13af`; the step buttons at four text scales; a code view's lines
  against their numbers. The review's and the tour's sweeps leave
  nothing out and find nothing, with the safety sweep on.
- `zig build counts` against `8d5b13af`, for `endFrame`; `declare` does
  not change, and no other scene changes by more than 0.04%:

| Scene | Change |
|---|---|
| depth 64, alone, with 10 idle sources, with 10 `zui_async` sources | +0.33% |
| 1000 message lookups, with an int or without (2 instructions) | +0.26% |
| documents view | +0.25%, at 1.25 +0.07% |
| 4096 boxes, plain or static-styled | +0.23%, at 1.25 none |
| 4096 interactive boxes, idle, pressed or clicked | +0.15% |
