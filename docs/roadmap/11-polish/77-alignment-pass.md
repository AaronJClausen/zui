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

- [x] the audit reports misalignment, with a test of a deliberately
  misaligned component
- [x] every component's `glance` permutations and the tour's screens
  pass it at every setting listed
- [ ] the owner has gone over the review's sheets and found none left

**Waits for** `16-defects:81-stepper-glyph-centering`,
`16-defects:84-mirrored-tour`, `16-defects:85-steady-snapping` and
`16-defects:93-systemic-snapping`, whose fixes the pass would otherwise
measure around.

**Spec.** §18.5, §18.8, §19.2.

**What the check found,** listed before anything was mended. A component
is counted once for each permutation, spacing, text size, direction and
scale it failed at; a tour screen likewise.

- **A label centered by its line box, not its ink, across:** the
  calendar's days and headings 247, the clock 76, the place clocks 56,
  the avatar stack 29, the button 22, the dialog 21, the popover 16, the
  avatar 15, the icon button 14, the tooltip 13, the badge 12, the code
  view's level tags 12, the chip 11, the async image and the empty state
  8 each, the search field 6, the command palette 3, and 2 to 7 on each
  tour screen.
- **The same, down:** the calendar's day numbers 31, the button, the
  dialog and the icon button 8 each, the popover 7, the menu and the
  tooltip 5 each, the command palette, the empty state and the text
  field 3 each, the chip 2, the avatar, the code view and the navigation
  list 1 each; the harbour map 6, the berth request 4, the dashboard 3,
  the clicker and telemetry 2 each, incidents, settings and the voyage
  plan 1 each.
- **Neighbors in a row on two baselines,** each centered by its own line
  box: the table's numbers beside its text 104, the navigation list's
  shortcuts 46, the menu's 40, the property grid's names and values 20,
  the number stepper's number and unit 11, and 30 to 97 on each tour
  screen, most of them a readout beside its label.
- **Start edges of a column's labels:** the group box 16, the labeled
  row and the property grid 12 each, the text field 8. Most were not
  faults: the check had read a card, or a label's own ink, as a control.
- **A row's middles:** the voyage plan 4, the date beside the taller
  time, 72 pixels apart (`16-defects:108-date-beside-time`).

Mending these showed more, each a height or a width the part had not
made room for:

- the table's rows were too low for a number on its text's baseline at
  compact spacing and larger text;
- the code view's gutter, the node graph's rows and the cargo flow's
  labels and curves had sizes that fall between device pixels;
- the title bar was fixed at 48 units and the schedule's front box at
  its text's height, so larger text ran over;
- an avatar's initials at large text filled its circle;
- the space before the first row shown of a list of millions of rows
  lost its precision, and the rows moved by 5 pixels;
- the text field's error icon and its message shared a row by their
  tops, on two middles;
- a turned chevron came to rest between two pixels and was blurred.

**The mends.**

- **One helper centers every label and icon.**
  `zui_widgets.centeredText` pads a line so that its ink is in the
  middle: letters and digits from the top of a capital to the baseline,
  a sign by its own shape, and an icon by the square its font draws it
  on, since its designer has balanced it there. Measuring an icon by its
  outline raised the minus sign and the chevrons off their neighbors'
  middle.
- **The baseline wins** wherever a label has a neighbor on its row, and
  a smaller text is then not in the middle by its own ink:
  `zui_widgets.textOnBaseline` stands it on the first one's line. These
  are the unit of a readout and of a number stepper, and a readout's
  value where `ReadoutOptions.beside` names the text beside it; a
  table's numbers; the shortcuts of menus, tooltips and the navigation
  list, and its counts; a text field's trailing text; the status bar's
  texts; the property grid's text values; the matched letters of a
  command; the colon between a time's segments; the code view's line
  numbers; the dots of a folded breadcrumb trail; and the tour's
  captions beside a readout, a heading or a row's label.
- **A height that holds text is worked out from it,**
  `heightOnBaseline`, and rounded to whole device pixels, `wholeSteps`,
  where rows repeat.
- **A chevron at rest is an icon of its own,** and is turned only while
  it moves.
- **The date and the time of the delay report** are centered on their
  row. No other picker of `apps/` or `examples/` shares a row that does
  not center it.

**What it looks at.** The components at compact, comfortable and roomy,
at text scales 1, 1.5 and 2; the tour at its five spacings and every
text size; both in both directions and at scales 1, 1.25, 1.5 and 2. The
two sweeps take about 40 s together, with their compiles. A part cut off
by scrolling is passed over, and so is text whose font system does not
say where its ink is.

**What it costs.** Instructions of a whole settled frame of the tour,
declared, laid out and emitted in ReleaseFast with the bundled font,
before the pass, as first built, and now:

| Screen | Before | First built | Now | Elements |
|---|---|---|---|---|
| dashboard | 981,528 | 1,145,373 | 1,072,235, +9% | 1,161 to 1,262 |
| cargo flow | 1,602,905 | 1,892,418 | 1,737,032, +8% | 1,364 to 1,498 |
| berth request | 855,814 | 1,069,037 | 962,943, +13% | 963 to 1,066 |
| vessels | 534,337 | 885,005 | 702,356, +31% | 460 to 663 |
| handbook | 274,984 | 457,153 | 365,441, +33% | 200 to 281 |

- As first built, each text measured a capital's outline and decoded its
  own letters several times over. The capital's height is now the font's
  own, and the last glyph's place comes from the line's cached width.
- What is left is mostly the element each padded text is wrapped in,
  which `11-polish:112-padded-text` would do without. `counts` does not
  show any of it, since its font system does not say where ink is.

**Status.** In progress. The check is in the audit and finds nothing in
any component or tour screen at any setting above. 302 of the review's
559 images differ from those before it and
`16-defects:93-systemic-snapping`, 15 of them new, and wait for the
owner, whose look at the review's sheets is what remains.
