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

- [x] a test finds a control column's controls on one edge in the first
  frame it is declared, and none changing width as a value changes
- [x] a member with its own width keeps it
- [x] `counts` within 2% of the parent commit, frames without a track
  unchanged, and `bench-compare` calls no slowdown
- [x] the tour's Settings opens with no flash, judged by the owner

**Waits for** nothing.

**Spec.** §3.3, §8, §19.2.

**Status.** Done; the owner found the tour's Settings steady on
2026-12-24. `bench-compare` in benchmarking mode calls no frame without
a track slower than `7e2ffc83` (2026-12-23,
`16-defects:93-systemic-snapping` has the table). An element joins a
track with `ui.shareWidth(track, width)` after its `open`; `TrackWidth`
is `shared`, `own` or `own_uncounted`, so a member may keep its width
and the track count it or not. A frame with a track fits its widths
again, once for each level of tracks inside tracks, and a frame without
one tests a bit. `Layout` and `Sizing` are unchanged.

- **Limit.** There is none of its own: a member is an element, so the
  arrays are sized by `max_elements` and that limit reports the
  overflow. They take 88 KiB of the reservation at the default 4,096
  elements, written only by a frame that shares widths.
- **Measured** with `counts --compare` against `7e2ffc83`, no scenario
  having a track: every declaration within one instruction, and every
  `endFrame` one or two instructions more. The box tree's is 1,306,601
  to 1,306,603, and the largest change is 737 to 739 (0.27%), in a frame
  with nothing but the root.
- **`controlColumn`** puts its slots in a track and keeps no width in
  `ui.state`, only which row was narrowest and how many there were.
- **The form of a `choice`.** `room` still comes from the last frame
  unless `controlColumnWith` is given the rows' width. The tour's
  Settings gives it, from the stage every screen shares and the paddings
  between, less a scrollbar's width whether or not one shows. One case
  is left: Settings as the very first frame of the application, when no
  stage has been laid out, where a `choice` whose segments do not fit is
  segments for that one frame.
- **`zui_appearance`** gets no track: its controls start beside their
  labels at their own widths and share no edge.
- **Still moving a frame after Settings opens,** measured with the
  tour's fake renderer from the dashboard, in five window sizes. No
  control column moves. In a section taller than the window (Appearance;
  Accessibility and Developer in a small one) the page narrows by the
  scrollbar's 24 units, since `scrollArea` learns that it overflows from
  the last frame, and the sliders of the appearance panel that grow
  narrow with it. In a window 900 wide the appearance panel also moves
  controls below their labels, since `rowWith` learns its room from the
  last frame. Neither is a shared width:
  `16-defects:100-last-frame-sizes` is for both.
