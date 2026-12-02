## 12-font-system:05-bidirectional-and-complex — Bidirectional and complex scripts

Arabic, Hebrew and the Indic scripts are shaped and ordered correctly.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-12: The text rules forbid shaping.** `zui_glyphs.layOut` is a pen
  that adds one advance per codepoint in one font
  (`text/glyphs/src/layout.zig:53`). A renderer reaches fonts through
  `Fonts.advance(font, codepoint)` (`text/glyphs/src/fonts.zig:59`), and
  the font systems' conformance suite fails a glyph whose advance
  depends on its neighbours (`text/glyphs/src/conformance.zig:50`).
  `docs/roadmap/12-font-system/README.md` records "commands carry the
  text and its style, not glyphs". `zui_truetype` declares no
  `zuiSegment`.

**Plan.** Unicode's bidirectional algorithm, giving runs in visual order
for each line, and the shaping the complex scripts' tables ask for.

**Done when.**

- [ ] Unicode's bidirectional conformance file passes
- [ ] mixed Arabic and Latin lines draw, wrap, select and place a caret
  correctly
- [ ] shaping agrees with a reference shaper over a corpus for each
  script claimed

**Waits for** `12-font-system:04-shaping`.

**Spec.** §8.1, §9.2, §9.4.

**Status.** Not started.
