## 16-defects:107-time-columns-look — The time columns belong to their field

In a time input, the options not chosen are square blocks whatever the
corner settings say, and the columns have no edge or room of their own,
so they look pushed into the form.

**Where it is wrong.** At the source: `slidingColumn` in `zui_widgets`
and `timeColumns` in `zui_widgets_data`.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- Rows not chosen are dimmed by a veil with square corners
  (`core/zui_widgets/zui_widgets.zig:4700`) in the color of a popup's
  surface (`:2555`), while the field beneath is `surface_sunken`
  (`:2945`), so the veils show as blocks.
- The field has no outline and no vertical padding
  (`core/zui_widgets_data/zui_widgets_data.zig:2393`), so its columns
  run into its top and bottom edges.
- The captain's delay report shows it
  (`apps/tour/src/screens/captain_portal.zig:801`). The `typed` mode's
  list also has rows with no container of their own
  (`zui_widgets_data.zig:2506`); which of the two the owner meant is
  asked with the first images.
- The owner accepted every mode of `11-polish:89-time-entry` on
  2026-12-18; this opens that look again at the owner's request.
  `11-polish:80-dropdown-window` shares `slidingColumn`; the owner
  accepted its look on 2026-12-27.

**Plan.**

- `SlidingColumnOptions` names the surface it lies on, the popup's by
  default, and `timeColumns` passes its field's.
- A veil takes the option's corners, or the text fades in place of a
  veil where the audit allows its contrast.
- The field has padding from the spacing tokens, and its middle lens is
  concentric with it.
- The `typed` list is a container as every other list is.

**To settle.** An outline around the field: planned, padding and the
sunken surface alone, as text fields have no outline at rest.

**Done when.**

- [ ] a test finds each veil's color equal to the surface beneath it in
  every scheme
- [ ] no child crosses the field's corner at any corner size, shape or
  spacing
- [ ] the owner's look at `TimePicker`'s permutations in the review, and
  at the delay report

**Waits for** nothing.

**Spec.** §18.7, §19.2.

**Status.** Not started.
