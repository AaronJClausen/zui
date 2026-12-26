## 12-font-system:08-sizes-and-families — A text size is the em

A size from CSS, Figma or a platform's font settings means the same in
zui: `TextStyle.size` is the font's em.

**The choice.** The owner settled open decision 9 on 2026-12-26
(`docs/roadmap/decisions.md`, *Made*): sizes are the em, everywhere and
in one change. The rest of the decision, families and weights, is
`12-font-system:10-font-families` and
`12-font-system:11-fonts-by-purpose`, and this item no longer holds it.

**Grounding** (at `7223f470`, the capability test of 2026-12-16, an
agent's rebuild in zui of a web page's animated sign-in
(`zui-effect-capability-test`, a sibling of this repository; its
`notes/zui-friction.md` has each finding's detail)).

- **A size is not the em.** `TextStyle.size` is in layout units
  (`core/src/style.zig:1130`) and a font is scaled so that its
  `ascent - descent` is that size (`text/glyphs/src/fonts.zig:8`,
  `scaleFor` at `:22`); CSS, Figma and every platform scale the em.
  Every size taken from the page came out about 27% small: the agent
  read each font's `hhea` box by hand (Noto Sans 1.362 em, JetBrains
  Mono 1.32, Liberation Sans 1.117) into a `Face.sizeOf(css_pixels)`.
- **The design's roles do not see it:** SPEC.md §18.6 sizes every role
  so the body face's x-height is the design's, so role sizes match
  across faces; only raw sizes, and a size an application or a host
  gives (`ui_font`'s size "in layout units", SPEC.md:988), carry the
  basis.

**Measured,** on 2026-12-23 at `bccd9643` on the owner's Omarchy machine
(i9-10900K, normal mode, not benchmarking; Zig 0.16.0; Debug builds;
other builds running). Every number is a count, a size in bytes or a
pixel count, so none depends on timing. The throwaway edits were
reverted; none is committed.

*What 14 means.* From each bundled face's `head`, `hhea` and `OS/2`
tables, read by a standard-library script (zui reads `hhea`; every line
gap is 0):

| Face | Units per em | hhea ascent, descent | Box: (a − d) / em | 14 today is an em of | x-height per em | per box |
|---|---|---|---|---|---|---|
| Atkinson Hyperlegible, 4 files | 1000 | 950, −290 | 1.240 | 11.29 | 0.496 | 0.400 |
| Comic Neue, 2 files | 1000 | 900, −250 | 1.150 | 12.17 | 0.487 | 0.424 |
| Liberation Mono | 2048 | 1705, −615 | 1.133 | 12.36 | 0.528 | 0.466 |
| Tabler Icons subset | 1000 | 900, −100 | 1.000 | 14.00 | none | none |

The capability test's faces, from its notes, have boxes of 1.362 (Noto
Sans), 1.32 (JetBrains Mono) and 1.117 (Liberation Sans). After the em,
14 is 14 in every face: Atkinson's grows 24%, Comic Neue's 15%,
Liberation Mono's 13%, the icon font's not at all. Two more facts follow
from the code. A text with no `line_height` is `size` tall today
(`FontMetrics.lineHeight`) and `box × size` tall after, as CSS's
`normal`, so a raw size changes its layout as well as its glyphs. And
the bundled faces' x-heights are 16% apart per box and 8% per em, so the
em alone brings them closer wherever no `Design.type.faces` is given,
which is every application in the repository: the test card's caption is
`16 / 1.2²` = 11.11 in every face (`rest.pixels.txt`).

*How many raw sizes.* `rg` over `*.zig` for `\.size = `, kept where the
line or three lines either side hold `.font`, `.color`, `.wrap`,
`.letter_spacing`, `.line_height`, `.alignment`, `TextStyle`,
`ui.text(`, `zuiMeasure` or `MeasureKey`, minus `ui_font` (122 lines),
then read by hand. A size passed through a parameter is missed. Roles
reach text through `text_styles.get(` about 110 times, unchanged.

| Place | Count |
|---|---|
| Hand-written in products, examples and benchmarks | 38: `core/bench/scenes.zig` 16, `hosts/native/examples` 14, `hosts/web` 3, `apps/tour` 3, `apps/review` 1, `core/zui_testing/renderer_conformance.zig` 1 |
| The tour's `Tone.size()` | 6 (`apps/tour/src/shared.zig:293`), with 7 `* text_scale` sites |
| Tests and font-system keys | 50: 29 `MeasureKey` or `zuiMeasure` literals, 21 style literals |
| Role sizes pinned as data | 20 (`core/zui_design/default_expected.zig`) |
| Designs' `body_size` and `x_height` | 21 pairs: 18 themes, the default, 2 in `examples/samples/settings/personalities.zig` |
| Documents | 35: 34 in `docs/feature-tour.md` (its HTML repeats them), 1 in `text/README.md` |
| `plugins/`, `scaffold/`, `examples/template/`, other samples | 0: they use roles |
| Derived from a role or a variable | 14, which follow the role |

So 44 numbers in code and 35 in documents are the basis's, 50 in tests
move with it, and 21 designs and 20 pinned values are re-derived. Three
designs state an operating system's own em, libadwaita's 14.67, Breeze's
13.33 and Fluent's 14, and write their `x_height` in the box ("Segoe UI
at 14: 1024 / (2210 + 514) em"); drawn today in Atkinson they are 19%
smaller than their sources. Constants in the box's units also move:
`lineHeightFor`'s breakpoints 14 and 40 (`zui_design.zig:1048`),
`trackingFor`'s 12, 16 and 32 (`:1055`) and `average_character_width` of
0.5 behind `Tokens.measure` (`:1016`).

*Do the test card's images move under the em?* A little. The throwaway
gave `FontMetrics` a `units_per_em` (from `head`) that `scaleFor`
divides by, and `textStyleIn` each role's size divided by its face's box
(1.24, 1.1328 for Liberation Mono), keeping its line height and tracking
from the old size. `zig build test-exactness` in `draw/` passed before
and failed after. A script decoding both PNGs compared
`zig build approve`'s output with the approved images (640 × 384 =
245,760 pixels a scene; a pixel's difference is its largest channel):

| Scene | Pixels that differ | Share | Mean | Over 16 | Largest |
|---|---|---|---|---|---|
| rest | 15,174 | 6.17% | 5.2 | 507 | 72 |
| hovered | 15,269 | 6.21% | 5.2 | 506 | 72 |
| pressed | 15,271 | 6.21% | 5.1 | 508 | 72 |
| focused | 15,286 | 6.22% | 5.2 | 513 | 194 |
| dialog | 14,739 | 6.00% | 3.8 | 390 | 53 |
| scrolled | 15,384 | 6.26% | 5.2 | 513 | 194 |
| decorated | 14,593 | 5.94% | 5.2 | 490 | 194 |

The cause, by the code and the arithmetic below and not by a second
edit, is the atlas: it rasterizes at `round(size × pixels_per_unit)`
whole pixels (`pixel_grid.zig:15`), which under the em rounds the em,
not the box. The six role sizes rasterize at ems of 9, 11, 13, 15, 19
and 27 where they were 8.87, 10.48, 12.90, 15.32, 18.55 and 26.61: up to
0.5 pixel of em, 4.5% at caption. Layout and positions do not move. So
"images unchanged where roles drew them" holds to about 6% of a scene's
pixels and not to the pixel: the card's seven PNGs and seven
`.pixels.txt` (each text line prints its `size=`) are re-approved. I did
not run `apps/test_card`'s own snapshot test or the terminal's cells.

*`ui_font`'s size.* All three systems report an em.

| System | What it reports | In zui today |
|---|---|---|
| GTK, GNOME's `font-name` | a Pango description, "Adwaita Sans 11": points of the em | `uiFontFromPangoDescription` × 96 / 72 = 14.67 |
| Windows, `lfMessageFont.lfHeight` | negative: the character height, the em; positive: the cell, ascent plus descent | `messageFont` takes `@abs(height)`: a cell would be read as an em |
| The browser | none reported (SPEC.md §7.2's table); CSS `font-size` is the em | nothing |

Only `UiFont.lineHeight` reads it, `size × 4/3` for a wheel's line
(`core/src/input.zig:905`), a ratio of an em. So `ui_font.size` stays as
it is under the em, and under the box would need `size × box` in each
host. The Windows host should convert a positive height with the face's
internal leading.

**Plan.** In one change, so that two meanings of a size never coexist on
`main`:

1. `FontMetrics` gains `units_per_em`, read from `head`; `scaleFor`,
   `FaceMetrics` and `xHeightPerSize` divide by it. A text with no
   `line_height` is then its box times its size tall, as CSS's `normal`.
2. The designs' 21 pairs of `body_size` and `x_height`, the 20 pinned
   role sizes and the constants in the box's units (`lineHeightFor`,
   `trackingFor`, `average_character_width`) are derived again, so roles
   look as before.
3. The raw sizes in code and documents become the nearest whole em,
   within 6% of the size drawn before.
4. The Windows host converts a positive `lfHeight`, a cell's height,
   with the face's internal leading.
5. The test card's seven images are shown to the owner and approved
   again: the atlas rounds the em to whole pixels where it rounded the
   box, which moves about 6% of their pixels.

**Done when.**

- [x] open decision 9 is settled by the owner and recorded under *Made*
- [x] SPEC.md says what was chosen, and its §22 entry is gone
- [ ] a size of 14 draws Liberation Sans at the size Chromium does for
  `14px`, within a pixel, in a test
- [ ] a glyph from a second face at the same size has the first's em, in
  a test
- [ ] no raw size in code, samples or guides is in the box's units
- [ ] the owner has approved the test card's seven images

**Waits for** nothing.

**Spec.** §7.2, §9.1, §9.4, §18.6.

**Status.** Not started: decision 9 made on 2026-12-26, on the
measurements above. Next, the plan's one change.
