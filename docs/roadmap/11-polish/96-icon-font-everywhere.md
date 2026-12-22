## 11-polish:96-icon-font-everywhere — Every app draws its icons

No icon shows anywhere in the tour, the review or the test card: their
targets load no icon font, so every widget's icon is missing or falls
back to a character. The bundled Tabler subset is loaded by every app,
and gains the symbols the widgets improvise today.

**Grounding** (at `707ec52a`, from the owner's review on 2026-12-18).

- `zui_fonts.tabler_icons` (`text/fonts/zui_fonts.zig:54`) is a 51-glyph
  subset of Tabler Icons 3.52.0, MIT, with its licence beside it;
  `zui_icons` names its glyphs and `tabler` is the design's `IconSet`.
- ARCHITECTURE.md §7 records the gap, unqueued: "without an icon font,
  which no target of the tour loads", the breadcrumbs', dropdown's and
  disclosure's chevrons fall back to "›", "v" and ">", and a check, an
  alert or an application's icon is not drawn, counted in
  `Diagnostics.missing_icons` (`core/src/context.zig:192`); the same for
  menus' checks, toasts' and banners' tone icons, the sort arrows and
  the tree's chevrons.
- `zui.design.Icon` has no left chevron, calendar or clock, and the
  subset has no sun or moon, so the calendar's month buttons are text
  glyphs (`11-polish:77-alignment-pass`) and the clock's phases are
  drawn from boxes (`11-polish:87-clock-face`).
- Loading a font changes every target and the published page's licences
  (`hosts/web/build.zig`'s `site_scripts` writes them).

**Plan.**

- **Load it everywhere:** the tour, the review, the test card and the
  template load `zui_fonts.tabler_icons` as the design's icon font, on
  every host and renderer, the web's among them, and the site ships its
  licence.
- **Cut the subset again** from the same webfont with the glyphs the
  widgets need and draw otherwise: a left chevron, a calendar, a clock,
  a sun, a moon and a sunrise or sunset, and `zui.design.Icon` names
  them; `zui_fonts.zig`'s command is updated.
- **Drop the fallbacks** the font makes needless, and draw the clock's
  phases and the calendar's arrows as icons.
- The test card's and the review's approved images change where icons
  appear; the owner approves them.

**Done when.**

- [ ] `Diagnostics.missing_icons` is 0 on every tour screen and every
  review permutation, on the native and web targets
- [ ] the clock's phases and the calendar's arrows are icons
- [x] the site ships Tabler's licence, checked by `test-site`
- [ ] the owner's look at the tour and the review with icons

**Waits for** nothing.

**Spec.** §18.6, §19.2.

**Status.** In progress: built but for the icons' contrast; then the
owner's look.

Built: the subset was cut again from `@tabler/icons-webfont` 3.52.0 (its
51 glyphs' outlines and metrics compared equal to the old subset's, and
the pinned glyph index of `chevron_down` is unchanged) with four glyphs
more, `sun`, `moon`, `sunrise` and `sunset`; the chevron left, calendar
and clock were in it already, unnamed by the design. `zui.design.Icon`
names `chevron_left`, `calendar`, `clock`, `sun`, `moon`, `sunrise` and
`sunset`, `zui_icons.tabler` gives each its codepoint. The tour, the
review and the test card each add `tabler_icons` to their `Typeface` and
set their designs' `icons` and `type.fonts.icons` (the tour at run time,
on a copy of each offered design, since the font's index is known only
once the fonts are added); on the web the site's page and `tour_fonts`
carry the font, and `test-site` fails when the site lacks any font's
licence, Tabler's with its words. The terminal paints an icon's
private-use codepoint as a small square. `Diagnostics.missing_icons` is
0 on every screen of the tour in every design
(`no screen of the tour misses an icon`), and the review's glance walk
asserts the same for every permutation.

The tour now adds 8 fonts, the most `zui_truetype.Text` takes.

The calendar's month buttons now draw `chevron_left` and `chevron_right`
(turned the other way right to left) and the clock's phases draw
`sunrise`, `sun`, `sunset` and `moon`, through `Widgets.icon` (03a of
the orchestrated run).

The widgets keep their text fallbacks, by the owner's choice of
2026-12-21: an application that loads no icon font still draws "›", "v"
or ">" where a chevron goes, and every app of zui's loads the font.

Remains: the review's glance audit finds four text-contrast failures
once icons draw (the text field's, and two toast previews'), in widgets
this part does not own; the approved review and test-card images, the
test card's fonts fingerprint in its README and the terminal snapshots,
which change where icons or the fonts appear; the owner's look.
