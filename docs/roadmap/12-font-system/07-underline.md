## 12-font-system:07-underline — Underlined and struck text

A text style may underline or strike its text, as a link, a misspelling
or a deleted line asks, at the position and thickness its font gives.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`), which floats a
1-pixel box under a link's text).

- `TextStyleWith` has no decoration (`core/src/style.zig:919`).
- `zui_truetype` reads no `post` or `OS/2` table for an underline's or a
  strikeout's position (`text/truetype/src/sfnt.zig`).
- The terminal's cells plan underline separately
  (`21-windowing:07-terminal-cells`).

**Plan.** `TextStyle.decoration`, none, underline or strike, with an
optional color and thickness; its position and thickness come from the
font's tables through the text contract, scaled to the size. The scene
builder draws it as rectangles under each line's run, broken around
descenders only if the font system says where they are; the terminal
sets the cell attribute. The link widget and rich text adopt it.

**Done when.**

- [ ] an underlined and a struck line are drawn by the reference and
  every backend at the font's own position, approved in the test card
- [ ] a wrapped link is underlined on each of its lines
- [ ] the terminal draws both as attributes

**Waits for** nothing.

**Spec.** §9.1, §9.4, §13.1.

**Status.** Not started.
