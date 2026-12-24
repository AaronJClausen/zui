## 11-polish:113-compact-terminal-text — Body text takes one row in a terminal

A terminal's rows are 16 units tall and a line of body text 24, so each
line takes two rows and screens are taller than they need to be. A
terminal's own text has one row a line, and so should ours.

**Grounding** (at `bff7bac8`, from `16-defects:93-systemic-snapping`,
asked for by the owner on 2026-12-23).

- A cell is 8 by 16 units (`renderers/terminal/src/cells.zig:7`). The
  default type scale's lines are 16 units for a caption, 20 for a label,
  24 for body, code and numeric text, 28 for a title and 32 for a
  headline (`core/zui_design/default_expected.zig`), and the layout
  rounds 24 units, a row and a half, to two rows. It used to alternate
  between one row and two.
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

**Done when.**

- [ ] a line of body, label, code or numeric text takes one row, and
  `smoke` in `renderers/terminal/` still finds no text on a border or a
  divider
- [ ] the dashboard fits 180 by 56 cells again, and no screen is taller
  than before `16-defects:93-systemic-snapping`
- [ ] every image of a grid of pixels is unchanged
- [ ] the owner approves the tour's dumps and the test card's snapshots

**Waits for** nothing.

**Spec.** §8.2, §9, §16.4.

**Status.** Not started.
