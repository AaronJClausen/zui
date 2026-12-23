## 11-polish:109-color-spaces — A color picker in the user's own color space

The color picker takes a hex value and one unlabeled "L C H". The user
picks the space they think in, and types or drags each of its channels
by name.

**Where it is wrong.** At the source: `zui_widgets_data`'s picker, and
`zui_color` for the conversions.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- The picker's plane is OKLCH, with a hex field and one field for all
  three channels (`core/zui_widgets_data/zui_widgets_data.zig:1455`).
- `zui_color` has Oklab, Oklch and HSL
  (`core/zui_color/zui_color.zig:14`, `:89`, `:153`), and no HSV, CIE
  Lab, CIE LCH or Display P3.
- An `ExtendedColor` passes through 8-bit sRGB
  (`zui_widgets_data.zig:1196`), so a wide-gamut color loses what makes
  it one.
- The picker's words are fixed in English (`:1368`).

**Plan.**

- A selector of spaces: hex, RGB, HSL, HSV, OKLCH, OKLab, CIE LCH and
  CIE Lab, the application choosing which it offers and which comes
  first.
- **Each channel is an input of its own:** its name, range and unit, a
  number field that steps and scrubs, and a strip that shows the color
  along that channel with the others held. Usable alone, as
  `colorChannels`, where an application wants no plane.
- The typed channels are kept as typed: switching spaces converts, and
  coming back finds the same numbers. Hue is kept while a color is gray.
- What lies outside sRGB is marked, with its nearest color inside
  offered, and `ExtendedColor` passes through in full.
- A pasted color is read in any of the spaces' CSS forms and copied in
  the one shown.
- A line on each space says what its channels mean, in the application's
  words, English by default.
- Conversions in `zui_color`, each checked against published values.

**To settle.** Whether the plane follows the space: planned, OKLCH's for
the Ok and CIE spaces and saturation by value for HSL and HSV, the plane
people know from other tools. Whether Display P3 is offered now:
planned, with the wide-gamut work and not here.

**Done when.**

- [ ] each space's conversions match published values, and a set of
  colors goes there and back within one 8-bit step
- [ ] a test types each channel in each space and finds the color, and
  its own digits unmoved
- [ ] every channel is changed by keyboard alone and says its name,
  value and range
- [ ] the owner's look in the popover and the captain's portal

**Waits for** `16-defects:112-color-picker-clipping`.

**Spec.** §19.2, §19.8.

**Status.** Not started.
