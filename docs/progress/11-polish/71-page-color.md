## 11-polish:71-page-color — A page color the user chooses

A user chooses the page's color as they choose the accent, and every
other color follows from it.

**Grounding** (at `6388ef5`; rechecked at `98d89ec`, where the lines
have moved).

- **A user chooses the accent and nothing else of the palette.**
  `Factors.accent`, or the system's (`chosenAccentOf`,
  `core/zui_design/zui_design.zig:374`), is the accent fill as it is
  (`core/zui_design/palette.zig:270`), and what it breaks is repaired
  and reported, never a compile error
  (`core/zui_design/zui_design.zig:383-386`).
- **The page is the design's, in light or in dark.** `Choices.theme`
  (`core/zui_design/zui_design.zig:65`) picks which of the design's two
  pages is the base (`pageOf`, `:625`), and the page's own lightness the
  rules (`placedPageOf`, `:616`).
- **The solver can already move a background:** where no lightness of
  the text passes, the text goes to white or black and the background
  moves too (SPEC.md §18.4).
- **The tour's accent row** is a button showing the color, a color
  picker in a popover and a reset to the system's
  (`core/zui_appearance/zui_appearance.zig:552-586`, which the tour's
  Settings screen draws; `apps/tour/src/screens/settings.zig:46-50`
  already lists `page` beside `theme` once it is described).

**Plan.**

- **The choice.** `Choices.page` is a color or null, which is the
  design's page for the theme. A chosen page is the base as it is: its
  lightness decides light or dark, its hue and chroma tint every
  surface, and the theme's setting shows which of the two it made.
- **Repaired like the accent.** A page on which no text passes, one near
  the middle of lightness, is moved until text does, and the move is
  returned in `Repairs`; it is never a compile error.
- **With the theme,** as SPEC.md §18.3 settles it: planned, choosing a
  theme returns to the design's page.
- **Its description** in `zui_design.settings`: a color whose first
  choice is the design's own.

**As the spec gives it** (SPEC.md §18.3, §18.4, §18.10, written by
`11-polish:64-appearance-in-spec`): `Choices.page` and
`Preferences.page` are `?zui.Color`; the turn is OKLab L 0.70, a page at
it or above drawn by light's rules; choosing a theme, or setting it back
to the system's, writes `page` null, as planned; the setting `page` is a
color that follows no system, its first choice the design's own.

**Done when.**

- [x] pages at every 0.05 of lightness, in six hues at three chromas,
  resolve with every checked pair meeting its target and every repair
  returned
- [x] a page lighter than the turn between light and dark resolves by
  light's rules and one darker by dark's, and the theme reads as each
- [x] set back to null, the page is the design's again
- [x] SPEC.md §18.3 and §18.4 and the feature tour show a chosen page

**Waits for** `11-polish:65-factors-and-presets`,
`11-polish:66-colors-from-bases`.

**Spec.** §18.3, §18.4, §18.10.

**Status.** Done. `Choices.page` and `Preferences.page` are
`?zui.Color`; `Preferences.from` makes `theme` a chosen page's side of
the turn (`zui_design.themeOfPage`), and `resolve` places every role
from it, its pins those of that side. A chosen page is placed in one
function, `page.placeChosen` (`core/zui_design/page.zig`): where black
text, by light's rules, or white, by dark's, misses the text tier's
target on a surface `on_surface` is checked on, the page moves away from
the text, keeping its side, to the nearest lightness where it meets it
on all of them, returned as a `Repair` of the new kind `.page`. What
that leaves short is solved as before; a kind no role names now moves
its surface too where no lightness of its text passes
(`core/zui_design/kinds.zig`). A chosen page is never a compile error,
even at comptime. `zui_design.choose` writes `page` null with a theme or
null; `zui_design.settings` describes `page` as a color of the needs
following no system; `zui_appearance` draws it as the accent is, with
*Design's own* first, six swatches of light and dark pages
(`default_page_swatches`) and the picker opening on the design's page
(`State.designPage`, `zui_design.pageColorOf`), and shows a chosen
page's side in the theme's setting; the tour's Appearance section shows
it beside the theme. Tested in `core/zui_design/page_tests.zig`: pages
at L 0 to 1 by 0.05, hues 0 to 300 by 60, chromas 0, 0.04 and 0.1, at
contrast 0 and 1, and at 0.25, 0.5 and 0.75 for one hue, meet every
checked pair's target in every state but disabled and each kind's text
target, with no repair dropped and the background where the returned
page move puts it. `session.verdicts.zon` is unchanged and the review's
tests pass. Measured: 100 resolves of `zui_design.default`, ReleaseFast
under Callgrind: 163,821,900 instructions in dark with no page and
158,195,421 with the dark page `#1e1f22` (−3.4%); 181,466,287 in light
with none and 186,624,732 with the paper `#f7f1e3` (+2.8%); and
339,246,547 with `#a0a0a0`, a page at the turn that is moved and leaves
22 pairs to repair (+87% on light's). SPEC.md §19.17 does not yet list
`State.page_swatches`, `swatches`, `designPage` or `Words.design_own`.
