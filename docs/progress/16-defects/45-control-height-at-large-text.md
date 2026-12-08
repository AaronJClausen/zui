## 16-defects:45-control-height-at-large-text — Whether controls should grow with the text scale

A control has room for its label at a text scale of 2.

**Grounding** (at `6e82397c`, seen in the template's images, not yet
confirmed as a defect). At a text scale of 2, the template's form and
settings screens draw buttons, dropdowns, checkboxes and radio buttons
at the height they have at 1. Their labels nearly touch the bottom edge
or sit below the center of the box beside them. `control_heights`
follows the density and the pointer alone
(`core/zui_design/zui_design.zig:354`), and a radio's row is `.fixed` at
it (`core/zui_widgets/zui_widgets.zig:4997`). SPEC.md §18.5 has the text
scale reach padding by half, and the audit reports nothing.

**Plan.** First find out whether this is a defect: measure each
control's line of text against its height at 1.5 and 2 in each density,
and decide whether §18.5 means heights to stay. If it is not, write down
why in the Status, and close the item with no change to the code. If it
is, a control is at least as tall as its line of text and its padding,
its label centered, and SPEC.md says so; at a text scale of 1 every
command stays as it is.

**Done when.**

- [x] the Status says whether it is a defect, and on what evidence
- [x] if it is, at 2, every control of `zui_widgets` holds its line of
  text, centered, in each density, and a test checks it
- [x] if it is, at 1, the command hashes are unchanged

**Waits for** nothing.

**Spec.** §18.5, §18.6, §19.2.

**Status.** Done. It is a defect. No recorded decision keeps heights at
large text, and §18.5 pads by half the text scale "so large text has
room"; a control's vertical room is its height, which did not grow. A
line taller than its control also starts at the control's top, so its
label hung up to 8 units below the center.

Each control's line of text in its height, as laid out before the
change, in the default design:

| Control | Scale | compact | comfortable | roomy |
|---|---|---|---|---|
| medium and large button, text and search field, dropdown and its options, navigation, menu item, disclosure, tree row, stepper's buttons (a large button is 8 taller) | 1 | 24 in 28 | 24 in 36 | 24 in 44 |
| | 1.5 | 32 in 28 | 32 in 36 | 32 in 44 |
| | 2 | 40 in 28 | 40 in 36 | 40 in 44 |
| tab | 1 | 20 in 28 | 20 in 36 | 20 in 44 |
| | 1.5 | 28 in 28 | 28 in 36 | 28 in 44 |
| | 2 | 36 in 28 | 36 in 36 | 36 in 44 |
| segment, pill tab | 1 | 20 in 26 | 20 in 34 | 20 in 40 |
| | 1.5 | 28 in 26 | 28 in 34 | 28 in 40 |
| | 2 | 36 in 26 | 36 in 34 | 36 in 40 |
| checkbox, radio button, toggle | 1 | 24 in 24 | 24 in 28 | 24 in 32 |
| | 1.5 | 32 in 24 | 32 in 28 | 32 in 32 |
| | 2 | 40 in 24 | 40 in 28 | 40 in 32 |
| small button, chip, breadcrumb | 1 | 20 in 24 | 20 in 28 | 20 in 32 |
| | 1.5 | 28 in 24 | 28 in 28 | 28 in 32 |
| | 2 | 36 in 24 | 36 in 28 | 36 in 32 |

A number stepper's value, a link, a table's rows, a toolbar's bar and a
time field already grew to their line, with no room around it.

`zui_design.resolve` now gives each of `control_heights` the line and
the room around it, as §18.5 says, so at 2 a small, medium and large
control is 40, 46 and 58 tall at compact, 46, 58 and 70 at comfortable,
and 52, 70 and 82 at roomy. Marks keep their size, by
`Tokens.control_height_growth`. Tests lay out the controls of
`zui_widgets` and the rows, days and segments of `zui_widgets_data` at
every spacing and scale. At 1 the heights are unchanged, and so are the
template's images and the scripted review's hashes; `zig build counts`
is unchanged.

The scripted review's snapshot
(`apps/review/snapshots/session.verdicts.zon`) changed in 13 hashes, of
buttons and chips at 200%, and in no key or judgement; the recorded
token hashes of the shipped designs are unchanged.
