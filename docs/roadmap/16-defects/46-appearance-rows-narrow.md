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

- [ ] the Status says whether it is a defect, and on what evidence
- [ ] if it is, the panel passes the audit at 360 units at text scales
  of 1 and 2, with nothing scrolling sideways
- [ ] if it is, the workaround is gone from
  `examples/template/src/screens/settings.zig`

**Waits for** nothing.

**Spec.** §19.2; the section on `zui_appearance`.

**Status.** Not started.
