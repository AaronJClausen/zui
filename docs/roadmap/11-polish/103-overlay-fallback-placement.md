## 11-polish:103-overlay-fallback-placement — An overlay that does not fit moves until it does

An overlay keeps its content on the stage: it takes its asked-for
placement where it fits, and otherwise falls back through other
placements and anchors, in a set order, before being slid or clamped.

**Grounding** (at `d06ca42c`). The owner asked for it on 2026-12-21. In
the review, `Popover`'s *beside* permutation right to left, at 200%
text, opens on its opener's trailing side and runs off the stage's left
edge, cutting its text. Placement is `placeBeside`
(`core/zui_widgets/zui_widgets.zig:7385`), `shiftOntoStage` (`:7440`),
which slides along one axis, and `placeAtPoint` (`:7471`), which flips a
context menu where the side asked for has no room.

**Done when.**

- [ ] the order of fallbacks for each placement is written in SPEC.md
  §19.2
- [ ] a test finds every overlay, at every placement, alignment,
  direction and text scale, inside the stage where any placement fits,
  and placed by the order where none does
- [ ] the owner's look at the review's overlay permutations

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Built: SPEC.md §19.2 lists each overlay's order of
fallbacks. `placeBeside` tries the side asked for, its opposite, then
the two across it (toward the line's end first for below and above;
below first for leading and trailing), taking the first with room whose
length along the stage fits; on that side a start-aligned panel lines up
with its opener's end edge where only that keeps it whole, then slides;
where no side has room it takes the one it runs over least and is
clamped onto the stage, keeping its top and reading-start edges. A
dropdown's list is placed by it too, asking for below; a context menu
now slides onto the stage where neither way from the pointer has room.
The origin still follows the side and corner taken. Pinned in
`core/zui_widgets/overlays_tests.zig`: every menu, popover, tooltip and
dropdown list, at every placement, both alignments, both directions,
text scales 1 and 2, nine opener positions and two stages, lies inside
the stage on the first side of the order that fits, and placed by the
order where none does; the start-to-end alignment fallback in both
directions; the review's menu and popover previews, `Popover` *beside*
right to left at 200% text among them, inside a 560 × 400 stage; and a
context menu at every point, direction and text scale. Waiting on the
owner: a look at the review's overlay permutations (`Popover` *below*
and *beside*, `Menu`, `Tooltip`) right to left at 200% text.
