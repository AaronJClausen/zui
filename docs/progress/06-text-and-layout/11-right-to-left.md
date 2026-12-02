## 06-text-and-layout:11-right-to-left — Right-to-left layout

**Plan.** `Direction.right_to_left`, `Layout.mirrored`, and logical
padding, alignment and anchors, following the environment's direction.
**Done when:** golden tests mirror every alignment and anchor. **Spec.**
§8.1.

`Layout.mirrored` is `zui.Mirrored`, `.inherit`, `.yes` or `.no`: an
element is mirrored by its own, else by its parent's, and the root by
the environment's `direction`. A `?bool`, as SPEC.md had it, is two
bytes and would have made every `Layout` 60 bytes instead of 56, the
size that made the box tree's `endFrame` 6.7% slower in
`06-text-and-layout:08-aspect-ratio-and-natural-sizes`; SPEC.md §8.1 now
says so. `Direction` gains `right_to_left`, which reverses an element
for its own children alone, as CSS `row-reverse`, so in a mirrored
element it flows from the left. An element places its children from the
right when it is mirrored or `right_to_left`, not both: the position
pass lays them out as before, then reflects them across the parent's
box, which carries the padding (`left` is the start side), the alignment
on both axes and the scroll offset over with them, and a floating
child's position across the box it attaches to, which reflects its
anchor, attach point and offset. A mirrored text's `.start` and `.end`
swap, in the text record, so the text path does no work for it. A
reversed scroll container's horizontal offset grows to the left, and its
region carries `scroll_x_reversed`, so the wheel's physical delta moves
it the way the pointer goes. Dividers sit in the gap between two
children whichever way they flow. Positions and borders stay physical.

Nothing is paid for it in a frame that does not mirror.
`Frame.may_mirror` starts true only in a right-to-left environment;
otherwise the position pass looks at each parent's `direction` and
`mirrored` and, at the first that mirrors, starts again with a copy of
the pass that works out each element's `mirrored` and `reversed` flags.
Detecting it at declaration instead cost the static-styled tree's
declaration 5.4% more instructions, since a static style's layout is not
folded there.

Tests: each of the nine alignments of a row and a column, with uneven
padding, mirrored by the environment, by an ancestor's
`.mirrored = .yes` and by the row's own `right_to_left`, is the
left-to-right layout reflected; and one by hand. Each of the 81 anchor
and attach point pairs, for a parent, the root and an element target,
likewise, and a menu by hand. A text's alignments; `.no` and `.yes`
overriding the parent, and `right_to_left` in a mirrored row flowing
from the left; a mirrored scroller starting at its right edge and
following the wheel; a reversed row's dividers; a frame that cannot
mirror setting no flag. The randomized trees declare `right_to_left` and
`mirrored`, check that children start inside the content box at the
right for a reversed parent, and 500 of them, laid out in a
right-to-left environment, are the left-to-right trees reflected,
element by element.

`zig build counts` against `68545eb`, in a local Docker container: the
box tree's declaration +0.94% (436,051 to 440,150), one store per
element for the `mirrored` byte that was padding, and every other
declaration within +0.54%; the box tree's `endFrame` +0.82% (1,251,001
to 1,261,249) and depth 64's +1.00%, from looking at each parent's
`direction` and `mirrored`; the documents view's +0.86%; warm text's
+0.03% (1,036,264 to 1,036,572), and every other text scenario within
+0.05%. `zig build bench-compare -- 68545eb` (6 rounds): declarations
−1.1% to +0.3%; the box tree's `endFrame` +1.0%, the static-styled
tree's +1.8%, warm text's +1.5% (100.0 to 101.1 µs), with the same
instructions but 308; called slower only depth 64's declaration, one
step of its 0.1 µs resolution, and `initBuffer`, a startup time this
does not touch. `zig build bench -- --check-targets` meets every budget,
over three runs: the box tree declares in 50.4 to 51.0 µs and lays out
and emits in 92.1 to 93.2 µs, warm text in 101.3 to 101.7 µs.
