## 16-defects:93-systemic-snapping — One snapping rule, so designed alignment survives to the pixel

Across the tour and the review, parts that are designed centered, equal
or aligned land a device pixel off: a label a pixel to one side, an
inset a pixel larger on one side than the other, a rounding in the wrong
place. Fixed one place at a time, it would take thousands of fixes; the
cause is how and where the frame is rounded, and it is fixed there,
once, for every part.

**Grounding** (at `cbe05168`, from the owner's review on 2026-12-18).

- Layout places every box in fractional units; emission rounds each
  element's rectangle to device pixels afterwards, element by element
  (`snap`, `snapElement` and `snapInFixedParent`,
  `core/src/emission.zig:429`, `:445`, `:466`), so a child is rounded
  without regard to where its parent landed, and two edges designed
  equal round apart.
- `16-defects:85-steady-snapping` mended the fixed axes and a floating
  child in a fixed parent; its **Changes** record what it left: a
  non-floating fixed child is not placed by its parent's snapped box,
  since doing so in emission cost the cell scenarios 55%, and keeping
  each element's snapped box in layout's position pass cost the box tree
  9.2%.
- Text is placed by `zui_glyphs`' layout of runs and the renderer's
  declared `glyph_placement`, apart from the boxes it sits in, and a
  label is centered by its line box, not its ink
  (`11-polish:77-alignment-pass`).

**What the sweep found.** `zui_testing.findMisplacements`, run over the
tour's 14 screens at 1440×900 (`apps/tour/src/misplacement_tests.zig`)
and every component's `glance` permutations
(`apps/review/src/tests.zig`) in the default design. It measures what is
drawn: the bounds of the frame's commands. `frame.inspect` gives the
layout's unrounded rectangles, which say what was meant to be equal.

| App | Kind | 1 | 1.25 | 1.5 | 2 | All |
|---|---|---|---|---|---|---|
| tour | inset | 0 | 180 | 13 | 5 | 198 |
| tour | centering | 41 | 118 | 18 | 16 | 193 |
| tour | floating centering | 14 | 14 | 0 | 0 | 28 |
| tour | gap | 0 | 43 | 24 | 0 | 67 |
| tour | size | 0 | 0 | 0 | 0 | 0 |
| tour | edge | 0 | 2 | 0 | 0 | 2 |
| tour | ink | 4 | 27 | 21 | 11 | 63 |
| review | inset | 2 | 20 | 12 | 0 | 34 |
| review | centering | 32 | 401 | 242 | 1 | 676 |
| review | floating centering | 66 | 33 | 16 | 77 | 192 |
| review | gap | 0 | 46 | 47 | 0 | 93 |
| review | size | 0 | 0 | 0 | 0 | 0 |
| review | edge | 0 | 0 | 0 | 0 | 0 |
| review | ink | 60 | 97 | 110 | 127 | 394 |

A part on every screen counts on each: the tour's 551 are 276 once each,
and the navigation rail alone is 11 insets a screen at 1.25. The causes
were told apart by rounding each finding's edges again, alone, and
comparing that with what was drawn. Of the 1483 findings that are not
ink:

- **The odd pixel falls on either side: 975** (tour 187, review 788). A
  centered part leaves an odd number of pixels, its origin lands on half
  a pixel, and `@round` takes it up or down by where its parent happens
  to be. The title bar's 36-unit controls in its 48 units, at 1.25:
  placed 7.5 and 7.5, drawn 8 and 7. From `snap` and `snapElement`. Of
  all the centered parts that leave an odd pixel, some 1700 have it
  before them and 1200 after, so neither side is today's rule; the query
  asks for it after, as `placedAlong` puts it for a floating part, and
  allows either side in a mirrored row.
- **Equal insets on half a pixel: 188** (172, 16). Both edges round the
  same way, right or down, so one inset grows and the other shrinks,
  though the content could stretch to hold them equal. The rail's rows,
  at 1.25: 22 units declared, placed 27.5 and 27.5, drawn 28 and 27.
  From `snap` and `snapElement`.
- **A fixed length keeps its size and its neighbours do not know: 165**
  (76, 89). Its start is rounded and its rounded size added, so its far
  edge is not where that edge rounds alone, which is where its child,
  sibling or parent draws. The tick box of 17 in a row of 36, at 1.25:
  placed 11.875 and 11.875, drawn 11 and 13. The 46-unit controls, 57.5
  pixels, are most of the review's. The same cause makes neighbours
  without a gap overlap by a pixel (the table's rows, the map's vessel
  markers) and both `edge` findings. From `snapElement`'s
  `@select(f32, sized, …)`.
- **Equal gaps on a fraction of a pixel: 125** (53, 72). Each gap is
  what its two rounded edges leave. The dashboard's tide windows, gap 1
  at 1.25: placed 1.25, drawn 1 and 2. From `snap` and `snapElement`.
- **A floating part is placed in a box its parent is not drawn at: 30**
  (0, 30), the farthest off. `placedAlong` works the parent's own place
  out from *its* fixed parent and floors, while `snapElement` draws that
  parent, which does not float, by rounding its origin. The toggle's
  thumb of 20 in a track of 24 in a control of 28, at 1.25: placed 2.5
  and 2.5, drawn 1 above and 4 below. Also the slider's thumb, and both
  in the property grid. From `snapInFixedParent`.

Of the 457 ink findings, measured again at 16 times the size, where
rounding hardly shows:

- **The glyphs' own shape: 244** (9, 235). The ink is over a pixel
  lopsided before any rounding: side bearings ("12" in a calendar's day,
  "Book" in a button), and icons and signs drawn off the middle of their
  em. The empty state's icon, at 1: placed 24 and 24, ink 25 and 28; at
  2, 49 and 56.
- **Rounding: 166** (46, 120), where the shape is within half a pixel of
  even. "Submit request" at 1.25: line box placed 7.5 and 7.5, its
  capitals 16.2 below the button's top and 18 above its bottom. From the
  line box's rounding in `emitText`, the baseline's in
  `RunMetrics.baselineIn`, each pen's in `glyphPositionOf` and the whole
  pixel size of `rasterPixelSize`; how the 166 divide among these four
  is not measured.
- **Both together: 47** (8, 39).

*What the query does not count, or counts with care.* A faintly covered
edge pixel once counted as a whole pixel of ink; ink edges now follow
their coverage. A label is measured down from its capitals' top to its
baseline, so a descender is no finding. An odd pixel beside a part that
cannot stretch, a fixed length or a text in a box that fits it, is
allowed after it, since no placing removes it. Two thirds of the
findings that are not ink (976 of 1483) have a text's line box as the
part: the layout does place it a pixel off, but the eye sees only its
ink. The 244 of the glyphs' own shape are true of what is drawn and not
the layout's to mend. Undrawn edges, paths, charts and wrapped rows'
insets are not judged.

**For the rule in the layout.** Placing children in device pixels from
the parent's snapped box, in `placeChildren`, `placeLines` and
`placeFloating`, would mend all five layout causes, provided that it
rounds an inset or a gap once and uses it on both sides, gives a
stretching child what is left between two rounded insets, puts the odd
pixel after centered content, starts a sibling from its neighbour's
drawn end, and gives emission the same box a floating child was placed
in. It must also reach a box fitted to its content: a fitted size
rounded apart from its content's and padding's pixels leaves an odd
pixel, which the query allows after the content but not before it. It
would not mend ink. A line box on whole pixels steadies the baseline,
but `baselineIn` still rounds the line box's half leftover, each pen
still rounds, and a glyph's own shape stays; those are
`11-polish:77-alignment-pass`'s, and the counts for `ink` should fall
without reaching zero. Nor would it change what rounds itself:

- `Ui.pixelsPerUnit()` has one caller in a widget, `wholeSteps`
  (`core/zui_widgets/zui_widgets.zig:7921`), used by the scrollbar for
  its thumb's insets (`:5054`, `:5055`) and thickness (`:5094`). It
  repeats what the rule would do, and can go once the rule is in.
- Three widgets round a share to whole units, not pixels: the checkbox's
  mark (`:1112`), a separator in a groove (`:5616`) and a skeleton's
  line (`:7254`). They are lengths, which the rule rounds again.
- Emission's own `wholeSteps` and `lineWidthInWholeSteps` (rings,
  dividers, shadows) and `contentOrigin` (paths) round lengths and
  origins apart from an element's box, and none of them is judged here.

**The rule, in the layout.** SPEC.md §8.2 states it: lengths are rounded
to whole device steps before they are laid out, shares carry what they
round away, and centered content leaves its odd step after it.
`Frame.position` and `Frame.size` hold the boxes that are drawn, so
`snapElement`, `snapInFixedParent` and `placedAlong` are gone from
emission, and hit testing, `rectOf` and semantics read the same boxes.
Run over both apps again, the sweep finds nothing the layout decides:

| Kind | tour before | tour now | review before | review now |
|---|---|---|---|---|
| inset | 198 | 0 | 34 | 0 |
| centering | 193 | 0 | 676 | 0 |
| floating centering | 28 | 0 | 192 | 0 |
| gap | 67 | 0 | 93 | 0 |
| edge | 2 | 0 | 0 | 0 |
| ink | 63 | 63 | 394 | 547 |

- **The query changed twice.** A mirrored row now asks for the odd pixel
  on the left, where it used to allow either side. And since a frame now
  holds rounded lengths, the query takes the same declaration at 1024
  times the scale to know what was meant to be equal. On the old layout
  the changed query still finds what it did in the tour, kind for kind.
- **Ink is what is left,** for `11-polish:77-alignment-pass`. By scale,
  the tour has 2, 16, 23 and 22, and the review 101, 166, 118 and 162.
  By screen: the dashboard, the harbour map and the berth request 8
  each, the voyage plan 6, clickable chaos, the incidents and the
  settings 5 each, telemetry 4, the cargo flow and the inspections 3
  each, the rest 2 each. By component: the calendar 278, the clock 37,
  the avatar stack 33, the button 30, the dialog 29, the popover 25, the
  tooltip 18, the avatar 17, the icon button 16, the badge 12, the code
  view 10, the empty state 9, the chip 8, the search field and the
  command palette 6 each, the menu 5, the async image 4, the text field
  3, the navigation list 1.
- **The review's ink rose by 153,** 146 of them the calendar's. A line
  box used to fall to either side of the middle; it is now always the
  odd pixel early, which adds to a digit's own lopsided bearings. No
  recorded count but `ink`'s rose.
- **The scrollbar keeps one rounding of its own,** of the inset its
  thumb's travel is worked out from; its thumb's thickness and its inset
  across are the layout's now.

What it costs, as `counts` measures it at a scale of 1, in instructions
of `endFrame` against `e956871e`:

| Scenario | Change |
|---|---|
| 4,096 boxes | +0.64% |
| 4,000 children of one parent | +0.88% |
| 1,000 texts, warm; cold | +0.77%; +0.18% |
| documents view | +1.98% |
| 3,000 cells, tooltip first; last | -12.30%; -12.58% |
| 1,000 cells, nested overlays | -8.10% |
| 4,096 interactive boxes | +0.65% |
| 1,000 labels | +0.59% |
| 1,000 message lookups | +1.62%, 12 instructions |
| `draw`: boxes; texts | 0.00%; -1.32% |

At a scale of 1.25, where every length is rounded, as first built and
after a second pass over its cost:

| Scenario | At 1 | At 1.25, first | At 1.25, now | Over the scale of 1 |
|---|---|---|---|---|
| 4,096 boxes | 1,314,978 | 2,229,693 | 1,521,917 | +69% first, +15.7% now |
| 4,000 children of one parent | 925,545 | 1,399,500 | 1,116,524 | +50% first, +20.6% now |
| documents view | 57,962 | 72,290 | 61,040 | +25% first, +5.3% now |
| 3,000 cells, tooltip first | 790,578 | 1,080,094 | 894,855 | +36% first, +13.2% now |

- **Where the first 222 instructions a box went,** in the box tree:
  placing children 118, of which most was set-up for each parent;
  rounding the declared lengths 90; dropping the errors of sums 14.
- **What cut them.** Children are placed by the pass every other frame
  uses, and the one that makes up half steps runs only for a parent that
  is itself half a step early or is overflowed by no more than rounding
  could cause: 118 to 17. The layouts an element owns are rounded in one
  sweep over their array, eight lengths at a time and the gap in the
  lanes the rules leave free, and a run of elements that share a static
  style shares its rounded copy: 90 to 27. Four boxes at a time drop
  their sums' errors: 14 to 3.
- **What is left,** 48 instructions a box in the box tree: 27 to round
  its lengths, 17 to place it, 3 for the errors of sums. The children of
  one parent add 12.5 each to share out a space that 1.25 no longer
  divides evenly. To save much of the 27, a layout would have to be
  rounded as it is declared, which is a cost at every scale.
- **No box moved** for it: a million random trees at ten scales, 31.5
  million boxes, are the first version's to the last bit.
- **Tried and dropped:** the reciprocal in place of the division when a
  length is rounded, which is no faster to a clock and moved one box in
  those 31.5 million by a step; and choosing between a length and a
  weight without a branch, field by field, 13 instructions a box dearer.
- **A frame at a whole scale is laid out as declared** and checked as it
  is placed; one that turns out to have a fraction is laid out again,
  once, and the frames after it look for fractions first.
- **Tried and dropped:** rounding every frame, which cost the box tree
  16%; and checking each padding against its box in pass 1, 3.6%.

**Two faults the rule had,** which 11 of those million trees showed by
breaking the invariant `overflow_while_shrinkable`, as none did before
the rule. Both are mended in the layout; no invariant is looser.

- **A wrapping row had one rounded gap for both axes,** whole columns,
  so in a terminal its lines were a fraction of a row apart, its height
  was no whole step, and the shares beside it did not add up: 10 trees.
  Its `line_gaps` are now rounded on the vertical axis. This moves boxes
  in 2,901 of the trees, all with a wrapping row and two different
  scales.
- **At a whole scale, rounding hid a fraction.** Shares are rounded
  there too, so a child held at a minimum of 3.757 came out 4, every box
  was on a step, and the frame passed for whole: 1 tree. A pass that
  rounds a share or a place now checks the length it is part of, and the
  frame is laid out again if that is not whole. This moves boxes in 2 of
  the trees. At scales of 1 and 2, 800,000 trees of fractional lengths
  are now what rounding every length first makes of them.
- **What still passes for whole:** fractions that add up to a whole
  length before anything is rounded, such as paddings of 0.5 on both
  sides of a box without children. Finding them takes a check of every
  padding, which cost 3.6%. No invariant breaks on one.

`core/src/tests/invariants.zig` lays out 21,000 random trees of
fractional lengths at whole, fractional and terminal scales, and both
shapes above by hand.

**A terminal's rows,** which the rule broke and no test saw. In the
title bar, "Berthline" stood a row below the controls beside it, and the
status bar's text was drawn over its top border. In the tour's 247
dumps, every screen in every design, 5,403 words stood in a border's
line, against 1,166 before the rule and 118 now, 102 of them the harbour
map's waves and 16 in a box of two rows with a line in each.

- **The cause is that a row is all a line can fill.** A line of text of
  1.5 rows takes two and is drawn in the first, and a border of one unit
  takes a row, and the layout knew of neither. In a bar of three rows, a
  text of one row is centered on the second and one of two rows starts
  on the first. In a bar of two rows under a line, the odd row goes
  after the text, which leaves the text on the line.
- **Putting the odd row before centered content,** the first idea, mends
  both bars and breaks others: a table's header moves onto the line
  below it (592 words, with the row of a text following the same rule),
  and without that second part a text of one row would leave the row of
  a text of two rows beside it.
- **What was done** (SPEC.md §8.2). The odd row stays after content. A
  text moves to the row its glyphs fill, which makes up the half row its
  box is early by, also through a box that is drawn; and content under a
  line above it alone is centered in the rows that line leaves. A
  column's padding beside a line keeps a row, and a line of text shorter
  than a row takes one. None of it runs on a grid of pixels, whose rows
  are as tall as they are wide.
- **What holds it.** `smoke` in `renderers/terminal/` fails when a line
  of text shares a row with a border or a divider around it, on every
  screen in every design. On the layout before this it fails on all 247;
  now on none, in each of the tour's three languages.
- **What it costs.** Nothing at a scale of 1, and at most 12
  instructions a frame at 1.25. A million random trees keep every box on
  a grid of pixels, to the last bit, and the test card's 28 images are
  the same bytes.

Most screens are taller than before the rule, since a text of one line
of 24 units takes two rows, not one and a half, and a gap of half a row
takes one. Rows down to the last text of each screen, on 180 by 56
cells:

| Screen | Before the rule | Now |
|---|---|---|
| dashboard | 52 | 57, so it scrolls |
| schedule | 34 | 40 |
| harbour map | 51 | 52 |
| cargo flow | 47 | 46 |
| telemetry | 53 | 52 |
| incidents | 38 | 43 |
| settings | 33 | 30 |
| handbook | 36 | 39 |
| request a berth | 43 | 45 |
| voyage plan | 42 | 50 |

The lists' rows are taller by 9% (vessels, manifests) and 20%
(inspections, which also show five photographs across, not six).

**On the clock,** `bench-compare` in benchmarking mode against
`7e2ffc83`, 2026-12-23, at a scale of 1 and with the other changes of
that day:

| Scenario | Before | Now | Change |
|---|---|---|---|
| 4,096 boxes | 119.8 µs | 114.8 µs | -4.3% |
| 4,096 static-styled boxes | 113.1 µs | 108.3 µs | -3.9% |
| 3,000 cells, tooltip first; last | 96.3; 90.1 µs | 78.2; 72.2 µs | -18.7%; -19.8% |
| 1,000 cells, nested overlays | 47.1 µs | 41.0 µs | -13.1% |
| 1,000 texts, warm | 71.9 µs | 72.0 µs | +0.3% |
| documents view | 5.6 µs | 5.7 µs | +1.7% |
| 1,000 labels | 58.9 µs | 59.7 µs | +1.4% |

Of all the times, one is called slower: declaring the static-styled
boxes, 27.9 to 28.5 µs (+2.2%). The 1,000 labels first took 10% longer
for 0.6% more instructions, which `counts` could not show. The emitter's
count of its commands lay beside its steps, and one read of both waited
for the count's write on every line of text; and a text's box, now
rounded, is wider or narrower than its line at random, which a branch
asked. The count has moved, and the branch asks the alignment first.

**Two leads from `11-polish:77-alignment-pass`,** worked around there
and not reproduced in the layout:

- In a list of millions of rows, the fixed height that stands for the
  rows above the first one shown is off by some pixels, its sum past
  what an `f32` holds, and the rows after it, taken for an overflow of a
  few rounded lengths, are moved up by half of that.
  `VisibleRows.spacer` is no longer of a fixed height.
- The rule rounds up from 1/512 of a pixel below the half, so two
  lengths of 17.498 that differ in their last bit come out as 17 and 18:
  the cargo flow's labels, at a scale of 1.5. `wholeSteps` rounds such a
  length at the half itself before it is declared.

**Plan.**

- **Find where it goes wrong, systemically.** A `zui_testing` sweep over
  the tour's screens and every component's `glance` permutations, at
  scales 1, 1.25, 1.5 and 2: each pair of insets, gaps and centerings
  the styles make equal, compared in device pixels after snapping, and
  each text's ink against the box it is centered in. Its count of
  differences is this item's measure, and its list, by cause, goes in
  this file before anything is changed.
- **One rule, in one place.** Positions are worked out in device pixels
  where the layout places children, from the parent's snapped box: an
  origin rounded once, sizes rounded, and what is left over given to one
  side by one rule, so equal insets round alike; emission then draws
  what layout placed, with no rounding of its own. Text's baseline and
  its centering follow the same rule.
- **Paid for in the layout's pass, not again in emission,** and measured
  against both of `16-defects:85-steady-snapping`'s failed attempts.
- Every renderer and the CPU reference draw the placed boxes unchanged;
  their conformance and the test card's approved images say so.

**Done when.**

- [x] the sweep finds no difference of a device pixel or more between
  parts designed equal, at every scale listed, over the tour and every
  component's `glance` permutations
- [x] a part's insets, gaps and centering need no snapping of their own
  in any widget
- [x] `counts` within 2% of the parent commit, and `bench-compare` in
  benchmarking mode calls no slowdown for the box tree and the cells
- [x] the test card's scenes are their approved images, or the owner
  approves the new ones
- [ ] the owner's look at the tour finds none left

**Waits for** nothing.

**Spec.** §8, §13.

**Status.** In progress. The sweep is done, and so is the rule in the
layout: the sweep found nothing left but ink, and `counts` is within 2%
of the commit before it in `core/` and `draw/`, both measured above. At
a scale of 1.25 the box tree costs 15.7% more than at 1, down from 69%.
A million random trees at ten scales break no invariant.
`core/src/tests/snapping.zig` holds insets, gaps, touching neighbors,
centering, tracks and scrolled rows to it at every scale, and a
terminal's texts to the rows its lines leave. The owner approved the
test card's new images and its terminal snapshots on 2026-12-23. The ink
is mended by `11-polish:77-alignment-pass`, and the sweep now finds
nothing. What remains is the owner's look at the tour.
