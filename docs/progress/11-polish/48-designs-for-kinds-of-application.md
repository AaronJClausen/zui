## 11-polish:48-designs-for-kinds-of-application — Six designs from tokens

Six designs that each push a different part of the design vocabulary,
made from seeds, type and shape alone.

**Grounding** (at `9647de6`). A design is data, a `zui.design.Design` of
seeds, type, corners, density and motion (SPEC.md §18; `themes/src/`),
checked by `themes/src/design_checks.zig`. Every widget must meet §18.4
in every theme, contrast and density (SPEC.md §21, stage 11's *Done
when*), so each design is a cost kept for good. The bundled typefaces
are Atkinson Hyperlegible, Liberation Mono and Tabler Icons
(`text/fonts/zui_fonts.zig:14` to `:42`).

**Plan.** In `themes/`, each with its tests: **professional** (compact,
neutral, a restrained accent), **tooling** (compact, square corners,
monospace for data), **colourful** (high chroma, several accents across
roles), **for children** (roomy, round corners, large targets, a
friendly face), **nerdy** (monospace throughout, terminal-like tones),
and **social** (round avatars and chips, a bright accent). A typeface a
design needs is bundled in `text/fonts/` under a licence that allows it.
Each joins the tour's switcher and `apps/review`.

**Done when.**

- [x] each design passes `design_checks.zig` and the audit in light,
  dark, high contrast, every color vision and every density
- [x] each is in the tour's switcher, and the review passes every
  component's `glance` permutations in it

**Waits for** `11-polish:47-design-switcher`.

**Spec.** §18, §19.9.

**Status.** Done. `themes/src/` adds `professional`, `tooling`,
`colourful`, `for_children`, `nerdy` and `social`, each a file with its
choices and their reasons in its doc comment and a `<name>_tests.zig`:
it resolves at comptime with nothing repaired in every scheme and
density, meets every contrast target in every scheme, density and color
vision with no contrast repair, keeps its status fills apart for every
color vision (`expectTheStatusRolesApartForEveryColorVision`, new in
`design_checks.zig`, which the three desktop languages now pass too),
keeps the default's tones and follows the system's accent. Each also
tests its own claim: professional's comfortable column is the default's
compact and its accent's chroma under 0.1; tooling's corners are square
but the indicator's and its data is in monospace at body size;
colourful's seven hued categories are at chroma 0.24, 40 degrees apart,
their fills at least 0.1 apart in OKLab in light and dark; for children
spaces wider than the default at every density and sets every text role
larger, in Comic Neue; nerdy is monospace throughout on one green, its
success moved to cyan; social draws controls, chips, images and
indicators as pills at every density. What a design asks of the
application beyond its `zui.design.Design` is a `zui_themes.Profile`
(`themes/src/profile.zig`, in `zui_themes.profiles` under the design's
name): its `Kind` (`desktop`, `application`, `website`, `game`) and the
`Face` its text is set in (`application`, `monospace`, `comic_neue`),
which the application maps to its fonts; `Design` is unchanged. Comic
Neue Regular and Bold 2.003 (OFL 1.1, from google/fonts at 23bf052, 113
KB together) join `text/fonts/`. The tour lists the designs by kind, the
default first, then the desktops, then the applications, labelled from
their names (`For children`); the dropdown has no group headings, which
wait for a dropdown with sections. `designWith` maps each design's face
to the tour's typefaces, which gain `comic_neue` and `comic_neue_bold`.
For children's comfortable spacing stops short of the default's roomy:
at the default's roomy, Clickable chaos's sliders were squeezed to 20
units in its 300-unit card.

The review's new test examines every `zui_widgets`, `zui_widgets_data`
and `zui_widgets_views` permutation at `glance` (474) in zui's default
and every `zui_themes` design, in zui's real fonts, and finds nothing.
It found three faults in the widgets, in the default too, which are
fixed in the widgets: a **table** whose columns were wider together than
it, as at compact density and 200% text, squeezed its rows past its edge
and cut the cells there short, so it now scrolls sideways under its
header (an element `<table>.columns` and a horizontal scrollbar); a
**link** shorter than the pointer's floor, as "Help" at a body of 14 or
less, was hit across only its text, so it now takes the floor in both
directions, its text and underline centred at their own width; and a
**number stepper**, the property grid's editor for an unbounded number,
held its height at its control height while its value grew taller under
large text, so the value overlapped the next row's control, and it now
grows to its value. Each has a regression test in its module that fails
on the old widget. Measured: `zig build counts` compares 195 counts with
`d552051`'s, every one +0.00%; the themes' 34 tests, the tour's 149 and
the review's 13 pass in Debug, the themes' and the tour's also in
ReleaseSafe and ReleaseFast; `--dump --every-screen` over 17 screens in
10 designs cuts no text short.
