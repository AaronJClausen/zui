## 11-polish:40-terminal-snapshots — Terminal snapshots

T3 of `docs/plans/test-card.md`: the terminal's cells of each scene,
committed and compared exactly.

**Grounding** (at `96cea1f`). `renderers/terminal/examples/dump.zig`
draws frames into cells without a terminal and prints their glyphs
(`Cells`); `renderers/terminal/examples/test_card.zig`'s `--dump` drew
every scene on one card, and CI checked it only for clean diagnostics
(`.github/workflows/ci.yml:295`).

**Plan.** `test-card -- --dump --check` compares every scene's cells,
glyphs and colors, with `apps/test_card/snapshots/<scene>.terminal.txt`,
printing the cells that differ and their region; `--approve` writes
them. Its CI step on Linux, Windows and macOS.

**Done when.** The check passes on all three OSes, and changing one
cell's color in the card fails it naming the cell and region.

**Waits for** `11-polish:39-frame-snapshots`.

**Spec.** §20.1.

**Status.** Done, in one commit. `zui_terminal.writeSnapshot` writes a
`CellBuffer` as text: its glyphs framed in `|`, a row a line, then each
row's backgrounds and the foregrounds of its glyphs as runs of columns
(a blank's foreground is not drawn, so not kept; a cell has no
attributes). `readSnapshot` reads it back, `cellsLookAlike` compares two
cells as a terminal shows them, and `writeSnapshotDifferences` names
each differing cell's column, row, region and colors, all in
`renderers/terminal/src/snapshot.zig` with its tests. The test card's
`--dump --check` draws each scene from a card and context of its own,
held for `settling_frames`, and compares it with
`apps/test_card/snapshots/<scene>.terminal.txt`, read at run time from
the directory the build step passes in `--snapshots` when `--check` or
`--approve` is given; `--dump --approve` writes them, and
`matchesApprovedSnapshot` checks one scene, for
`11-polish:42-scripted-input`. The six snapshots are 4.6 to 5.1 KB each.
Here the check passes in all six scenes with clean diagnostics, and the
blue of the eighth grey of the `swatches` ramp raised by one fails it in
every scene, naming columns 41 and 42 of row 5 in `swatches`, `#777777`
approved and `#777778` drawn. CI's terminal job runs `--dump --check` on
Linux, Windows and macOS, and it passed on all three at `ac99650`.
