## 11-polish:81-choice-by-count — A choice of few options is a segmented control

Many settings with two to four options are dropdowns. A choice should be
a segmented control unless it has five or more options, or labels too
long for the segments to fit, or segments that would look out of balance
beside narrower controls in the same place.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `zui_appearance`'s `segments`
  (`core/zui_appearance/zui_appearance.zig:467`) chose between
  `segmented` and `dropdown` by an `as_dropdown` it was passed.
- The tour wrote its own: `settings.zig` used `dropdown` for the
  scenario, speed, delivery and units (`:248`, `:256`, `:384`, `:434`)
  and `segmented` for others.

**Plan.**

- **A rule, once:** a `choice` in `zui_widgets` that draws a segmented
  control for four options or fewer whose labels fit at their measured
  width, and a dropdown otherwise; whether five or six is the limit, the
  owner decides in the review. Beside siblings that are all narrower, it
  is a dropdown, unless those siblings break the rule themselves.
- **Use it** in `zui_appearance` and through the tour, the template's
  parts and the guides in `plugins/zui/`.

**Done when.**

- [ ] tests of `choice` at each count, at long labels and in a narrow
  column
- [ ] no screen of the tour shows a dropdown of four options or fewer
  that fit as segments
- [ ] the guides name `choice` where they name either control

**Waits for** `11-polish:79-steady-dropdown-width`.

**Spec.** §19.2, §19.17.

**Status.** Built, waiting on the owner's review of the tour's Settings
page: whether four, five or six options is the limit
(`zui_widgets.choice_most_segments`, 4 now; at 5 the Speed row becomes
segments), at a wide and a narrow window.

- `choice` (an enum) and `choiceIndex` (a `*usize` and labels) in
  `zui_widgets`: segments when the count is at most `most_segments` and
  the widest-of-both-states width of the segments, with separators and
  groove padding, is at most `room`; else a dropdown, taking `width` and
  `wraps_label`. Only labels, count and room decide, never the
  selection, so the form holds as the choice changes. A null `room` is
  what the viewport leaves on the side the control grows toward from its
  last rectangle (so unknown on the first frame, which draws segments).
  `segmented` was split so `choiceIndex` shares its drawing
  (`segmentsOf`); `DropdownEnumOptions` gained `wraps_label`.
- `zui_appearance`'s `few` settings go through `choice`: a row's
  arrangement logic is unchanged (its room is unlimited beside and
  below, the row's width in the compact form), so a setting with more
  than four values, such as `face` with every typeface, is now a
  dropdown.
- The tour: Settings' scenario, speed, delivery (a row each) and units
  use `choiceIndex`; its role, layout direction, map rendering, readout,
  the harbour map's style, the captain portal's cargo and delay reason
  and the inspections filter use `choice`; the cargo flow's berth, the
  schedule's berth and the captain's vessel use `choiceIndex`, so they
  are dropdowns at their counts. The title bar's port switcher and the
  banner's Scenario dropdown stay dropdowns: they sit in chrome rows
  whose neighbours the choice cannot see. The keyboard test of Settings
  steps the delivery and unit segments with the arrow key that is
  forward in the page's mirrored direction.
- Tests in `core/zui_widgets/inputs_tests.zig`: counts 2 to 7 with every
  selection, `most_segments` of 6, long labels in a given room, a narrow
  column, a viewport-given room, clicks, and `choiceIndex` at 0 to 5
  labels. `core/tests/instantiate.zig` exercises both forms. SPEC.md
  §19.2 and §19.17, the feature tour, the widgets guide and the tour's
  README say so.
- **Not built:** beside siblings that are all narrower a choice is not a
  dropdown, since the layout does not report siblings' widths;
  `11-polish:82-sibling-input-sizes` aligns widths. The template has no
  option choice (its screen menu is navigation, and its reply is a radio
  group), so it is unchanged.
