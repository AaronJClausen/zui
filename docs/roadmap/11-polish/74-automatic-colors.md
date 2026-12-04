## 11-polish:74-automatic-colors — A whole design from an accent alone

A design that gives only an accent gets neutrals, a page, surfaces and
status colors that belong with it. This is the default; what a design
gives beyond the accent is its own choice.

**Grounding** (at `6388ef5`).

- **A design must give a neutral.** `Seeds.neutral` has no default
  (`core/src/design.zig:244`), so every design chooses a grey by hand.
- **The status roles have one chroma,** 0.16, whatever the accent's
  (`core/zui_design/palette.zig:86`): the same red beside an accent of
  0.09, as `zui_themes.professional`'s
  (`themes/src/professional.zig:38`), as beside one of 0.17.
- **Each role's share of its ramp's chroma is a number in a table**
  (`core/zui_design/palette.zig:52`, `:289`), not a rule about how much
  chroma a lightness can carry.
- **The surfaces' steps are lightnesses** (`:329-333`), about 0.03 apart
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

- [ ] a design of an accent alone resolves at comptime, with nothing
  repaired, for accents at twelve hues and three chromas, in every
  scheme and under every color adjustment
- [ ] its neutrals take the accent's hue, and the contrast between each
  two adjacent surfaces is within a tenth of that between any other two,
  in light and in dark
- [ ] every shipped design that gives its seeds resolves to the colors
  it had, but for the status roles named above, whose sheets the owner
  has approved in the review
- [ ] the status roles stay apart under every simulated color vision at
  every chroma of the band
- [ ] SPEC.md §18.4, the feature tour and `README.md`'s example show a
  design made from an accent

**Waits for** `11-polish:66-colors-from-bases`.

**Spec.** §18.1, §18.4.

**Status.** Not started.
