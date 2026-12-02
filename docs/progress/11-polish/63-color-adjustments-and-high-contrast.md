## 11-polish:63-color-adjustments-and-high-contrast — Color adjustments and high contrast, named as choices

Two preferences are named as what a user may turn on, not as how the
user differs: the colors the theme holds apart are a *color adjustment*
that is off by default, and contrast is *high contrast*, off, on or the
system's.

**Grounding** (at `244e609`).

- **Color vision is named against a norm.** `zui_design.ColorVision` is
  `enum { typical, protan, deutan, tritan, achromat }`
  (`core/zui_design/color_vision.zig:13`, SPEC.md §18.3), the default
  `.typical` in `Choices` and in `Preferences`
  (`core/zui_design/zui_design.zig:75`, `:93`), the permutations' axis
  (`core/zui_design/permutations.zig:30`) and the tour's choices
  (`apps/tour/src/kit.zig:187`). The tour's row is "Color vision" with a
  dropdown of the tags (`apps/tour/src/screens/settings.zig:224`),
  labeled by `labelFromIdentifier`, so it reads "Typical"; the
  storyboard draws it so (`apps/tour/STORYBOARD.md:664`).
- **The name reaches stored keys.** A permutation's key spells the axis,
  `color_vision=typical`, in 46 verdicts of
  `apps/review/snapshots/session.verdicts.zon`, in
  `core/zui_design/permutations_tests.zig:130` and in the review's
  README (`apps/review/README.md:93`, `:94`).
- **Contrast is named by its levels.** Since
  `11-polish:51-follow-the-system`, `Choices.contrast` is
  `?zui.Environment.Contrast`, null following the system's
  (`core/zui_design/zui_design.zig:63`), and the tour shows "Contrast"
  through `systemDropdown` (`apps/tour/src/screens/settings.zig:92`,
  `:196-197`), whose options are "System (Normal)" or "System (High)",
  "Normal" and "High" (`fixed_contrasts`, `:87`). Reduced motion and
  reduced transparency go through the same dropdown with "Off" and "On"
  (`fixed_switches`, `:88`). The core's `Environment.Contrast` is
  `enum(u8) { normal, high }` (`core/src/input.zig:344`), what the OS
  reports.

**Plan.**

- **`ColorAdjustment`.** `zui_design.ColorVision` becomes
  `zui_design.ColorAdjustment = enum { off, red_green_protan, red_green_deutan, blue_yellow, monochrome }`,
  `Choices.color_vision` and `Preferences.color_vision` become
  `.color_adjustment`, defaulting to `.off`, and the axis and its key
  become `color_adjustment=off`. What each does to the status roles is
  unchanged. The simulations' `Deficiency` keeps its clinical names: it
  is the audit's vocabulary, and no user chooses it.
- **The stored keys are rewritten,** not left to fail: the verdicts'
  keys are renamed in place, their hashes unchanged, since no drawing
  changes.
- **The tour's rows.** "Color adjustments", described as "Hold the
  colors that carry meaning apart, for the colors you tell apart least",
  a dropdown labeled Off, Red–green (protan), Red–green (deutan),
  Blue–yellow (tritan) and Monochrome, given as labels of its own rather
  than the tags'. "High contrast" keeps `systemDropdown`, the pattern
  `11-polish:51-follow-the-system` set for every preference the system
  reports: its label becomes "High contrast" and its fixed options Off
  and On, so its first option reads "System (On)" or "System (Off)", as
  reduced motion's does. `Choices.contrast` and the core's
  `Environment.Contrast` stay, as what the OS reports. The words match
  the code's spelling; `zui_locale` translates them later.

**Done when.**

- [x] no `typical` is left in an API, a key or a label, and
  `rg -n "color_vision|ColorVision"` finds nothing in the code, its
  tests, SPEC.md or the documents a user reads
- [x] the review's verdicts load under their new keys, every one still
  matching, and `zui_design`'s tests of the adaptation pass unchanged
  but for the names
- [x] the tour's Settings shows "Color adjustments" and "High contrast"
  with their choices, each changed by keyboard in the tour's test, in
  pixels and in cells
- [x] SPEC.md §18.3, the feature tour, the storyboard and the review's
  README name the new choices

**Waits for** nothing.

**Spec.** §7.2, §18.3.

**Status.** Done. `zui_design.ColorAdjustment` (`off`,
`red_green_protan`, `red_green_deutan`, `blue_yellow`, `monochrome`)
replaces `ColorVision` in `Choices`, `Preferences`, the permutations'
axis (`color_adjustment=off`), the repairs' kind and the tour's choices,
and `color_vision.zig` is `color_adjustment.zig`; what each does to the
status roles is unchanged, and `Deficiency` keeps its clinical names.
The review's 46 stored keys were renamed in place with their hashes
unchanged; the report's image names, which are made from the key,
changed with it, so `zig build approve` wrote `session.markdown.txt` and
`session.html` again, and nothing else in them changed. The tour's
Settings shows "Color adjustments" (Off, Red–green (protan), Red–green
(deutan), Blue–yellow (tritan), Monochrome) and "High contrast" through
`systemDropdown` with Off and On, so its first option reads "System
(On)" or "System (Off)"; `Choices.contrast` and `Environment.Contrast`
stay. Checked: `zui_design`'s tests, `themes`' tests and `apps/review`'s
test pass with only the names changed, the tour's test changes each row
by keyboard in pixels and in cells, and
`rg -n "color_vision|ColorVision"` finds nothing outside the roadmap's
history.
