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

**Status.** Built, 2026-12-22; core's instruction counts are over 2% in
two places, and two suites are still to run, as below.

- `TextStyle.decoration` reaches every line's command, which indexes it
  in `Frame.textDecorations()`, the wire (its version is now 6, which
  sends those beside the commands) and the frame snapshots, and is in no
  measurement's key. `zui_truetype` reads each face's lines from `post`
  and `OS/2`, and a font system without `decorationMetrics` has them
  estimated.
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
- `Ui.TextStyle` is 32 bytes, 20 before decorations. What every text and
  command pays for is the size it was: `TextRecord` 64 bytes and
  `Ui.RenderCommand` 80 in the default context, which first grew to 76
  and 96. A frame's memory has room for a decoration a text, about 14
  bytes an element.
- **Instruction counts,** `2f72184d` against `54ba4c68`, on 2026-12-23:
  `draw/` is 1.4% and 2.3% lower. In `core/` two pass 2%: declaring 1000
  warm single-line texts, 102,675 to 105,680 (+2.9%), and 1000 labels'
  `endFrame`, 547,947 to 561,959 (+2.6%). Both came with `d0a5c96d`,
  which took the decoration out of each text's record and command: 3 and
  14 instructions a text, for 12 and 16 bytes less in each. Up to that
  commit every count was within 2%.
- Measured on Windows against the commit before it (`bench-compare`, 74
  rounds), no whole frame is slower, and declaring 1000 warm texts, 1000
  labels or 4096 interactive boxes takes the time it did. Three times
  are called slower: declaring 1000 new strings, 3.8% (0.7 µs);
  declaring the documents view, 3.7%, which is one 100 ns tick of the
  timer; and `init`, 3.8% (2.2 µs), which unused bytes of the same size
  in a frame's memory reproduce, with about 1 µs of it off the first
  frame.
- At first, declaring those boxes, which hold no text, took 15% longer.
  A `Context` was longer than a page and the grown command moved its
  fields, which put loads 4096 bytes from the stack's stores; a context
  is now under a kilobyte. Declaring texts took 5% to 7% longer for the
  grown record. The drawing stage's times are unchanged.
- **Not run:** `zig build smoke` in `hosts/native/` (a Wayland
  compositor); `test-host` in `hosts/web/`, whose check of the page's
  settings fails under this machine's dark mode and reduced motion, with
  this item or without. The other browser suites pass here in Chrome.
- The web client's `Text` (`hosts/web/src/text.zig`) gives its fonts'
  own lines too.
