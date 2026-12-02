## 06-text-and-layout:07-grow-basis — A grow basis

**Grounding.** Two `.grow` siblings holding "a" and "abcdefghijklmnop"
in 300 px came out 90 / 210, as with CSS `flex-basis: auto`, and there
was no way to ask for equal columns. **Plan.** `Sizing.basis`, and
`Sizing.grow_equal`. **Done when:** golden tests for both bases, with
the weight invariant. **Spec.** §8.1.

The zero basis is a rule, `Sizing.Rule.grow_from_min`, rather than a
`basis` field: `Sizing` had no room for one without padding, and two
two-byte fields (`rule` and `basis`) made the box tree's declaration
3.8% more instructions (436,050 to 452,435) with no change to layout.
`Sizing.grow_equal` is `.{ .rule = .grow_from_min, .amount = 1 }`, and
SPEC.md §8.1 records why. It comes after `grow` in the enum, so that
`fit`, `grow` and `grow_from_min` are one range: after `percent`, the
`switch`es over the rule cost the box tree's `endFrame` 2.6% more
instructions.

A `grow_from_min` child starts at its `min` and shares the parent's
content box by weight, as CSS `flex: 1`, but is never narrower than its
content's minimum, so a word never overflows a column: the others share
what it leaves, still by weight. Distribution holds it at that minimum,
and when a parent has one, `growFromMin` raises every growing child to
`clamp(start + share × weight, floor, max)` with one `share`, found by
walking up through the points where a child leaves its floor or reaches
its max. Parents without one keep `grow` as it was: the same walk for
the box tree's capped children cost 0.9% more instructions but ran 6.8%
slower on the wall clock, from its divisions.

Tests: golden layouts for a content basis (90 / 210) and a zero basis
(150 / 150), weights over the whole box, a child held at its content's
minimum with the rest shared 1 : 2, a max, a content and a zero basis
side by side, a zero weight, a `fit` parent, overflow, and rows down a
column. The randomized trees declare `grow_equal` and weighted
`grow_from_min` with mins and maxes, and check the weight invariant:
`grow_from_min` siblings that are neither at their floor nor at their
max have grown from `min` by one share of their weights.

`zig build counts` against `9b506be`, in a local Docker container: every
scenario within −0.51% to +0.02% (the box tree's `endFrame` 1,239,720 to
1,239,211, warm text's 1,033,320 to 1,030,421).
`zig build bench-compare -- 9b506be` (8 rounds) calls nothing slower
beyond the 0.1 µs resolution of depth 64 and the documents view; the box
tree's `endFrame` +1.6% (−1.3% to +3.3%, fastest 90.9 µs), the
static-styled tree's +2.6%, warm text's −5.7%, with the same
instructions: code placement, as
`06-text-and-layout:06-line-break-segmentation` found.
