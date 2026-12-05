## 11-polish:70-contrast-dial — Contrast as a dial

Contrast is a number a user turns, from today's normal targets, its
floor, to today's high contrast. Following a system that asks for high
contrast, it is at its maximum until the user turns it down.

**Grounding** (at `525d876`).

- **Two levels.** `zui.Environment.Contrast` is `normal` or `high`
  (`core/src/input.zig:348`); `Choices.contrast` is one of them or null,
  which follows the system (`core/zui_design/zui_design.zig:66`).
- **A table and a set of targets for each.** `Scheme` is light or dark
  at one of the two (`core/zui_design/palette.zig:22`), and each tier of
  text has a target at each (`core/zui_design/contrast.zig:51-66`).
- **The tour offers System, Off and On** through `zui_appearance`, which
  draws `.contrast`, described as `.few` in `zui_design.settings`
  (`core/zui_design/settings.zig:108`), as segments
  (`core/zui_appearance/zui_appearance.zig:431`); a range is a slider
  (`core/zui_appearance/zui_appearance.zig:523`).
- **The review's axis is the two levels**
  (`core/zui_design/permutations.zig:57`): 25 stored keys say
  `contrast=normal` and 21 `contrast=high`.
- **A design is checked in each scheme at comptime**
  (`core/zui_design/zui_design.zig:357`).

**Plan.**

- **The dial.** `Preferences.contrast` is a number from 0, today's
  normal, to 1, today's high. Between them each tier's target and each
  rule of `11-polish:66-colors-from-bases` lies in proportion. No value
  gives a target below today's normal.
- **Following the system.** `Choices.contrast` null follows it: 0 where
  the system says normal, 1 where it says high. A value the user sets
  stays whatever the system says, and null follows again. The core's
  `Environment.Contrast` stays as what the system reports.
- **Needs over the look.** At 1, what the other items hold to high
  contrast holds: no outline narrower than 1
  (`11-polish:69-border-width`) and no translucent surface
  (`11-polish:73-translucent-surfaces`).
- **What the build proves.** A design resolved at comptime is checked at
  both ends, as it is in each scheme today; a value between is repaired
  at run time and reported.
- **The review** keeps `normal` and `high` as its names for the two
  ends, so no stored key changes.
- **Its description** in `zui_design.settings`: a range that follows the
  system.
- **Measured.** `resolve`'s time, since the dial resolves each frame
  while it is dragged.

**As the spec gives it** (SPEC.md §18.3, §18.4, §18.8, §18.12, written
by `11-polish:64-appearance-in-spec`): `Choices.contrast` is `?f32` and
`Preferences.contrast` an `f32` from 0; between the ends each target and
each of `11-polish:66-colors-from-bases`' constants lies in proportion,
the page's own move included; a `Repair` gives the contrast it was
solved at, its scheme naming the rules and the nearer end; at run time a
value outside 0 to 1 is taken at the nearer end, and at comptime it
fails with §18.12's message, pinned here.

**Done when.**

- [x] at 0 and at 1 every shipped design resolves to the colors it has
  in normal and in high contrast
- [x] at each of nine values between, in light and in dark, every
  checked pair of every shipped design meets the target in proportion
  for it, and none is below today's normal
- [x] following a system at high contrast it is 1; set to 0.5 it stays
  0.5 whatever the system says; set back to null it follows again
- [x] the review's verdicts load unchanged
- [x] SPEC.md §18.3 and §18.4 and the feature tour show the dial

**Waits for** `11-polish:65-factors-and-presets`,
`11-polish:66-colors-from-bases`.

**Spec.** §7.2, §18.3, §18.4, §18.8, §18.12.

**Status.** Done. `Preferences.contrast` is an `f32` from 0 to 1 and
`Choices.contrast` a `?f32` following the system through
`zui_design.contrastDialOf` (0 at `.normal`, 1 at `.high`).
`zui_design.DialedScheme`, a side of the turn at a position of the dial,
interpolates each role's rule, the page's move and the elevations'
shadows between `Scheme`'s two ends with `palette.proportionally`, exact
at 0 and 1; `Tier.target` takes the dial, `Tier.targetAtEnd` an end. A
`Repair` gives its `contrast` and its `scheme`, the nearer end. At run
time a value outside 0 to 1 is held at the nearer end (not a number at
1); at comptime it fails with §18.12's message, pinned by
`design_contrast_off_the_dial`; a value between is repaired, never
fatally. At a contrast of c every outline is at least c wide (§18.7).
`zui_design.settings` describes contrast as a range following the
system, which `zui_appearance` draws as its slider with *System* beside
it, the tour's Accessibility section included; the review's `Axes` keeps
`normal` and `high`, and `session.verdicts.zon` is byte-identical and
its scripted review passes. Every shipped design encodes to its recorded
colors at both ends (`themes`), and at 0.1 to 0.9 in light and dark
meets every checked pair's proportional target and each kind's text
target with no target below normal's. Measured: 100 resolves of
`zui_design.default` in dark, ReleaseFast under Callgrind, 162,631,655
instructions before, 163,756,360 after at the dial's end (+0.7%), and
172,138,760 at 0.5, where its pairs are repaired at run time (+5.8%).
