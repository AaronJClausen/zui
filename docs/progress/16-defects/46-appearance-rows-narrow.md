## 16-defects:46-appearance-rows-narrow — Whether appearance settings should fit a narrow window

The appearance panel can be used in a window 360 units wide.

**Grounding** (at `6e82397c`, seen in the template's images, not yet
confirmed as a defect). `panel`'s rows do not fit 360 units:
`labeledRowWith` gives the label a fixed column
(`core/zui_widgets/zui_widgets.zig:3355`) beside the control, and a
range also has a fixed 96 units for its value (`value_text_width`,
`core/zui_appearance/zui_appearance.zig:685`), which left the slider
under the 24-unit target. The template's settings screen works around it
below 560 units, stacking each label over its control in an area that
scrolls sideways at large text.

**Plan.** First find out whether this is a defect: audit `panel` with
every setting at 360 units and text scales of 1 and 2, and decide
whether the fix is this module's now or
`33-adaptive:08-adaptive-components`'s. If it is not, write down why in
the Status, and close the item with no change to the code. If it is, a
row with too little room puts its control under its label, and a control
too wide for the row wraps or becomes a dropdown; the template's
settings screen then calls `panel` at every width.

**Done when.**

- [x] the Status says whether it is a defect, and on what evidence
- [x] if it is, the panel passes the audit at 360 units at text scales
  of 1 and 2, with nothing scrolling sideways
- [x] if it is, the workaround is gone from
  `examples/template/src/screens/settings.zig`

**Waits for** nothing.

**Spec.** §19.2; the section on `zui_appearance`.

**Status.** Done. It was a defect, and this module's: `panel` laid every
setting out beside its label however narrow the window, and the adaptive
item (`33-adaptive:08-adaptive-components`) gives components a form for
a width, not a settings panel one that the module already owns.

*The audit* drew the panel of every setting in 360 units, with the
template's 16 units of padding, at text scales of 1 and 2, and flagged
elements past the window's edge. At 1 the panel was 723 units wide (166
elements past the edge): each row's control sat after a 160-unit label
column, and the 96-unit value of a slider, the segmented controls and
the color rows pushed past it. At 2 it was 941 wide, the label column
208 and the controls 400 to 650; a slider's value text, 169 units, also
ran out of its 96-unit box.

*What was built.* A row measures its room from the previous frame, the
rows of a panel inside a `percent(1)` box that no control can widen, and
a row wider than that room learns it needs more and moves to the next
arrangement: beside its label, under it
(`LabeledRowOptions.control_below`, a slider's or a switch's "System"
checkbox above it), and under it in a narrower form, where a choice
among few becomes a dropdown whose label wraps
(`DropdownOptions.wraps_label`), a color's buttons stack and its
swatches fill lines of the room's width, and a many-valued dropdown is
as wide as the room. It goes back to a roomier one when the room reaches
the width that arrangement needed. A slider's value box is the widest of
its texts, at least 96. The first frame at a new width shows the old
arrangement and the next the new, so a test or a host settles frames
before it reads. `panel` passes at 360 units at scales 1 and 2 with the
audit clean and nothing past the window, with
`zui_appearance/tests.zig`' new tests; `zui_widgets` has tests for
`control_below` and `wraps_label`. At 1200 units, at scales 1 and 2,
every command of the panel, of the theme alone and of the accent alone
is the same as before, but the slider values that were wider than their
96 units at scale 2. The template's settings screen calls `panel` at
every width, and its tests and images in every view pass.

*Limits.* A dropdown cannot be narrower than its longest word, and a
standalone `row` knows its room only as far as the window's edge. The
guides in `plugins/zui/` never taught the workaround.
