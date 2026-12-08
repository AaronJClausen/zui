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

- [ ] the Status says whether it is a defect, and on what evidence
- [ ] if it is, at 2, every control of `zui_widgets` holds its line of
  text, centered, in each density, and a test checks it
- [ ] if it is, at 1, the command hashes are unchanged

**Waits for** nothing.

**Spec.** §18.5, §18.6, §19.2.

**Status.** Not started.
