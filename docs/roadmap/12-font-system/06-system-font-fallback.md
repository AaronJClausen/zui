## 12-font-system:06-system-font-fallback — Fallback and the system's fonts

A character no named font has is still drawn, and an application can use
what is installed.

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
- **F-14: The font parser is C that trusts its input.**
  `text/truetype/src/face.zig` binds stb_truetype, which checks no
  bounds; the web host loads fonts that arrive at run time and says so
  (`hosts/web/src/text.zig:31`). A collection's tables are read at
  offsets relative to the wrong start (`text/truetype/src/face.zig:81`,
  `:179`), and only its first face loads. A `Text` holds eight fonts
  (`text/truetype/src/root.zig:26`). Rasterizing is unhinted coverage
  with no subpixel offset (`text/truetype/src/face.zig:130`).
- **A page's fonts cannot be named** (the capability test of 2026-12-16,
  `zui-effect-capability-test`, `notes/zui-friction.md`): a web page's
  "Inter, sans-serif" had to be found by hand and its file copied into
  the app, and `✕`, `·` and `→` were drawn only because the mono font
  loaded for other text happened to carry them.

**Plan.** A chain of faces for each family
(`12-font-system:10-font-families`), tried for each cluster. The
system's fonts found by the host, as a service, each taking the weight
nearest to the one asked for and reporting it. Color glyphs. No fixed
count of fonts.

**Done when.**

- [ ] text mixing scripts and emoji draws with no missing-glyph box
  where any installed font has the glyph
- [ ] an application lists and loads the system's fonts on Windows and
  Linux, and resolves a CSS-style list of family names to the face a
  browser would choose there
- [ ] color emoji are drawn by every backend and the reference

**Waits for** `12-font-system:03-runs-and-atlas`,
`12-font-system:10-font-families`.

**Spec.** §9.4, §16.3.

**Status.** Not started.
