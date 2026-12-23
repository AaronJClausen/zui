## 11-polish:106-banner-placement — A banner spans its window, or sits within it

The training banner touches the window's edges and still has rounded
corners. A banner says which it is: full width, with square corners and
nothing around it, or inset, with space around it and the design's
corners.

**Where it is wrong.** The missing choice at the source, `zui_widgets`;
the tour's banner at its call site.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- `trainingBanner` (`apps/tour/src/tour.zig:723`) is declared straight
  into the root column, which has no padding (`:428`).
- A banner always takes the `container` shape
  (`core/zui_widgets/zui_widgets.zig:3007`), and `BannerOptions`
  (`:6945`) has no choice of placement. SPEC.md §19.2 says only that it
  spans its container.

**Plan.**

- `BannerOptions.placement`, `inset` by default and `full_width`.
  `full_width` has no radius and does not nest, and its line is drawn
  only on the side that faces the content.
- `inset` brings its outer space with it, from the spacing tokens, so
  that one option gives the whole look.
- Both in the `Banner` previews, SPEC.md §19.2 and the feature tour.

**To settle.** Which the training banner takes: planned, `full_width`,
since it speaks for the whole application; the Dashboard's, Settings'
and Schedule's are `inset`.

**Done when.**

- [ ] a test finds `full_width` with no radius at every corner setting
  and touching both edges, and `inset` following the setting with equal
  space around it
- [ ] the banner's Scenario dropdown still opens in place
- [ ] the owner's look at both

**Waits for** nothing.

**Spec.** §18.7, §19.2.

**Status.** Not started.
