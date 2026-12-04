## 11-polish:64-appearance-in-spec — Appearance from factors and bases, in the spec

SPEC.md §18 states the appearance a user shapes one setting at a time:
the factors a design presets, the needs no design sets, colors computed
from bases, surfaces by kind, and the settings zui draws for them,
before any of it is built.

**Grounding** (at `6388ef5`).

- **A design is a fixed bundle, and the user only nudges it.**
  `zui.design.Design` holds the seeds, the type scale, a `CornerSize`
  for each shape role, the corner family, a density table and the motion
  (`core/src/design.zig:211`). `zui_design.Choices` and `Preferences`
  (`core/zui_design/zui_design.zig:62`, `:83`) move it relatively:
  `density` picks one of three columns of the design's own table
  (`:187`), `corners` moves every shape role one size (`:341`), `accent`
  replaces the seed's hue and chroma, and `text_scale` multiplies.
  Nothing says which of a design's values a user may set, and nothing
  names the design or the density a set of values makes.
- **Choosing a design is the tour's own.** The list of designs
  (`apps/tour/src/designs.zig:24`), the choice among them
  (`apps/tour/src/kit.zig:184`) and the fonts each design's face takes
  (`:240`) are in the tour; `zui_themes.Face`
  (`themes/src/profile.zig:17`) is beside a design, not in it.
- **Colors are four tables.** `tones`
  (`core/zui_design/palette.zig:289`) gives every role a lightness in
  light, in dark and in each at high contrast, and `idlePalette` takes
  that lightness on the seed's hue and chroma (`:123`), so a seed's own
  lightness is never read. "Tones stay the resolver's, shared by every
  design" is recorded under *Made* in `docs/roadmap/decisions.md`, and
  `expectTheDefaultsTones` (`themes/src/design_checks.zig:122`) holds
  every design to it.
- **Contrast has two levels.** `zui.Environment.Contrast` is `normal` or
  `high` (`core/src/input.zig:348`), each with its targets
  (`core/zui_design/contrast.zig:53-62`), measured with alpha ignored
  (`:20`).
- **Transparency is one switch.** `reduced_transparency` raises a
  translucent role's alpha to 0.85 (`core/zui_design/palette.zig:96`,
  `:122`), and only `scrim` and `rim` are translucent (`:324-326`). A
  backdrop blur is an element's effect (`core/src/style.zig:628`) and a
  window's material the host's (`core/src/host.zig:22`); no token names
  either.
- **The outline's width is a constant,** 1
  (`core/zui_design/zui_design.zig:304`), written to
  `Tokens.outline_width` (`:201`).
- **Each setting's control is chosen by hand in the tour**
  (`apps/tour/src/screens/settings.zig:164`, `:556`).
  `zui_reflect.inspector` and `propertyGrid` choose an editor by a
  field's type (SPEC.md §19.3), and know neither a setting that follows
  the system nor a name read from other settings.

**Plan.** Write, in SPEC.md §18 and where it reaches (§3.3, §7.2, §19
and §21):

- **The look and the needs.** What a user sets is in two groups. The
  *look* is what a design presets: spacing, text size, face, corner
  shape, corner radius, border width and accent. The *needs* are the
  user's or the system's, and no design sets them: light or dark,
  contrast, color adjustment, transparency, the system's text scale, the
  pointer and reduced motion. Where the two meet, a need wins.
- **Factors.** `zui.design.Factors`, a field for each part of the look,
  each a small set of steps, so that two sets are equal exactly.
  `Design` gives its own, its presets, and keeps what is not a factor:
  the motion, the type scale's ratio, each shape role's distance from
  the control's, the status hues, the categories and the icons.
- **Names read from the factors.** A density is a name for a spacing and
  a text size, and a design a name for a whole set.
  `zui_design.densityOf(factors)` and `designOf(factors, designs)`
  answer the name the factors make, or null, which a setting shows as
  "Custom"; choosing a name writes its factors. What is not a factor
  stays with the design last chosen.
- **Nothing resolves by density.** A control's height, its icon's size
  and the `sharp` radius, tables by `Density` today, are read at the
  spacing step.
- **Text size is not the text scale.** The factor is a step about the
  design's body size. The system's or the user's `text_scale` multiplies
  it, and no preset touches it, so choosing a compact density never
  shrinks the text of someone who asked their system for larger.
- **Bases.** Every color is computed from five inputs: the page's color
  in light and in dark, its lightness read; the accent; contrast, a dial
  from today's normal targets, its floor, to today's high; transparency,
  a dial from opaque, which is reduced transparency, to translucent and
  blurred; and the color adjustment. They resolve in one order: surfaces
  from the page, fills, translucency, text solved against the worst
  backdrop it may lie over, the status roles held apart, the state
  layers.
- **The rules give today's colors.** At today's settings every shipped
  design resolves to the colors it has now, so the tables are replaced
  without a change anyone sees.
- **Following the system.** Each need the system reports follows it
  while its choice is null. Contrast following a system that asks for
  high contrast is at its maximum, and stays wherever the user puts it
  once they move it. Transparency following a system that asks for less
  is at zero.
- **A page the user chooses,** as they choose the accent: repaired like
  it, never fatally, its lightness deciding light or dark.
- **Surfaces by kind.** A surface is a depth (sunken, the page, and
  steps above it), a tint (neutral, the accent, a status, a category), a
  strength (a subtle container or a solid fill) and a material (opaque,
  translucent, blurred); text is an emphasis solved against the surface
  it lies on. Today's roles are names for kinds, and two join them: a
  window's chrome and a list's alternate rows.
- **Border width,** a factor in steps from none. An outline that shows a
  state, which is one whose role has a contrast target (§18.4), is never
  narrower than 1, and the focus ring stays wider than any border.
- **Automatic first.** An accent alone gives a whole design. A developer
  who wants more gives the bases; then a color of their own for a role,
  which is still checked and has its text solved against it; then an
  `.unchecked` color with its reason; then `Tokens` written by hand.
- **Settings as data.** `zui_design.settings` describes each factor and
  need: its kind (a choice among few, a choice among many, steps, a
  range, a color, a switch), its values, whether it follows the system,
  and whether it is a name read from others. `zui_appearance`, a module
  with a section of its own in §19 and its imports in §3.3's graph,
  draws any of them as the control its kind deserves: alone, as a row,
  or as a panel of the settings an application lists.
- **One shape, designed once.** `Choices` and `Preferences` as they
  stand when every item here has landed, so each item moves them toward
  one shape. `17-draw:09-color-filter`'s switches are needs among them.
- **What the build proves.** A design resolved at comptime is checked at
  each named density, at both ends of each dial and under each color
  adjustment. A value between, or one a user chose, is repaired at run
  time and reported, as a chosen accent is.
- **The axes** of §18.8 for the factors and the dials, and how a stored
  key is rewritten.
- **Each mistake's compile-error message.**

Add to the Plans of `17-draw:09-color-filter` that its three switches
are settings described in `zui_design`, not rows written in the tour; of
`11-polish:50-decorated-designs` and `14-macos:03-macos-skin` that each
design gives its factors and its bases; and of
`20-input:05-system-settings` that a need the environment gains is
described once.

**To settle,** in writing it: each factor's steps, and whether spacing
has steps between today's three columns; the ratio of a text size step;
the two new roles' names; the lightness at which a page turns from light
to dark; whether choosing a theme clears a chosen page; and the band the
status roles' chroma keeps to (`11-polish:74-automatic-colors`).

**Done when.**

- [x] SPEC.md §18 states each of the above with its types and tables,
  §19 has `zui_appearance`, §3.3's graph names what it imports, §21's
  stage 11 names what it delivers, and every mistake has its
  compile-error message
- [x] `11-polish:65-factors-and-presets` to `11-polish:75-pinned-colors`
  each cite the sections written, their Plans changed where the spec's
  shape differs from theirs
- [x] the Plans of `17-draw:09-color-filter`,
  `11-polish:50-decorated-designs`, `14-macos:03-macos-skin` and
  `20-input:05-system-settings` say what they build for it
- [x] ARCHITECTURE.md §6 gives each feature its layer and §7 each
  difference with the item that closes it, and CLAUDE.md's table says
  where `zui_appearance` goes

**Waits for** nothing.

**Spec.** §3.3, §7.2, §18, §19.2, §19.3, §19.11, §21.

**Status.** Done. The Grounding held at `f6ffec3`. SPEC.md §18 states
the look and the needs (its opening), `Factors` and its steps, what
`Design` keeps, `Typefaces`, `SurfaceKind`, `Material` and `Pin`
(§18.1), extra roles as kinds (§18.2), `Choices` and `Preferences` in
their final shape with `choose`, `densityOf` and `designOf`, following
the system and a chosen page (§18.3), the five bases, light or dark from
the page at L 0.70, the rules with the depths' offsets, the resolve
order, the contrast dial's targets, the status chroma band, automatic
first and pins (§18.4), spacing in five steps and densities as names
(§18.5), text size against the text scale and the face (§18.6), the
corner radius and border width (§18.7), the axes and how a stored key is
rewritten (§18.8), surfaces by kind and materials (§18.9), settings as
data (§18.10), what the build proves (§18.11) and 17 compile-error
messages (§18.12); §19.17 gives `zui_appearance` with its 4 messages,
§3.3 its imports, §7.2 what a design follows, §19.11 `zui_design`'s
additions and §21 stage 11's delivery. Every *To settle* question is
answered there and recorded under *Made* in `docs/roadmap/decisions.md`.
Items 65 to 75 each gained the spec's shape in their Plans;
`17-draw:09-color-filter`, `11-polish:50-decorated-designs`,
`14-macos:03-macos-skin` and `20-input:05-system-settings` say what they
build for it; ARCHITECTURE.md §6 has three rows and §7 eleven;
CLAUDE.md's table has `zui_appearance`'s row. Nothing was measured: no
code changed.
