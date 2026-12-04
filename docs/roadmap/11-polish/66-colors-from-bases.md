## 11-polish:66-colors-from-bases — Every color computed from its bases

Each role's color comes from the page's color, the accent and the
contrast by rules, in place of four tables of lightness, and the rules
give today's colors at today's settings.

**Grounding** (at `6388ef5`).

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
  `expectTheDefaultsTones` (`themes/src/design_checks.zig:122`), and the
  default's resolved colors are written out role by role and state by
  state (`core/zui_design/default_expected.zig`).
- **Solving comes after.** `palettesFor`
  (`core/zui_design/zui_design.zig:375`) makes the idle palette from the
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

- [ ] every role, in every state and scheme, of `zui_design.default` and
  of each of `zui_themes`' eighteen designs encodes to the color it had
  at the parent commit, in a test holding the values recorded before the
  tables were removed
- [ ] a design with a page of its own, one dim at a lightness of 0.30
  and one the color of warm paper, resolves at comptime with every
  checked pair meeting its target and its surfaces in the order of their
  depth
- [ ] no table of a role's lightness by scheme is left in
  `core/zui_design/` outside its tests
- [ ] `resolve` allocates nothing; its time and the type-check's are
  reported against the parent commit
- [ ] SPEC.md §18.4 and the feature tour show a design giving its page

**Waits for** `11-polish:64-appearance-in-spec`.

**Spec.** §18.1, §18.4, §18.12.

**Status.** Not started.
