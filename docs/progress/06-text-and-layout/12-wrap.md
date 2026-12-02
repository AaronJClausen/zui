## 06-text-and-layout:12-wrap — Wrap

**Plan.** Wrapping for rows that opt in, compiled out without
`features.flex_wrap`, which `03-contracts:04-features` added; asking for
it with the feature off fails as a gated API does. **Done when:** golden
tests for wrapping under each alignment, and with the feature off,
`01-measure:03-instruction-counts-in-ci` counts are unchanged. **Spec.**
§8.1, §8.2.

A row wraps when `ui.wrapChildren()` is called after its `open`, not by
a `Layout.wrap` field as SPEC.md had it: a field's value is not known at
compile time, so it could not fail with
`"zui: wrapChildren() needs Config.features.flex_wrap = true"`, and
`Layout` has no byte free, so a field would make it 60 bytes, the size
that made the box tree's `endFrame` 6.7% slower in
`06-text-and-layout:08-aspect-ratio-and-natural-sizes`. The call sets an
element flag, the last free bit, and a column ignores it. SPEC.md §8.1
and §8.2 now say so, and that the work is spread over the existing
passes rather than in a pass of its own between distribution and
positioning, where a fit row's height could no longer follow its lines.

Pass 1 sizes a wrapping row from its children: as wide as one line, no
narrower than its widest child's minimum. Pass 2 breaks the children
into lines at the size each rule asks for before free space is handed
out, recording each line's first child in `Frame.starts_line`, an array
that is empty without the feature, then grows or shrinks each line as a
row, so a child wider than the row takes a line of its own and shrinks
to it. Pass 4 makes the row as tall as its lines, each as tall as its
tallest child and `child_gap` apart; pass 5 stretches a growing height
to its line; pass 6 places line by line, `child_alignment.y` placing the
lines as a group and each child in its line, `.x` each line along the
row, and reflects them when the row is mirrored. Dividers sit between
the children of a line, as tall as the line, and between the lines,
across the row. Each step is behind `features.flex_wrap` and out of
line, so a frame that does not wrap pays one flag test per parent, and
nothing without the feature.

Tests: every alignment of a two-line row, against the formula and once
by hand, and mirrored, the row reflected; growing children sharing each
line's free space; a text wider than the row on a line of its own,
wrapping; a fit row as wide as one line, narrowing in a narrower column;
a growing height stretched to its line; a floating child outside the
lines; a column that does not wrap; a gallery scrolling through its
lines; dividers in a line and between lines; and the compile error. The
test context turns the feature on, and the randomized trees wrap one
container in six, checking that each line fits unless it holds one
child, leaves space only when its growing children are at their max, and
lies below the one before, and still mirror exactly.

`zig build counts` against `0bd3ac2`, in a local Docker container, with
the feature off as in every benchmark: every declaration within ±2
instructions; warm text's `endFrame` unchanged (1,036,572), and every
other text scenario too; the box tree's −0.28% (1,261,249 to 1,257,778),
the documents view's −0.14%, 4,000 children's +0.06%, depth 64's −0.02%,
from `grow`, `growFromMin` and `shrink` taking the children to share
rather than the parent. Sharing the rest of distribution's steps with
the wrapping path had cost the box tree +1.47%, so `distribute` keeps
its own. `zig build bench-compare -- 0bd3ac2` (6 rounds): warm text's
`endFrame` −9.8% (101.4 to 91.4 µs) on the same instructions, back from
the drift of `06-text-and-layout:08-aspect-ratio-and-natural-sizes` to
`06-text-and-layout:11-right-to-left`; the box tree's +1.3% and the
static-styled tree's +1.2%, on fewer instructions; none called slower.
`zig build bench -- --check-targets`, over six runs, met every budget in
five: the box tree declares in 49.8 to 51.0 µs and lays out and emits in
93.6 to 95.0 µs, warm text in 90.5 to 91.2 µs; one run's box-tree
declaration came out at 65.3 µs, its other scenarios slower alike, on
code this item does not change.
