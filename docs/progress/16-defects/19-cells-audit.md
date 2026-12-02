## 16-defects:19-cells-audit — Dashboard and Harbour map audit clean in cells

**Grounding** (at `304f6db`, with `11-polish:47-design-switcher`'s
changes). Audited with `zui_design.audit` on a renderer that lays text
out in 8×16 cells, after Tab focuses a control, two pages have findings
in every design, zui's default included, in light and dark:

- the Dashboard's berth rows, `dashboard.berth`, are targets 752 by 16,
  under the pointer's floor of 24: a row is `berth_row_height_in_cells`,
  one cell, tall (`apps/tour/src/screens/dashboard.zig:26`, `:685`);
- the Harbour map's wave rows inside `harbour_map.map`, drawn in cells
  by `waveGlyphs` (`apps/tour/src/screens/harbour_map.zig:718`), are
  #53555a on the sea's #4e6068, 1.14:1, in the default's light theme;
- its vessel tags, `harbour_map.vessel`, drawn as arrows in cells by
  `marker` (`:1253`), are 4.38:1 in light (#00823a on #def8e2) and
  2.80:1 in dark (#06823b on #0f3419), and one is #2269cd on itself,
  1:1.

In pixels both pages audit clean in every design. The tour's
every-screen audit leaves the two out in cells,
`screens_not_yet_audited_in_cells` (`apps/tour/src/tests.zig:374`), and
still declares them there with clean diagnostics.

**Plan.** Give a berth row in cells two cells of height, or make the
row's target the floor's height while its text keeps one line. Draw the
Harbour map's waves and arrows in cells in roles that meet their
contrast on the sea and on a vessel's own fill, as the pixel map's
plates do, and keep the 1:1 tag from drawing on its own color.

**Done when.**

- [x] the tour's audit test audits both pages in cells in every design,
  with no finding, and `screens_not_yet_audited_in_cells` is gone

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. Found on 2026-11-29 by `11-polish:47-design-switcher`.
A berth row in cells is two cells, 32 units, tall, so its target clears
the floor of 24. In cells the sea is its deep color alone, since no text
color keeps its contrast along a whole gradient, and a wave row is drawn
in whichever of the page's surface and text colors has the more contrast
on it. A vessel's arrow in cells sits on a fill of its own, a phase's
color with its partner role for the arrow, so no tag is drawn on its own
color. The pixel drawing is unchanged. The audit test lists both pages
in cells with the rest, in every design, light and dark, and
`screens_not_yet_audited_in_cells` is gone.
