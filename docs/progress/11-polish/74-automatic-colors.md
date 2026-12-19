## 11-polish:74-automatic-colors — A whole design from an accent alone

A design that gives only an accent gets neutrals, a page, surfaces and
status colors that belong with it. This is the default; what a design
gives beyond the accent is its own choice.

**Grounding** (at `6388ef5`, its lines checked again at `3350a4b`).

- **A design must give a neutral.** `Seeds.neutral` has no default
  (`core/src/design.zig:516`), so every design chooses a grey by hand.
- **The status roles have one chroma,** 0.16, whatever the accent's
  (`core/zui_design/palette.zig:221`): the same red beside an accent of
  0.09, as `zui_themes.professional`'s
  (`themes/src/professional.zig:38`), as beside one of 0.17.
- **Each role's share of its ramp's chroma is a number in a table**
  (`core/zui_design/palette.zig:157`, `:268`), not a rule about how much
  chroma a lightness can carry.
- **The surfaces' steps are lightnesses** (`:563-566`), about 0.03 apart
  in dark, which do not look the same size at every lightness.

**Plan.**

- **Neutrals from the accent.** `Seeds.neutral` becomes optional: left
  out, it is the accent's hue at a low chroma, and the pages follow from
  it.
- **Status colors that belong.** Left to the resolver, the status roles'
  chroma follows the accent's within the band SPEC.md §18.4 gives, so a
  quiet design's warnings are quiet and still read as warnings. The
  separation under every simulated color vision holds as before.
- **Chroma by rule.** A role's chroma falls off toward white and toward
  black by what its lightness can carry in sRGB.
- **Even steps.** The surfaces of a page chosen or derived stand equal
  steps apart in the contrast between them, so the ladder looks the same
  in light, in dark and on a page between.
- **A design that gives its seeds keeps its colors,** but for the status
  roles' chroma where its accent is outside today's; those designs are
  judged again in the review, and the owner approves each sheet.

**As the spec gives it** (SPEC.md §18.4, written by
`11-polish:64-appearance-in-spec`): a neutral left out is the accent's
hue at a twentieth of its chroma, as the default design's is; the status
ramps' chroma is the accent seed's held between 0.10 and 0.16, so a
design whose accent's chroma is 0.16 or more keeps today's, and a chosen
accent changes none. Of the shipped designs, those whose accent's chroma
is below 0.16 are the ones judged again.

**Done when.**

- [x] a design of an accent alone resolves at comptime, with nothing
  repaired, for accents at twelve hues and three chromas, in every
  scheme and under every color adjustment
- [x] its neutrals take the accent's hue, and the contrast between each
  two adjacent surfaces is within a tenth of that between any other two,
  in light and in dark
- [x] every shipped design that gives its seeds resolves to the colors
  it had, but for the status roles named above, whose sheets the owner
  has approved in the review
- [x] the status roles stay apart under every simulated color vision at
  every chroma of the band
- [x] SPEC.md §18.4, the feature tour and `README.md`'s example show a
  design made from an accent

**Waits for** `11-polish:66-colors-from-bases`.

**Spec.** §18.1, §18.4.

**Status.** Done. On 2026-12-18 the owner reviewed the status colors of
`zui_themes.boring`, `.breeze`, `.dystopian`, `.futuristic`, `.hobby`,
`.professional` and `.tooling`, the shipped designs whose accent's
chroma is below 0.16, in their banners, badges and toasts at every
glance permutation, and approved them; every other shipped design,
`zui_design.default` among them, resolves to the colors it had. The
review's stacked toasts, each as wide as its message, led to
`11-polish:93-toast-stack`.

- `Seeds.neutral` is optional: left out, `zui_design.neutralOf` gives
  the accent's hue at a twentieth of its chroma, and the pages follow.
- The status ramps' chroma is `statusChromaBeside` the accent seed's,
  held between 0.10 and 0.16; a chosen accent changes none.
- A design without a neutral seed takes `RoleChroma.carried`: each
  role's whole ramp chroma, held to nine tenths of what sRGB carries at
  its lightness and hue, but the secondary container and its text, which
  keep their shares.
- A page chosen, or derived from the accent, takes
  `DepthSpacing.even_contrast`: each depth a whole number of steps from
  the page in WCAG 2's ratio, a step from each end's `Rules.depth_step`
  (1.063, 1.074, 1.107, 1.023), the dial between in proportion. A design
  that gives its neutral or its page keeps the offsets.

Tested (`core/zui_design/automatic_tests.zig`): accents alone at twelve
hues and chromas 0.05, 0.13 and 0.22 resolve at run time with nothing
repaired in every scheme and under every color adjustment, but for the
status fills `blue_yellow` and `monochrome` hold further apart, as they
do for every design; at comptime, at three of the hues (30, 150, 270) in
every scheme, since each comptime resolve costs the build about a third
of a second. The derived page's depths in light and dark at five dial
positions, and a chosen page from black to white, are within a tenth of
one another in step. The status fills stay apart under every simulation
at chromas 0.10 to 0.16 in steps of 0.01, at twelve hues, in every
scheme and color adjustment. `themes/`' recorded colors changed only in
the seven designs' `danger`, `warning` and `success` roles, their
containers and their text (682 of the colors, every state and scheme),
and their token hashes with them; `design_status_roles_collapse` takes
an accent of 0.16 to keep its message.

Measured (100 resolves of `zui_design.default`, ReleaseFast, Callgrind):
163,786,182 instructions in dark and 181,400,015 in light before;
164,455,131 (+0.4%) and 182,116,959 (+0.4%) after. The default design
without its neutral seed: 147,357,307 in dark and 148,957,140 in light.
