## 11-polish:66-colors-from-bases — Every color computed from its bases

Each role's color comes from the page's color, the accent and the
contrast by rules, in place of four tables of lightness, and the rules
give today's colors at today's settings.

**Grounding** (at `0b42e75`).

- **Four tables.** `tones` (`core/zui_design/palette.zig:289`) gives
  each of the 36 roles a `Tone` (`:52`) in each `Scheme` (`:18`): a
  ramp, a lightness, a share of the ramp's chroma and an alpha.
- **A seed gives hue and chroma only.** `idlePalette` (`:117`) takes
  `tone.lightness` on the ramp's hue and chroma (`:123`). The page is at
  a lightness of 0.979 in light and 0.185 in dark whatever the design
  (`:291`, `:329`), so no design is dim, or the color of paper beyond
  its neutral's tint.
- **The surfaces are five lightnesses in each scheme** (`:291-295`,
  `:329-333`, `:367-371`, `:405-409`). In dark, each step above the page
  is about 0.03 lighter; in light, all but the page and the sunken
  surface are white, told apart by a shadow and a rim.
- **Every design is held to the default's tones** by
  `expectTheDefaultsTones` (`themes/src/design_checks.zig:138`), and the
  default's resolved colors are written out role by role and state by
  state (`core/zui_design/default_expected.zig`).
- **Solving comes after.** `palettesFor`
  (`core/zui_design/zui_design.zig:423`) makes the idle palette from the
  tables, solves each checked pair's contrast, holds the status roles
  apart and derives the state layers. A chosen accent is the accent fill
  as it is (`core/zui_design/palette.zig:125`).

**Plan.**

- **Bases.** A `Design` gives the page's color in light and in dark,
  each an `Oklch` whose lightness is read. Left out, they are today's
  page on the neutral's hue and chroma.
- **Rules in place of tables.** Each role is placed from its base: a
  surface a number of steps from the page, toward the viewer or away
  from them; a fill from its ramp; text, icons and outlines from the
  surface they lie on. The rules' constants are those that give today's
  four tables from today's pages at the two ends of contrast.
- **Light or dark from the page.** Which way a step goes, and whether
  text is dark or light, follows the page's lightness. A step that would
  pass white stops there and leaves the difference to the shadow and the
  rim, as light does today.
- **Solved as before.** Contrast, the status roles' separation and the
  state layers run on what the rules give, so a page far from today's is
  repaired and reported, or at comptime fails the build with the
  lightness that passes.
- **The tables go,** kept only as what the tests expect.
  `expectTheDefaultsTones` becomes a check that a design keeps the
  default's rules.
- **Measured.** `resolve`'s time, and the time to type-check a design
  resolved at comptime, before and after.

**As the spec gives it** (SPEC.md §18.4, §18.12, written by
`11-polish:64-appearance-in-spec`):

- **The bases** are `Design.bases`, `light_page` and `dark_page`, each
  an `?Oklch`, null today's page on the neutral seed's hue and chroma.
- **The turn** between light's rules and dark's is OKLab L 0.70; a
  design whose light page is below it, or whose dark page is not, fails
  to compile with §18.12's messages, pinned here.
- **The rules** are §18.4's: the page moves with contrast (by light's
  rules toward white by c × 0.021, by dark's toward black by c × 0.105);
  the depths, text, outlines, containers, selection, scrim, shadow and
  rim lie at offsets from the page; the fills and the text on them lie
  on their ramps. Each constant is given at both ends of contrast, so
  `11-polish:70-contrast-dial` only interpolates them.
- **The resolve order** is §18.4's, translucency left as today's alpha
  until `11-polish:73-translucent-surfaces`.

**Done when.**

- [x] every role, in every state and scheme, of `zui_design.default` and
  of each of `zui_themes`' eighteen designs encodes to the color it had
  at the parent commit, in a test holding the values recorded before the
  tables were removed
- [x] a design with a page of its own, one dim at a lightness of 0.30
  and one the color of warm paper, resolves at comptime with every
  checked pair meeting its target and its surfaces in the order of their
  depth
- [x] no table of a role's lightness by scheme is left in
  `core/zui_design/` outside its tests
- [x] `resolve` allocates nothing; its time and the type-check's are
  reported against the parent commit
- [x] SPEC.md §18.4 and the feature tour show a design giving its page

**Waits for** `11-polish:64-appearance-in-spec`.

**Spec.** §18.1, §18.4, §18.12.

**Status.** Done. `Design.bases` gives `light_page` and `dark_page`,
each an `?Oklch`; `zui_design.pageOf` reads them, null the resolver's
page (L 0.979, 0.185) on the neutral seed's hue and chroma. In
`core/zui_design/palette.zig` the four tables of `Tone`s are gone for
`rules`, a `Rules` per side of the turn and end of contrast: the page's
shift with contrast (+0.021 light, −0.105 dark) and each role's `Rule`,
`.from_page` an offset held between 0 and 1 for the surfaces, their text
and outlines, the containers, selection, focus, scrim, shadow and rim,
or `.on_ramp` a lightness of its own for the eight fills and the text on
them, as §18.4 gives; each role's ramp is `rampOf(role)`, the neutral's
the page's hue and chroma. Light's rules or dark's follow the page's
lightness at `turn_lightness`, 0.70, and at comptime a light page below
it or a dark page not below it fails with §18.12's two messages, pinned
by `design_light_page_below_turn` and `design_dark_page_above_turn`.
Contrast, the status roles' separation, the state layers, the categories
(their containers now from the page) and the elevations run on the
result as before. The recorded colors, `themes/src/colors_recorded.zig`,
hold every role in every state and scheme of the default and the
eighteen designs of `zui_themes` as the tables gave them at `0b42e75`,
committed before the tables went, and every one still encodes byte for
byte, as do the 57 token hashes of `presets_tests.zig` and
`default_expected.zig`; `expectTheDefaultsTones` is
`expectTheDefaultsRules`, the default resolved on the design's own
bases. Two test designs in `core/zui_design/tests.zig`, `dim` (dark page
L 0.30) and `warm_paper` (light page L 0.975, C 0.025, H 88), resolve at
comptime in both themes and contrasts with nothing repaired, every pair
meeting its target and the surfaces in the order of their depth. A warm
paper at L 0.95 does not: at high contrast its page reaches only 0.971,
and its containers' and selection's text fall to Lc 85 to 89 against 90,
so any light page below about L 0.974 fails at comptime with these
rules; `11-polish:70-contrast-dial` and `11-polish:74-automatic-colors`
(equal steps in contrast) are where that would change. Only the fills'
own lightnesses remain as constants by scheme, as §18.4 gives them.
Measured against `0b42e75` in benchmarking mode, outside the bench
harness, since no bench scenario resolves a design: `resolve` of the
default cycling the four schemes, ReleaseFast, 2,000 runs, median
74.3–75.3 µs before and 74.6–76.6 µs after over five runs each,
unchanged; type-checking four comptime resolves of the default, Debug
with no binary, 1,700–1,770 ms before and 1,733–1,843 ms after over five
alternating runs (medians 1,754 and 1,801 ms, +3%, under other builds'
load), against 310 ms for the same file without them. `resolve`
allocates nothing: it reads the design and preferences and writes the
tokens in place, as before.
