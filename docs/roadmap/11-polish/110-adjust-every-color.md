## 11-polish:110-adjust-every-color — A color adjustment reaches every color of the interface

Choosing a color adjustment changes almost nothing on screen. It shifts
every color the design resolves: the accent, the surfaces, the charts'
series and the statuses.

**How to take it.** Its first slice answers open decision 15, *What a
color adjustment changes*, with images of the tour under each adjustment
by each way; the rest is built once the owner has chosen.

**Where it is wrong.** At the source, `zui_design`, doing what SPEC.md
§18.4 says, so the spec changes first. The harbour map's literal colors
are the tour's own fault.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- `seedsFor` replaces three hues, those of danger, warning and success,
  and no other (`core/zui_design/zui_design.zig:752`). The two red-green
  adjustments give the same hues
  (`core/zui_design/color_adjustment.zig:130`); blue-yellow and
  monochrome move none, and only separate the statuses' lightness
  (`:144`), so monochrome is in color.
- The accent, the neutrals, the page and the eight categories pass
  unchanged (`zui_design.zig:692`, `:700`), and SPEC.md §18.4 says that
  the categories do. `core/zui_design/default_tests.zig:180` pins it.
- The harbour map's sea, land and buoys are literals
  (`apps/tour/src/screens/harbour_map.zig:112`).
- `17-draw:09-color-filter` filters every pixel after drawing and leaves
  this adaptation as it is. The two are different tools: resolved colors
  keep their contrast solved and cost nothing to draw, and miss images
  and literals; the filter reaches those and solves nothing.

**Plan.**

- A transform for each adjustment on every seed, before the ramps are
  built, so contrast is solved afterwards as it is now: hues that a
  vision confuses are moved apart, protan and deutan each by its own
  transform, and monochrome takes the chroma from every color.
- The categories are held apart under the vision's simulation, by
  lightness where hue cannot, and what cannot be held is reported in
  `Repairs`.
- The map's colors come from roles.
- SPEC.md §18.4 changes, and `17-draw:09-color-filter` so that the two
  never correct one color twice.

**Done when.**

- [ ] a test finds the accent, a tinted surface, every category and
  every status changed by each adjustment, and no chroma in any under
  monochrome
- [ ] every design meets its contrast targets under every adjustment
- [ ] simulated for its vision, no two statuses and no two categories
  are closer than §18.4's distance, or `Repairs` says which
- [ ] the owner's look at the Dashboard, a chart and the map under each

**Waits for** nothing for slice 1.

**Spec.** §18.3, §18.4, §22.

**Status.** Not started; next, slice 1, the ways compared in images.
