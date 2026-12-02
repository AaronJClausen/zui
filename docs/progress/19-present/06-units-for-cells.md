## 19-present:06-units-for-cells — Units a terminal can snap to

The core snaps to whatever a surface can address, a pixel or a cell.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-21: Cells are not a unit the core knows.** The terminal maps 8 ×
  16 layout units to a cell inside its own package
  (`renderers/terminal/src/root.zig:31`), and paints a cell when its
  center lies in a command's bounds
  (`renderers/terminal/src/cells.zig:27`). The core snaps to pixels
  only, with one scale for both axes (`core/src/emission.zig:410`,
  `snap`, and `:420`-`:439`, the lengths and line widths). The cell size
  has three sources: `default_cell_size`, `Text.cell_size` and
  `InputDecoder.cell_size` (`renderers/terminal/src/input.zig:18`).
  Every codepoint takes one cell (`text/glyphs/src/layout.zig:90`), and
  the screen assumes the cursor moved one column
  (`renderers/terminal/src/screen.zig:52`). A cell is a codepoint and
  two colors (`renderers/terminal/src/cells.zig:5`). The lines are as at
  `514fc48`, before this item.

**Plan.** The record's scale becomes one for each axis, so a terminal's
surface declares its cell as the step. Emission then snaps to cells as
it snaps to pixels, and its rule that a line is at least one step wide
gives a divider one cell. The cell size has one source.

**Done when.**

- [x] a one-unit divider and a thin scrollbar show in the terminal's
  test card
- [x] the terminal package holds no mapping of its own from units to
  cells
- [x] the box tree's instruction counts do not grow past CI's gate

**Waits for** `19-present:01-contract`.

**Spec.** §6.2, §13.2.

**Status.** Done. `FrameParams.scale` and
`RecordBuilder.HostParams.scale` are `[2]f32`, device steps per layout
unit on each axis; every host with square pixels gives both axes its
scale, and `Ui.pixelsPerUnit()` returns both. Emission snaps each axis
to its own step, and its lengths and line widths round on their axis, a
line at least one step thick, so a one-unit divider is one cell at a
terminal's scale and one unit at a pixel's
(`core/src/tests/frames.zig`). The wire writes both axes, at
`zui_wire.version` 2. The terminal's cell has one source,
`zui_terminal.scale`, `.{ 1.0 / 8.0, 1.0 / 16.0 }`: the host declares it
in its records, its viewport and pointer divided by the zoom; the
renderer paints the cells of the frame's scale and zoom; `Text`,
`glyph_placement` and `InputDecoder` read `units_per_cell` from it, and
`default_cell_size` and the `cell_size` fields are gone. A renderer
suite's harness may declare the scale its records carry, as the
terminal's does. The test card draws its hairlines as dividers and its
scroll box with `zui_widgets`' scrollbar, which `.shown = .always` keeps
shown, so each scene stays a function of its state; the reference's
images changed only at the thumb, and the terminal's snapshots gained
the thumb's column and a 15-cell divider. Measured with
`zig build counts -- --compare`: the box tree's 438142 instructions to
declare are 438148, and its 1268035 to end the frame 1268036. Left out:
a terminal still lays out one code point a cell
(`text/glyphs/src/layout.zig:90`,
`renderers/terminal/src/screen.zig:52`), and `zui.Surface` keeps one
scale.
