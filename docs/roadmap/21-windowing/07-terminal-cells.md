## 21-windowing:07-terminal-cells — The terminal's cells

A terminal draws text of any script in the right columns, with the
attributes and colors it has.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-21: Cells are not a unit the core knows.** The terminal maps 8 ×
  16 layout units to a cell inside its own package
  (`renderers/terminal/src/root.zig:27`), and paints a cell when its
  center lies in a command's bounds
  (`renderers/terminal/src/cells.zig:27`). The core snaps to pixels only
  (`core/src/emission.zig:287`). The cell size has three sources. Every
  codepoint takes one cell (`text/glyphs/src/layout.zig:90`), and the
  screen assumes the cursor moved one column
  (`renderers/terminal/src/screen.zig:52`). A cell is a codepoint and
  two colors (`renderers/terminal/src/cells.zig:5`).

**Plan.** A cell holds a grapheme cluster, its width, its attributes and
a link. The host learns what the terminal can do by asking it, and
colors are lowered to what it has. Partial blocks draw what is thinner
than a cell. The decoder reads the fuller keyboard and mouse protocols
where they are offered.

**Done when.**

- [ ] a row with wide characters, emoji and combining marks stays
  aligned, in the snapshots
- [ ] the tour is legible in 16 colors, in 256 and in true color
- [ ] bold, italic, underline and a link are drawn where a style asks
- [ ] a key's release and its full modifiers arrive on a terminal that
  reports them

**Waits for** `19-present:06-units-for-cells`,
`12-font-system:04-shaping`, `16-defects:04-terminal-host`.

**Spec.** §9.4, §16.4.

**Status.** Not started.
