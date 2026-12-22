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

- [x] an underlined and a struck line are drawn by the reference and
  every backend at the font's own position, approved in the test card
- [x] a wrapped link is underlined on each of its lines
- [x] the terminal draws both as attributes

**Waits for** nothing.

**Spec.** §9.1, §9.4, §13.1.

**Status.** Built, 2026-12-22; it waits for the checks below, which need
another machine.

- `TextStyle.decoration` reaches every line's command, the wire (its
  version is now 5) and the frame snapshots, and is in no measurement's
  key. `zui_truetype` reads each face's lines from `post` and `OS/2`,
  and a font system without `decorationMetrics` has them estimated.
- The reference draws both lines at the font's own position on each
  wrapped line at scales of 1, 1.25, 1.5 and 2
  (`draw/src/frame_tests.zig`). An undecorated text makes the same
  primitives as before: the images of the six earlier scenes are
  unchanged.
- The terminal draws them as attributes, an underline in its own color.
- `zui_widgets`' link is an underlined text, and wraps. Rich text will
  adopt it when it is built (`11-polish:31-rich-text-reordering`).
- The owner approved the test card's seventh scene, `decorated`
  (`apps/test_card/snapshots/decorated.*`), on 2026-12-22. Direct3D 12
  and Vulkan match its image on Windows within the reference's
  tolerances.
- **Not measured:** the instruction counts. `Ui.TextStyle` grew from 20
  to 32 bytes and `Ui.RenderCommand` from 80 to 96 in the default
  context. `zig build counts -- --json <file>` at the commit before this
  item's first, then `zig build counts -- --compare <file>`, in `core/`
  and `draw/`, on Linux with Valgrind.
- Measured on Windows against the commit before it (`bench-compare`, 76
  rounds): declaring 1000 texts takes 5% longer and their whole frame
  the same time within the 2% band. Declaring 4096 interactive boxes,
  which hold no text, takes 15% longer and their whole frame the same
  time; 12 unused bytes added to the earlier `TextStyle` do the same, so
  it is where the frame's arrays fall in memory. The drawing stage's
  times are unchanged.
- **Not run:** `zig build smoke` in `hosts/native/` (a Wayland
  compositor); `zig build conformance` in `gpu/gl/` and `gpu/vulkan/`,
  and again with `ZUI_HOST_BACKEND=x11` (a Wayland compositor and an X
  server); `test-host` in `hosts/web/`, whose check of the page's
  settings fails under this machine's dark mode and reduced motion, with
  this item or without. The other browser suites pass here in Chrome.
- The web client's `Text` (`hosts/web/src/text.zig`) gives its fonts'
  own lines too.
