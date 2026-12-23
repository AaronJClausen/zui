## 36-selection:02-marquee — Research: selecting several things by dragging around them

Dragging a rectangle over empty space selects what it covers. zui has a
freehand lasso and nothing that selects elements by a rectangle; this
finds how it should work, and enters what builds it.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- `zui_widgets.lasso` (`core/zui_widgets/zui_widgets.zig:3835`) follows
  a pen, declines a mouse and a finger, and returns a path; it selects
  nothing. The tour does not use it: the harbour map has its own
  (`apps/tour/src/screens/harbour_map.zig:514`), which tests each ship
  against the path and always replaces what was selected. It reads Shift
  from key presses (`:457`), though a pointer now carries its modifiers.
- **Selecting several today:** the table by Ctrl+click and Shift+click
  (`core/zui_widgets_data/zui_widgets_data.zig:380`), though not by
  Shift and arrows; the tree only by Ctrl+Space; the node graph
  (`core/zui_widgets_views/zui_widgets_views.zig:844`) and the
  Inspections photos (`inspections.zig:592`) one at a time.
- Rows out of view are not declared, so a rectangle over a list must be
  turned into rows by arithmetic, and not by asking elements where they
  are.
- Nothing scrolls when a drag reaches an edge.
  `11-polish:31-rich-text-reordering` and drag and drop want that as
  well.
- A custom recognizer can be a module
  (`07-gestures:01-gesture-arbitration`); the core probably needs
  nothing.

**Questions to answer.**

- **Where a drag may start:** planned, on empty space past the drag
  threshold, and on an item only with a modifier, since items may be
  dragged themselves.
- **Touching or enclosing:** planned, touching, with enclosing as an
  option.
- **Modifiers:** none replaces, Shift adds, Ctrl or Command toggles, and
  Escape gives back what was selected before.
- **Touch:** planned, no rectangle, but a mode for selecting by taps; a
  long press already opens a menu.
- **The keyboard's way to the same selection,** which is needed whatever
  the pointer does: Shift with arrows, Page, Home and End, and Ctrl+A,
  in the table, the tree and a grid.
- **What an assistive technology hears** as many things become selected
  at once.
- **One model of a selection** (`KeySet`, an anchor and a focus) for the
  table, the tree, a grid, the node graph and the inspector.

**Plan.**

- Settle the questions against file managers, spreadsheets and design
  tools on each platform.
- Prototype `marquee` beside `lasso`, scrolling at an edge, and the
  arithmetic for even rows and grids, on the Inspections photos with a
  verdict given to all selected.
- Write SPEC.md §19.2's text and enter the items that build it: the
  keyboard's ranges first, as they need no gesture; then the rectangle;
  then its uses in the tour and the node graph.

**Done when.**

- [ ] every question has an answer in SPEC.md, or is open with its
  options
- [ ] the prototype selects photos that were not declared when the drag
  began
- [ ] the owner has tried it on the photos, and the building items are
  in the queue

**Waits for** nothing.

**Spec.** §11.4, §19.2, §19.2.1.

**Status.** Not started.
