## 11-polish:71-page-color — A page color the user chooses

A user chooses the page's color as they choose the accent, and every
other color follows from it.

**Grounding** (at `6388ef5`).

- **A user chooses the accent and nothing else of the palette.**
  `Choices.accent` (`core/zui_design/zui_design.zig:74`) is the accent
  fill as it is (`core/zui_design/palette.zig:125`), and what it breaks
  is repaired and reported, never a compile error
  (`core/zui_design/zui_design.zig:230-235`).
- **The page is light or dark, and no more.** `Choices.theme` (`:63`)
  picks one of two tables.
- **The solver can already move a background:** where no lightness of
  the text passes, the text goes to white or black and the background
  moves too (SPEC.md §18.4).
- **The tour's accent row** is a button showing the color, a color
  picker in a popover and a reset to the system's
  (`apps/tour/src/screens/settings.zig:179-199`).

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

- [ ] pages at every 0.05 of lightness, in six hues at three chromas,
  resolve with every checked pair meeting its target and every repair
  returned
- [ ] a page lighter than the turn between light and dark resolves by
  light's rules and one darker by dark's, and the theme reads as each
- [ ] set back to null, the page is the design's again
- [ ] SPEC.md §18.3 and §18.4 and the feature tour show a chosen page

**Waits for** `11-polish:65-factors-and-presets`,
`11-polish:66-colors-from-bases`.

**Spec.** §18.3, §18.4, §18.10.

**Status.** Not started.
