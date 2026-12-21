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

**Status.** Not started.
