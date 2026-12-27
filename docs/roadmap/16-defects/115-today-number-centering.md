## 16-defects:115-today-number-centering — Today's number is in the middle of its day

The number of the calendar's marked day is not always in the middle of
the day down, most of all when the text is larger.

**Grounding** (at `504aafdc`, from the owner's review of the `Calendar`
previews named `today_*` on 2026-12-27; the cause read in the code, not
yet measured).

- `calendarTodayMark`
  (`core/zui_widgets_data/zui_widgets_data.zig:2040`) centers the number
  in a box of its own, inset from the day by the ring's width and gap on
  every side. Every other day's number is centered in the whole day
  (`:2035`).
- `calendarDaySide` (`core/zui_widgets/zui_widgets.zig:1771`) promises
  room for a line of body text in the day, not in the inset box, so at
  larger text the line is taller than that box.
- `Centering.of` (`core/src/layout.zig:1577`) centers only what fits:
  content that overflows by more than its rounding starts at the box's
  start, so the number hangs low.
- The alignment check (`11-polish:77-alignment-pass`) covers the
  calendar's previews and passed this.

**Plan.**

- First a failing test: today's number against a plain day's in the same
  week, for each look of `TodayMark`, at every text scale, spacing,
  border width and reference scale.
- Center the number in the day itself, as every other day's is, with the
  mark drawn behind it, so the two cannot differ.
- Find why the alignment check passed it, and make it report a label
  that overflows the box it is centered in.

**Done when.**

- [ ] a test finds today's number on the line of the other days' in its
  week, at each of those settings, alone, over a chosen day and in a
  range
- [ ] the alignment check reports the case as it is at `504aafdc`
- [ ] the owner's look at the `today_*` previews at larger text

**Waits for** nothing.

**Spec.** §18.8, §19.2.1.

**Status.** Not started.
