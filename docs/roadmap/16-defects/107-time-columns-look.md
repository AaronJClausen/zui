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

- [x] a test finds each veil's color equal to the surface beneath it in
  every scheme
- [x] no child crosses the field's corner at any corner size, shape or
  spacing
- [ ] the owner's look at `TimePicker`'s permutations in the review, and
  at the delay report

**Waits for** nothing.

**Spec.** §18.7, §19.2.

**Status.** Built. The owner accepted `TimePicker`'s permutations in the
review on 2026-12-28; the typed list, which they do not show open, and
the delay report remain.

- `SlidingColumnOptions.bed`, a `ColumnBed` (surface, corners and the
  room between them; `ColumnBed.within(style)` takes them from a part's
  style), names what the column lies in. Null keeps a dropdown's window
  as it was: the dump of every command of the window in each treatment,
  and of a column on its own, is identical before and after.
- With a bed, the veils are drawn in the bed's surface, and the column,
  its lens and its veils take the bed's corners less the gap at the
  corner's 45° point (the larger of the two insets, as the context's
  nested corners take it), never below square. The veil stays a veil
  over the text, as the contrast audit needs.
- `.time_field` now pads `.s` across and `.xs` down, a pair the spacing
  tables already hold, so the typed and stepping fields keep their `.s`
  and read no vertical padding. `timeColumns` pads its field by the
  whole of it, so the field is 2 * `.xs` taller than its columns: 8
  units at the default spacing (4 compact, 12 roomy), 188 for 180. The
  delay report's portal tests still pass: it fits.
- The field's corners are the control's held clear of the columns'
  rectangle (`radiusClearing` of the two insets). `.control` parts are
  not enclosing parts, so neither the design's clamp nor the context's
  concentric corners reached them; `ColumnBed.within` does the clamp, in
  a context with nested corners and without.
- No outline at rest: the part has none, and none was added.
- The `typed` list lies in a panel (`<list>.panel`) drawn with
  `dropdown_popup`'s background, border, corners and padding, which a
  context with nested corners encloses as it does a dropdown's list.
- No `TimePicker` preview was added: the open list needs a click, which
  no preview makes, and both column previews already show the field. The
  tests open it.
- Tests: in `zui_widgets`, a window dropdown's veils are the popup's
  color over square corners in every scheme, and a column in a bed takes
  the bed's surface and concentric corners at four radii, three shapes
  and three insets; in `zui_widgets_data`, the veils of the columns are
  their field's color in every scheme and both hour cycles, no child
  crosses the corner of the field or of the list's panel at every corner
  size, shape, spacing and two text scales, with and without nested
  corners, the field's corners are concentric with the hour column's,
  and the list's panel has a dropdown list's padding.
  `padding_tests.zig` no longer names `.time_field` as padded on one
  axis.
- Measured: no change to the budgets. `zig build test-unit-2`,
  `test-unit-3`, `check` in core, the review's
  `designed equal or aligned` and the tour's `crosses its container`,
  portal and delay tests pass.
- Remains: the owner's look at the permutations and at the delay report;
  if the field wants more room, `.time_field`'s `.y` is the one value to
  raise. `docs/feature-tour.*` and `plugins/zui/` are not touched
  (`ColumnBed` is new public API for the orchestrator to place).
