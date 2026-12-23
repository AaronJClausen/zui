## 12-font-system:08-sizes-and-families — What a text size means, and families

A size from CSS, Figma or a platform's font settings means the same in
zui, and an application names a typeface by family and weight, with
fallbacks, rather than a font file for each.

**How to take it.** This item settles open decision 9 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Its first slice needs no decision: read what is cited here, measure what
the options below ask to be measured, and write the options into this
file, each with its cost, what it replaces and what it rules out. Then
stop and put them to the owner. Nothing below the first slice starts
until the owner chooses; the choice is then recorded under *Made*, the
open decision and its SPEC.md §22 entry removed, and the plan below
rewritten to what was chosen.

**Grounding** (at `7223f470`, the capability test of 2026-12-16, an
agent's rebuild in zui of a web page's animated sign-in with two WebGL
backdrops, frosted-glass pills and a glass card
(`zui-effect-capability-test`, a sibling of this repository; its
`notes/zui-friction.md` has each finding's detail and
`notes/zui-proposals.md` the agent's proposals)).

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
- **A font is one file.** A `FontId` is one face, `zui_truetype` holds
  `max_fonts = 8` (`text/truetype/src/root.zig:26`), and a design's
  `Typefaces` gives regular, strong and monospace (and italics), SPEC.md
  §18.6. The page's Inter 500 and 600 became Regular and Bold; JetBrains
  Mono 500 became Regular. *Made* keeps `label_strong` a type role
  "rather than a weight any role takes".
- **Fallback is planned** as a chain of faces for each style, with the
  system's fonts as a host service
  (`12-font-system:06-system-font-fallback`), on shaped runs
  (`12-font-system:03-runs-and-atlas`, `12-font-system:04-shaping`).

**The options to settle** (open decision 9).

1. **The basis of a size:** the em, everywhere (planned): `size` means
   what CSS's `font-size` means, the design's body size and roles
   re-derived so they look as before, every raw size in zui's code and
   samples converted, the approved images unchanged where roles drew
   them; or ascent − descent kept, with `Text.emSize(font, size)` or a
   `size_basis` field; or only documenting the basis beside `size`.
   Measure: how many raw sizes in the repository change, and whether the
   test card's images move.
2. **Families:** a `FontId` names a family, faces by weight and style
   with an ordered fallback list, in the text contract, and the font
   system's limit on faces set at comptime (planned); or faces stay
   files and `Typefaces` gains a face for each weight.
3. **Weights:** any of 100 to 900 a family has, the nearest drawn, as
   CSS does (planned), and whether a role may take a weight, which
   reopens the *Made* entry on `label_strong`; variable fonts' weight
   axis now or never.

**The options, measured.** Slice 1, taken on 2026-12-23 at `bccd9643` on
the owner's Omarchy machine (i9-10900K, normal mode, not benchmarking;
Zig 0.16.0; Debug builds; other builds running). Every number is a
count, a size in bytes or a pixel count, so none depends on timing. The
throwaway edits were reverted; none is committed. The Grounding's line
references were checked at this commit and corrected above
(`style.zig:922` was `:1130`, SPEC.md:985 was `:988`, `max_fonts` is at
`:26`); `12-font-system:06-system-font-fallback` still cites
`root.zig:33` for that limit.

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

*What a font id, a key and the limit would become.* From an experiment
that added `weight: u16 = 400` and `italic: bool` to `TextStyle` and
took `@sizeOf` in a Debug test build, then reverted:

| | Today | A family in the style | A face for each weight | A registry resolving to a face |
|---|---|---|---|---|
| `UndecoratedTextStyle` | 20 bytes, full | 24 | 20 | 20 |
| `RenderCommand`, `TextRecord` | 80, 64 | 88, 68 | 80, 64 | 80, 64 |
| `MeasureKey` | 12 | 16 | 12 | 12 |
| Atlas key | font u16, size u16, codepoint | the same, `font` a face | the same | the same |
| `ShapedGlyph.font` | the style's font or a fallback | a face type of its own | as today | as today |
| `zui_truetype.Text` | 9,872 bytes, 8 faces of 1,232 | a comptime count, +1,232 a face | the same | the same |

Any field added to the style costs 4 bytes in it and 8 in every command,
since its fields are 20 bytes of 4-byte alignment; packing `weight` into
4 bits does not avoid it. That is the 80 bytes
`12-font-system:03-runs-and-atlas` wants kept, and its run range would
add to them again. `03` already keys the atlas by face and its runs
carry the face a glyph is drawn from, so a family needs nothing there
beyond a type for that face. `06` plans "a chain of faces for each
style" and "no fixed count of fonts": the chain lives in a family under
every option but the second, so the two should be filed as one design.
None of the eight bundled faces is variable (no `fvar` or `gvar`); all
but the icon font carry `GSUB` and `GPOS`.

**1. The basis of a size.**

- **1A. The em everywhere** (planned). `size` is CSS's `font-size`.
  `FontMetrics` gains `units_per_em`; `scaleFor`, `FaceMetrics` and
  `xHeightPerSize` divide by it; the constants and 21 pairs above are
  re-derived once.

  ```zig
  // Atkinson draws an em of 11.29 today; after, 14, as a page's 14px
  ui.text("Sign in", .{ .font = fonts.regular, .size = 14 });
  ```

  Cost: the counts above, about 6% of a card scene's pixels re-approved,
  and the host's positive Windows height. It replaces ascent − descent
  and the shortcut that `size` is a line's height. It rules out nothing
  and makes fallback and shaping simpler: a glyph from another face is
  the em of its neighbours, where under the box each face scales by its
  own and a fallback glyph comes out about 9% larger or smaller.

- **1B. Keep the box and convert,** with `Text.emSize(font, size)`,
  which needs the same `units_per_em`.

  ```zig
  ui.text("Sign in", .{ .font = fonts.regular, .size = text.emSize(fonts.regular, 14) });
  ```

  Cost: one function and one field; no raw size and no image changes.
  Every application written from a design file calls it, roles and hosts
  stay in the box and fallback glyphs keep the mismatch. It makes the
  later items harder: two meanings of 14 in the guides, and `03`, `04`
  and `06` planned with sizes of two kinds.

- **1C. A basis the font system declares,**
  `zui_truetype.Text{ .size_basis = .em }`, defaulting to `.em`, with
  `.box` for code not yet converted. No byte in the style or the command
  (a per-style field would cost the 8 above). Two meanings stay alive
  until the last `.box` user is converted, and each design's numbers are
  right in one basis only: 1A with a delay.

- **1D. Only document** the basis beside `size`. No cost; the 27%
  remains, and the three designs that state a system's em stay drawn
  smaller.

**2. Families.**

- **2A. A family in the style** (planned). `FontId` names a family;
  `TextStyle` has `weight` and `italic`; `MeasureKey` carries them; a
  glyph names its face.

  ```zig
  const inter = try text.addFamily(.{ .name = "Inter", .faces = &.{ .{ .bytes = regular, .weight = 400 }, .{ .bytes = semibold, .weight = 600 } }, .fallback = &.{noto} });
  ui.text("Sign in", .{ .font = inter, .weight = 600, .size = 14 });
  ```

  Cost: 8 bytes on every command (10%), 4 on a record and a key, a face
  id type through `ShapedGlyph` and the conformance suite, and `03`'s 80
  bytes given up. It replaces `Design.Fonts`' strong and italic slots
  with a weight and a flag. It rules out nothing and allows a weight per
  text span, an animated weight and, later, a variable axis.

- **2B. A face for each weight.** Faces stay files and `FontId` a face;
  `Design.Fonts` gains `medium` and `semibold`.

  ```zig
  app_design.type.typefaces = &.init(.{ .application = .{ .fonts = .{ .regular = inter_400, .medium = inter_500, .strong = inter_600, .monospace = mono } } });
  ```

  Cost: no byte anywhere. It gives an application no family and no
  fallback to name, so the page's "Inter, sans-serif" is still found by
  hand, the weights stop at a design's slots, and the capability test's
  second finding is not solved.

- **2C. A registry in the font system that resolves to a face.** An
  application adds a family (name, faces by weight and style, an ordered
  fallback list) and asks it for a face; the answer is the plain
  `FontId` the style already carries.

  ```zig
  const inter = try text.addFamily(.{ .name = "Inter", .faces = &.{ .{ .bytes = regular, .weight = 400 }, .{ .bytes = semibold, .weight = 600 } }, .fallback = &.{noto} });
  ui.text("Sign in", .{ .font = inter.face(600, .normal), .size = 14 });
  ```

  Cost: no byte in the style, the command, either key or the atlas; a
  type in `zui_glyphs` and `addFamily` in `zui_truetype`, whose
  `max_fonts` becomes a comptime `max_faces` (+1,232 bytes a face). A
  face is found once, by the application or a design as it resolves, not
  by every text. It replaces the 8-font limit and the search by hand,
  and `06`'s chain attaches to the family. It rules out a weight that
  varies per span or per frame without a face for each value (an
  instance of a variable font is one more face); rich text resolves its
  bold at declaration, as the widgets already do.

**3. Weights.**

- **3A. Any of 100 to 900, the nearest drawn, as CSS** (planned), in the
  family. CSS Fonts 4 §5.2: an exact weight; for 400, then 500; for 500,
  then 400; below 400 the lighter ones nearest first, then the heavier;
  above 500 the heavier nearest first, then the lighter. About 30 lines
  and a table test. `Design` gains one number, the weight its strong
  text takes (700, 600 for Inter). `label_strong` and `body_strong` stay
  roles: 72 uses in 11 files stay, and the *Made* entry stands.
- **3B. Named steps** (regular, medium, semibold, bold) as a design's
  slots: no matching code, and a step a family lacks falls back to
  regular. It is 2B's weights and nothing more.
- **3C. A role takes a weight.** `label_strong` and `body_strong` become
  `label` and `body` at 600 or 700. It reopens the *Made* entry in *The
  default design's open questions* and touches 72 uses to save two
  roles; 3A does not need it.
- **3D. A variable font's weight axis,** now or never. Now needs `fvar`,
  `avar`, `gvar` and `HVAR` and a rasterizer that moves outline points,
  and none of the eight bundled faces is variable to test it with. Never
  leaves it to instances registered as faces (2C).

**Recommendations.**

1. **The em (1A),** as planned, in one change with the constants, the 21
   pairs, the raw sizes and the documents, so two meanings never coexist
   (1C only moves the cliff). I part from "images unchanged": re-approve
   the card's seven images, since the atlas's rounding moves 6% of their
   pixels, and convert raw sizes to the nearest whole em, within 6% of
   the old drawn size, instead of dividing by the box.
2. **A registry that resolves to a face (2C),** parting from the family
   in the text contract: the family costs 8 bytes in every command and 4
   in every key for a choice made once per role, and `FontId` stays the
   face that `03` and `06` plan around. Take 2A only if weight must vary
   per span or frame.
3. **The nearest of 100 to 900, in the family (3A),** the strong weight
   a design's own number and no variable axis: it names the 500 and 600
   the capability test could not, without reopening the *Made* entry on
   roles.

**What the choice changes elsewhere.**

- *SPEC.md:* §9.1 (`size`'s comment), §9.4 (`FontMetrics` and
  `fontMetrics` gain `units_per_em`; the registry, or the style's weight
  under 2A), §18.6 (*Set by the face*, the line-height and tracking
  constants), §7.2's `ui_font` line, and §22's entry 5, removed.
- *`decisions.md`:* decision 9 leaves *Open* for a *Made* entry; 3C
  would amend *The default design's open questions*; *Appearance from
  factors and bases* keeps "fonts of each face given once as
  `Typefaces`", which 2C makes one family each.
- *Roadmap items:* `12-font-system:03-runs-and-atlas` (80 bytes kept
  under 2B and 2C; the atlas rounds the em), `04-shaping` and
  `06-system-font-fallback` (a chain on a family; fallback glyphs share
  an em), `11-polish:100-brand-over-design` (decision 10's raw sizes
  that follow the text scale remove the tour's 7 `* text_scale` sites,
  best in the same pass), `17-draw`'s approved images and the 18 themes.
- *Documents:* `ARCHITECTURE.md` §6 and §7, `docs/feature-tour.md` and
  its HTML, `text/README.md`, `plugins/zui/`'s text and font guides.

**Plan.** Slice 1, the options with the count in (1), then the owner's
choice. After it: SPEC.md §9.1, §9.4 and §18.6 written; the change of
basis as this item's slices, since it touches every size; families filed
in `12-font-system` beside `12-font-system:06-system-font-fallback`, in
dependency order.

**Done when.**

- [ ] open decision 9 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was chosen, and its §22 entry is gone
- [ ] a size of 14 from CSS draws Liberation Sans at the size Chromium
  does, within a pixel, in a test (by the planned option)
- [ ] families are filed as items this file names

**Waits for** nothing for slice 1.

**Spec.** §9.1, §9.4, §18.6, §22.

**Status.** Slice 1 is done: the options are written and measured above
(2026-12-23, at `bccd9643`), with a recommendation for each question.
Next is the owner's choice on open decision 9; nothing past it has
started.
