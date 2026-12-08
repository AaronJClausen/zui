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

- [ ] the Status says whether it is a defect, and on what evidence
- [ ] if it is, a test pins the corner of both circles in the default
  design, and the approved images that change are approved again by the
  owner

**Waits for** nothing.

**Spec.** §18.5, §19.2.

**Status.** Not started.
