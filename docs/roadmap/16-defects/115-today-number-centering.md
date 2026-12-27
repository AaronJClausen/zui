## 16-defects:115-today-number-centering — Today's number is in the middle of its day

The number of the calendar's marked day is not always in the middle of
the day down, most of all when the text is larger.

**Grounding** (at `504aafdc`, from the owner's review of the `Calendar`
previews named `today_*` on 2026-12-27; the cause read in the code, not
yet measured).

- `calendarTodayMark`
  (`core/zui_widgets_data/zui_widgets_data.zig:2040`) centered the
  number in a box of its own, inset from the day by the ring's width and
  gap on every side. Every other day's number is centered in the whole
  day (`:2035`). Measured at `504aafdc`: the number hung low from the
  first larger text, at 150%.
- `calendarDaySide` (`core/zui_widgets/zui_widgets.zig:1771`) promises
  room for a line of body text in the day, not in the inset box, so at
  larger text the line is taller than that box.
- `Centering.of` (`core/src/layout.zig:1577`) centers only what fits:
  content that overflows by more than its rounding starts at the box's
  start, so the number hangs low.
- The alignment check (`11-polish:77-alignment-pass`) covers the
  calendar's previews and passed this. Found: `around` in
  `core/zui_testing/misplacement.zig` read content that overflows its
  box as not centered at all, since its insets differ, and judged
  nothing. `centeredText` pads the line in a box of its own, so the
  overflowing content was that padded box, not the text.

**Plan.**

- First a failing test: today's number against a plain day's in the same
  week, for each look of `TodayMark`, at every text scale, spacing,
  border width and reference scale.
- Center the number in the day itself, as every other day's is, with the
  mark drawn behind it, so the two cannot differ.
- Find why the alignment check passed it, and make it report a label
  that overflows the box it is centered in.

**Done when.**

- [x] a test finds today's number on the line of the other days' in its
  week, at each of those settings, alone, over a chosen day and in a
  range
- [x] the alignment check reports the case as it is at `504aafdc`
- [ ] the owner's look at the `today_*` previews at larger text

**Waits for** nothing.

**Spec.** §18.8, §19.2.1.

**Status.** Built; the owner's look is left.

- `calendarTodayMark` now draws the ring and fill as a floating box on
  the day, in order at `z` 0 before the number, with `capture` off and
  `clip` at its target, and returns the number's text style. The number
  is centered in the whole day by `centeredText`, as every day's is. The
  mark keeps its inset, corners and colors, and the existing today tests
  pass.
- New test in `core/zui_widgets_data/tests.zig`: today's number against
  a plain day's in its week, by the text command's top and height, at
  each look, border width, spacing, text scale and `reference_scales`,
  alone, over a chosen day, in a range and at its end. It failed at
  `504aafdc` (the first failure, at 150% text and scale 1, was 254
  against 252) and passes now.
- `findMisplacements` reports a label too large for the box that centers
  it, as `centering`, and as `ink` where an ink finder is given. A label
  is a text, or undrawn boxes that each hold only a label, as the
  padding of `centeredText` makes. Ellipsis, scrolled and clipped
  content is not reported. New test "a label larger than the box that
  centers it is misplaced" in `core/zui_testing/tests.zig` builds the
  arrangement with the box drawn and not, and with padding around the
  text. With the calendar as it was at `504aafdc`, the review's
  alignment test reported 2378 findings in the calendar's previews
  against 584 now.
- SPEC.md §18.8's audit bullet names the new finding.
- Remaining: the owner's look at the `today_*` previews at larger text.
  The new check also reports other cases, which fail the review's and
  the tour's alignment tests until they are fixed; they are listed in
  the report of the run, not fixed here: the review's `Avatar`,
  `AvatarStack`, the rest of the `Calendar`'s days, `TimePicker`'s
  separator and `CodeView`'s rows at larger text, and in the tour an
  avatar's initials and many buttons' labels at larger text.
