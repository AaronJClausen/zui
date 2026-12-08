## 16-defects:44-square-radio-buttons — Whether radio buttons should be round

A radio button can be told from a checkbox at a glance.

**Grounding** (at `6e82397c`, seen in the template's images, not yet
confirmed as a defect). `zig build look -- form` in `examples/template/`
draws each of `radioGroup`'s options as a rounded square, the chosen one
with a square dot, in `zui_design.default` with only its accent and
icons changed. `.radio_circle` takes the shape `.indicator`
(`core/zui_widgets/zui_widgets.zig:2463`), which is `.bubble` in
`default_shapes` (`core/src/design.zig:638`), so a circle was to be
expected; `radioCircle` (`:1706`) sets no corner of its own, as
`toggleTrack` below it does.

**Plan.** First find out whether this is a defect: find what gives the
circle its corner in the default design, whether the CPU reference and
the GPU renderer draw the same, and whether the approved look of the
radio group is square on purpose. If it is not, write down why in the
Status, and close the item with no change to the code. If it is, make it
a circle with a round dot in every design that does not ask for another
shape, and look at what else uses `.indicator`.

**Done when.**

- [x] the Status says whether it is a defect, and on what evidence
- [x] if it is, a test pins the corner of both circles in the default
  design, and the approved images that change are approved again by the
  owner

**Waits for** nothing.

**Spec.** §18.5, §19.2.

**Status.** A defect, fixed. The style was never square: `radio_circle`
and `radio_circle_selected` resolve to the `indicator` shape, a radius
of 65536 that emission clamps to 9, half the circle's side, so a probe
of `radioGroup`'s commands showed rectangles of radius 9. What made it
square is the family: `zui_design.resolve` gives every shape role
`factors.corner_shape`, which is `.continuous` in `zui_design.default`,
and a continuous corner at half the side is the superellipse |x|⁴ + |y|⁴
= r⁴, a squircle; the ring's inner edge, 3.5 at the selected option, is
a squircle too, so the dot read as a square. The checkbox is not
affected: it sets its own radius of 4. The approved look is a circle:
`docs/plans/default-ui-designs/exports/zui-default-design.json` gives
the radio's circle `"corner": "indicator"`, and the item's own Grounding
and the checkbox beside it ask that a radio be told from a checkbox at a
glance. `radioCircle` now draws `round` where its radius fills the
circle, so the ring and the dot are circles in every design that does
not ask for another shape; a design whose `indicator` is `sharp` keeps
its radius and its family. Pinned by "a radio's ring and its dot are
circles in the default design, as its indicator shape asks" in
`core/zui_widgets/tests.zig`. No approved image or verdict changed: the
test card has no radio, and the review's scripted session has none in
its verdicts. What else uses `.indicator` is drawn the same squircle
wherever a design's family is `continuous` and its radius is a full
circle: the slider's thumb, filled and empty track, the scroll and
progress thumbs and tracks, the tab indicator, the round icon buttons,
`banner_close`, `avatar_overflow` and the categorical avatars,
`skeleton_circle`, the empty state's illustration, the color swatches,
strips and handle, `calendar_day_selected` and the chart tooltip's
swatch. Whether those are to be circles in a continuous design, which
changes the look of every one of them, is the owner's to decide;
`zui_design.resolve` is where it would be one rule.
