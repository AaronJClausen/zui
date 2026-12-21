## 11-polish:94-toggles-at-the-end — A toggle sits at the end of its line

A toggle in a column of controls is centered in it, so a lone toggle
floats in the middle of the space its siblings set. A toggle reads as
the end of its line: it belongs against the column's far edge in the
layout's direction, padded from it as from the other sides.

**Grounding** (at `06bfdf8d`, from the owner's review of the
right-to-left permutations on 2026-12-18).

- `toggle` (`core/zui_widgets/zui_widgets.zig:6042`) sizes to its track;
  the row or column it sits in places it.
- The tour's Settings and `zui_appearance` lay a setting's control in
  `controlColumn` (`:3561`, `11-polish:82-sibling-input-sizes`), whose
  controls share a width; a toggle, narrower than the others, is
  centered in that width (`apps/tour/src/screens/settings.zig:456`,
  `core/zui_appearance/zui_appearance.zig:585`).

**Plan.**

- In a control column, a labeled row or a grid cell, a toggle aligns to
  the end of its line in the layout's direction (the right left to
  right, the left right to left), keeping the same padding from the
  container's edges as its siblings; on its own, and among other
  toggles, the same.
- An application may still align it otherwise.
- Check `11-polish:77-alignment-pass`'s rules agree.

**Done when.**

- [ ] a test finds a toggle's end edge on its column's end, less the
  padding, in both directions, alone and beside wider controls
- [ ] the tour's Settings judged by the owner

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Built; waiting on the owner's look at the tour's Settings.

A toggle drawn alone (empty `content`) now opens a growing wrapper whose
`child_alignment.x` is `ToggleOptions.alignment` (`.end` by default,
mirrored in right to left), so it ends its line wherever its container
gives it room: in a `controlColumn` row (already at the slot's end,
unchanged), a `labeledRowWith` row (it followed the label before), a
`zui_appearance` row and a property row of `zui_widgets_data`. The tour
and `zui_appearance` needed no change. A toggle with a `content` label
is unchanged, and `.alignment = .start` or `.center` places a lone one
otherwise. `11-polish:77-alignment-pass`'s rules (centered ink, equal
baselines, equal insets, equal start edges of a column's labels) do not
touch where a control sits on its line, so they agree.

Pinned by two tests in `core/zui_widgets/inputs_tests.zig`: "a toggle
drawn alone sits against the end of its line, less the padding, alone
and in a labeled row, in both directions" (also `.start` and a labeled
toggle), and "a toggle in a control column ends on the edge of the wider
controls beside it, in both directions".

Waiting on the owner: the tour's Settings (Performance toggles) and the
appearance panel, in both directions.
