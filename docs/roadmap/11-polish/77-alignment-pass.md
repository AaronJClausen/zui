## 11-polish:77-alignment-pass — Every part aligned at every setting

Some controls' contents sit off their obvious best place, and which ones
depends on the settings. A pass over every component, at every zoom,
text size, spacing and direction, finds each place where an alignment
that has one clean answer falls short of it, and fixes it.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- The number stepper's signs are off center
  (`16-defects:81-stepper-glyph-centering`); the owner expects more of
  the kind, unlisted.
- The calendar's previous and next buttons (`zui_widgets_data.zig`,
  `calendarNavigation`) draw the text glyphs `<` and `>` (`look.glyph`)
  centered by their line box, not through `Widgets.icon`, so their ink
  is off center as the stepper's was. `zui.design.Icon` has
  `chevron_right` but no `chevron_left`, so the fix adds that icon and
  its `zui_icons.tabler` entry, then draws both arrows with
  `Widgets.icon`. The other single-symbol buttons of `zui_widgets_data`
  (the dropdown, tree and sort indicators, the drop zone arrow) already
  draw through `Widgets.icon`.
- The calendar's day numbers sit below the middle of their days, most of
  them too far from the day's top, centered by their line box rather
  than their ink (the owner's review of the `Calendar` previews on
  2026-12-18); every part of the calendar is in the pass.
- `zui_design.permutations` (`core/zui_design/permutations.zig:268`)
  already walks a component's axes, `spacing`, `text_scale` and
  `direction` among them, for the review; the audit (`11-polish`'s
  design system) checks contrast and targets, not alignment.
- The captain's delay report puts a date at the top of its row beside a
  taller time input (`16-defects:108-date-beside-time`); the check would
  have found it, and finds others like it.

**Plan.**

- **An alignment check** in `zui_design`'s audit: within a component, a
  lone label or icon centered in a box by its ink, baselines of
  neighbours in a row equal, the start edges of a column's labels equal,
  and the insets of a part equal on opposite sides where the part's
  style gives them equal, each within half a device pixel.
- **Run it** over every component's permutations, and over the tour's
  screens at 100%, 150% and 200% zoom, every text size, every spacing
  and both directions; list each failure in this file before fixing it.
- **Fix** each, in the part's style or the widget, never by a nudge for
  one setting.

**Done when.**

- [ ] the audit reports misalignment, with a test of a deliberately
  misaligned component
- [ ] every component's `glance` permutations and the tour's screens
  pass it at every setting listed
- [ ] the owner has gone over the review's sheets and found none left

**Waits for** `16-defects:81-stepper-glyph-centering`,
`16-defects:84-mirrored-tour`, `16-defects:85-steady-snapping` and
`16-defects:93-systemic-snapping`, whose fixes the pass would otherwise
measure around.

**Spec.** §18.5, §18.8, §19.2.

**Status.** Not started.
