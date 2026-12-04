## 11-polish:65-factors-and-presets — Factors, and designs and densities as names for them

A user changes the look one factor at a time. A design and a density are
names for sets of factors, and each reads "Custom" when the factors
match none.

**Grounding** (at `6388ef5`).

- **Density is an input, and it is spacing alone.** `zui.design.Density`
  (`core/src/design.zig:71`) picks a column of the design's table for
  `Tokens.spacing` (`core/zui_design/zui_design.zig:187`), a control's
  height and its icon's size (`:197-199`, from the tables at `:315` and
  `:322`) and the `sharp` radius (`:355`). Text does not change with it.
- **Text has one size and one multiplier.** The body size is the
  design's (`core/src/design.zig:256`); `text_scale` is the user's or
  the system's (`core/zui_design/zui_design.zig:65`) and multiplies
  every role (`:629`).
- **Corners move by one step.** `CornerPreference` (`:46`) moves every
  shape role one `CornerSize` from the design's (`:341`); no value says
  what the radius is.
- **A face is beside the design,** in `zui_themes.Profile`
  (`themes/src/profile.zig:17`, `:28`), and the tour maps it to fonts
  (`apps/tour/src/kit.zig:240`).
- **The design chosen is an index in the tour**
  (`apps/tour/src/kit.zig:184`) into the tour's own list
  (`apps/tour/src/designs.zig:24`).
- **Six designs have density tables of their own**
  (`themes/src/breeze.zig:54`, `for_children.zig:49`,
  `libadwaita.zig:54`, `maximalist.zig:42`, `professional.zig:44`,
  `tooling.zig:42`), and every design's checks run over `Density`
  (`themes/src/design_checks.zig:43`, `:57`, `:180`).
- **The review's axes are these inputs.** `Axes.density` and `.corners`
  (`core/zui_design/permutations.zig:28`, `:32`) are spelled in each of
  the 46 keys of `apps/review/snapshots/session.verdicts.zon`, and the
  workbench's design file sets any field of `Design`
  (`apps/review/src/design_file.zig:16`).

**Plan.**

- **`zui.design.Factors`,** in the core, since a design of `zui_themes`
  gives one and imports only `zui`: `spacing`, `text_size`, `face`,
  `corner_shape`, `corner_radius`, `border_width` and `accent`, each in
  steps. `Design.factors` is the design's presets. `Face` moves from
  `zui_themes` into the core, and an application gives the fonts of each
  face it offers once.
- **Spacing by step.** `Design.density` becomes a table by spacing step,
  with a control's height and its icon's size at each step beside the
  tiers, so nothing a resolve reads is indexed by `Density`. Today's
  three columns are three of the steps.
- **Text size by step,** about the design's body size. `text_scale`
  stays a need and multiplies it.
- **Corner radius as a value.** The factor is the control's
  `CornerSize`, and every other shape role keeps its distance from it,
  as `Preferences.corners` moves them together today. `CornerPreference`
  goes.
- **A density as a name.** `zui.design.Density` keeps its three names,
  each a spacing and a text size. `zui_design.densityOf(factors)`
  answers the one the two make, or null, and choosing one writes both.
- **A design as a name.** `zui_design.designOf(factors, designs)`, over
  the designs an application offers, answers the one whose presets the
  factors equal, or null. Choosing one writes its presets and makes it
  the design that what is not a factor is read from.
- **`resolve`** takes that design, the factors and the needs. `Choices`
  and `Preferences` take the shape SPEC.md §18.3 gives them.
- **`zui_design.settings`** describes each factor and need as data: its
  kind, its values or range, whether it follows the system, and whether
  it is a name read from other settings. A field without a description
  fails the build.
- **Every design** of `zui_themes`, and `zui_design.default`, gives its
  factors and its spacing by step, and its checks run over the steps.
- **The review.** The axes become those §18.8 gives the factors, the
  stored keys rewritten in place as
  `11-polish:63-color-adjustments-and-high-contrast` rewrote them, and
  the workbench's design file reads the factors.
- **The tour** keeps its Settings page, its choices mapped onto the new
  shapes; `11-polish:68-tour-on-settings` replaces the page's rows.
- **Measured.** `resolve`'s time before and after, since a setting that
  is dragged resolves every frame; and `counts`, which a frame that only
  reads tokens leaves unchanged.

**Done when.**

- [ ] choosing each density writes its spacing and its text size, and
  `densityOf` names it; changing either reads null; the same holds of
  `designOf` for `zui_design.default` and each of `zui_themes`' eighteen
  designs, in tests of `core/zui_design/` and `themes/`
- [ ] no resolve reads a `Density`; at `comfortable` every shipped
  design's tokens are what they were, and at `compact` and `roomy` its
  spacing, control heights, icon sizes and radii are
- [ ] a text scale of 1.5 multiplies every text size, and choosing a
  density or a design leaves it at 1.5
- [ ] a field of `Factors` or of the needs without a description in
  `zui_design.settings` fails the build, naming the field
- [ ] the review's verdicts load under their rewritten keys; a
  permutation whose drawing did not change keeps its hash and its
  verdict, and the rest are judged again
- [ ] `resolve` allocates nothing and runs at comptime for every design
  at every named density; its time is reported against the parent
  commit, and `counts` stay within 2% of it
- [ ] the tour's test passes in every design, in pixels and in cells
- [ ] SPEC.md §18's examples, the feature tour's and `README.md`'s
  compile against the new shapes

**Waits for** `11-polish:64-appearance-in-spec`.

**Spec.** §18.1, §18.3, §18.5, §18.6, §18.7, §18.8, §19.11.

**Status.** Not started.
