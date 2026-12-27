## 11-polish:113-compact-terminal-text — Body text takes one row in a terminal

A terminal's rows are 16 units tall and a line of body text 24, so each
line takes two rows and screens are taller than they need to be. A
terminal's own text has one row a line, and so should ours.

**Grounding** (at `bff7bac8`, from `16-defects:93-systemic-snapping`,
asked for by the owner on 2026-12-23).

- A cell is 8 by 16 units (`units_per_cell` in
  `renderers/terminal/src/cells.zig`). The default type scale's lines
  are 16 units for a caption, 20 for a label, 24 for body, code and
  numeric text, 28 for a title and 32 for a headline
  (`core/zui_design/default_expected.zig`), and the layout rounds 24
  units, a row and a half, to two rows. It used to alternate between one
  row and two.
- On 180 by 56 cells the dashboard went from 52 rows to 57 and scrolls,
  the schedule from 34 to 40, the incidents from 38 to 43 and the voyage
  plan from 42 to 50 (the table in `16-defects:93-systemic-snapping`).
- On the cargo flow each small progress bar sits a row below its label,
  the inspections show five photographs across, not six, and the test
  card at rest no longer shows "row 4" and "This line is longer than".

**Plan.** Compare, over the tour's dumps in every design, a line height
of one row for every text whose glyphs fill one row, set where the
terminal's fonts are measured, with a type scale and spacing of the
terminal's own, chosen as a density is. A terminal draws every size of
text one cell tall, so a line needs no more than a row; the space
between lines and controls is then the layout's gaps alone. Whichever is
chosen, a paragraph reads as one, and controls keep the rows their
borders need.

**What was built.** The core's change is one line: among a terminal's
cells the layout takes a line of text for one row, whatever its style's
`line_height` declares (SPEC.md §8.2, §9.1).

- **Where the plan was wrong.** The height a font measures is not what a
  line takes: a style's `line_height` replaces it in
  `core/src/text.zig`, and every design's type scale declares one. So
  the rule could not be set where the terminal's fonts are measured.
- **The comparison,** 13 screens in 19 designs. A row for every line and
  a type scale of 16-unit lines, its spaces over 16 units rounded down
  to whole rows, took the same rows on every screen of the table below
  and drew 208 of 247 dumps alike. With each design's compact spacing
  too, the incidents took 40 rows and the voyage plan 41, and the
  dashboard still 56. The type scale also needs every application to
  tell the design it is among cells, which the core knows.
- **The rows left were the screens' own.** Among cells only: the
  dashboard's berths are a row each with no gap, and its bottom panels
  13 rows, not 15; the incident's replay is in two groups without gaps
  and its approach 3 rows, not 5; the voyage plan's speed chart is 8
  rows, not 9, its line color's hint under its title; the harbour map
  starts a row higher.
- **The cargo flow's bars** are its nodes' ports. A port was centered in
  its row of 28 units, two cells, and its name drawn in the first of
  them. `zui_widgets_views` now puts a port in its name's cell, and
  `portOnCanvas` gives the screen's own edges the same place.

Rows down to the last text, in the default design; no other design is
over the target either. The harbour map, the cargo flow and telemetry
fill their 56 rows, and the others were dumped at 90, so that nothing
scrolls away:

| Screen | Before `16-defects:93-systemic-snapping` | Before this | One row a line | Now |
|---|---|---|---|---|
| dashboard | 52 | 57 | 56 | 52 |
| schedule | 34 | 39 | 34 | 34 |
| harbour map | 51 | 52 | 52 | 51 |
| cargo flow | 47 | 46 | 46 | 46 |
| telemetry | 53 | 52 | 52 | 52 |
| incidents | 38 | 43 | 43 | 38 |
| settings | 33 | 30 | 29 | 29 |
| handbook | 36 | 39 | 35 | 35 |
| request a berth | 43 | 44 | 42 | 42 |
| voyage plan | 42 | 49 | 44 | 42 |

**Done when.**

- [x] a line of body, label, code or numeric text takes one row, and
  `smoke` in `renderers/terminal/` still finds no text on a border or a
  divider
- [x] the dashboard fits 180 by 56 cells again, and no screen is taller
  than before `16-defects:93-systemic-snapping`
- [x] every image of a grid of pixels is unchanged
- [ ] the owner approves the tour's dumps and the test card's snapshots

**Waits for** nothing.

**Spec.** §8.2, §9, §16.4.

**Status.** Built; what remains is the owner's look at the tour's dumps
and the test card's terminal snapshots, and the orchestrator's gate. A
line takes one row in every design, and no screen is taller than before
`16-defects:93-systemic-snapping` (the table above).
`core/src/tests/snapping.zig` holds the lines of a caption, a label,
body, code and numeric text and a headline to a row among cells and to
their declared height on a grid of pixels, and `zui_widgets_views`'
tests a port to its name's row. The test card's seven terminal snapshots
are approved again: at rest it shows "row 4" and "This line is longer
than". None of its images of a grid of pixels changed.
`standTextsInTheirRows` in `core/src/layout.zig`, which moves a text
whose line is several rows tall, now finds none and can go; it is left
while other work is in the core.
