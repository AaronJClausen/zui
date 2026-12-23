## 16-defects:101-scrollbar-look — A scrollbar as wide as its thumb

The track is far wider than the thumb and lights up with it, and the bar
is gone before the eye finds it. The track takes the thumb's width and
holds still, only the thumb answers the pointer, and the bar stays twice
as long.

**Where it is wrong.** At the source, `scrollbar` and `scrollArea` in
`zui_widgets`, so every caller follows.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The track is as wide as the pointer's target floor
  (`core/zui_widgets/zui_widgets.zig:1171`), 24 units and 44 for a
  coarse pointer. The thumb is 6, 8 or 10 by density (`:1741`) and 4
  wider while hovered or dragged, so at the regular density the track is
  three times the resting thumb and twice the hovered one.
- The track takes the hovered state with the thumb (`:5053`).
- It fades after `scrollbar_idle_seconds`, 0.8 (`:1994`).
- These are `11-polish:28-containers-and-navigation`'s values, in
  SPEC.md §19.2 and in
  `docs/plans/default-ui-designs/exports/zui-default-design.json`; the
  owner's review replaces them.

**Plan.**

- The drawn track and the gutter are the thumb's width, and the target
  floor becomes a hit area apart from the look, as
  `11-polish:97-hit-area-apart` gave other controls, kept inside the
  scroll view.
- The track has one look, idle and hovered; hover and drag change the
  thumb's color.
- The bar stays 1.6 s before it fades.
- A second look, `narrow`, for `16-defects:102-scroll-areas` to use: a
  thin thumb over the content, with no gutter and no track, that widens
  under the pointer.
- SPEC.md §19.2 and the design's export change with it.

**To settle.** The one width: planned, the thumb's resting width, the
thumb no longer growing beside a gutter, so the two are equal in every
state. The other is a gutter of the hovered width in which the thumb
still grows. With a coarse pointer: planned, the same thin bar with a
44-unit hit area over the content's edge.

**Done when.**

- [ ] a test finds the gutter as wide as the thumb at every density,
  idle, hovered and dragged
- [ ] a test finds the track drawn the same under the pointer, and the
  thumb shown at 1.5 s and gone after its fade
- [ ] the thumb is still grabbed anywhere within its target floor
- [ ] the owner's look, in both looks

**Waits for** nothing.

**Spec.** §18.5, §19.2.

**Status.** Not started.
