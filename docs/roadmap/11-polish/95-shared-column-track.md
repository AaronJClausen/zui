## 11-polish:95-shared-column-track — Controls share a column's width in the frame they appear

A column of labeled controls ends every control on one edge, but it
learns the widest control's width from the frame before, so the frame a
settings page first appears in draws each control at its own width and
the next moves them to the shared edge: a visible flash. The layout
gives a column of cells one width, the widest cell's, in the same pass.

**Grounding** (at `f1d79fcb`, from the owner's review of the tour's
Settings on 2026-12-18).

- `controlColumn` (`core/zui_widgets/zui_widgets.zig:3569`,
  `11-polish:82-sibling-input-sizes`) keeps the widest control's width
  of the last frame in `ui.state` and gives each row's slot
  `fitPreferring` it, so the first frame has none.
- `Sizing.fitPreferring` (`11-polish:79-steady-dropdown-width`) is a
  preferred size an element is given, not one the layout finds among
  siblings.
- A module cannot know its siblings' widths in the frame it declares
  them without the frame before; this is what the core gains, as SPEC.md
  §3.3 asks before a feature moves into it.

**Plan.**

- **A shared track in the layout:** an element declares a track, and
  each element that names it takes the widest of their content widths
  (within their own minimum and maximum), resolved in the width pass
  before the rest of the row grows or shrinks, so every member has its
  width in the frame it first appears. Rows in a column, the cells of a
  grid's column and a form's labels are its uses.
- **Overrides:** a member with a width of its own, fixed or a share,
  keeps it, and the track takes it into account or not as the member
  says.
- `controlColumn` uses it and drops its `ui.state`; the tour's Settings
  and `zui_appearance` follow.
- **SPEC.md §8** says the track, written first.
- **Measured:** `counts` for frames without a track unchanged, and
  `bench-compare` in benchmarking mode calls no slowdown for the box
  tree.

**Done when.**

- [ ] a test finds a control column's controls on one edge in the first
  frame it is declared, and none changing width as a value changes
- [ ] a member with its own width keeps it
- [ ] `counts` within 2% of the parent commit, frames without a track
  unchanged, and `bench-compare` calls no slowdown
- [ ] the tour's Settings opens with no flash, judged by the owner

**Waits for** nothing.

**Spec.** §3.3, §8, §19.2.

**Status.** Not started.
