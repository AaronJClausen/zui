## 12-font-system:04-shaping — Shaping

Text in Latin, Greek and Cyrillic is set as its fonts intend, and every
script breaks into lines.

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

**Plan.** Kerning, ligatures and mark placement from the fonts' own
tables. Grapheme clusters and line-break opportunities from Unicode's
rules, as the default segmentation.

**Done when.**

- [ ] kerned pairs and ligatures are drawn, in the reference's snapshots
- [ ] a caret moves by grapheme cluster
- [ ] CJK and Thai text wraps
- [ ] Unicode's conformance files for segmentation and line breaking
  pass

**Waits for** `12-font-system:03-runs-and-atlas`.

**Spec.** §9.2, §9.4.

**Status.** Not started.
