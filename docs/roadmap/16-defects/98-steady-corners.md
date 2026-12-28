## 16-defects:98-steady-corners — A part's corners hold still while its children change

A menu, a list or a card changes its own corner radius when the pointer
enters a child beside its corner. A corner, once worked out, stays as it
is through hover, press and focus.

**Where it is wrong.** At the source, in the core, and in each widget
that builds its decoration by hand and leaves the core's mark out.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- A padded container or popup takes its corners from the children in
  them (`core/src/design.zig:1208`); `leadAt` finds the child
  (`core/src/emission.zig:1140`) and the parent's radius becomes the
  child's plus the gap (`core/src/emission.zig:1106`).
- An idle menu item declares a radius and no fill
  (`core/zui_widgets/zui_widgets.zig:2716`). `keepsDecoration` keeps
  only a decoration that has a background, a border, a material or
  effects (`core/src/context.zig:2428`), so the item's radius is dropped
  with it, `leadAt` finds nothing, and the parent keeps the radius it
  declared.
- Hover gives the item a fill, so its decoration is kept, it leads, and
  the parent's corner jumps. A focus ring, a border, does the same.
- A widget that builds its decoration field by field may leave
  `nested_corners` out, so the core cannot learn from it that a fill is
  a state's: a banner's close button, a toast's action, the command
  palette's results and the color plane do (`bannerClose` and
  `toastAction` in `core/zui_widgets/zui_widgets.zig`, `paletteResult`
  and `colorPlane` in `core/zui_widgets_data/zui_widgets_data.zig`).
- It came with `16-defects:92-concentric-corners`, whose rules are the
  interim ones until `11-polish:101-corner-system`, which is why this
  need not wait for it. SPEC.md §18.7 says an undecorated child is
  looked through, and not that hover may change that.

**Plan.**

- Only a child painted at rest leads. A part painted only in some state
  is looked through in every state, by the part around it and by a part
  within it that follows its parent, so a corner beside it keeps the
  radius its part declares.
- The mark is `NestedCorners.painted_at_rest`, with a `lead` of
  `.itself` for a part that keeps its own radius. It fits in padding
  `NestedCorners` already had, so no decoration grows, and a context
  without nested corners has neither.
- `Tokens.look` sets it, since the resolver knows each part's surface
  and outline at rest. A border with an `offset` round nothing is taken
  for a focus ring where nothing is said.
- An application's own element that gains a fill in some state declares
  it; a frame cannot tell such a fill from one painted at rest.
- A selected result of the command palette counts as painted only in
  some state.
- `childAcrossCorner` and the audit need no change: the first judges a
  part by the radius it was drawn with, and the second reads no corner.
- SPEC.md §18.7 says so in the same commit.

**Settled.** The steady radius is the declared one, the one shown at
rest, as the owner chose on 2026-12-27. Resting menus and cards keep
their look, and no longer nest around items painted only in some state.

**Done when.**

- [x] a test in `core/src/tests/corners.zig` finds a parent's drawn
  radius equal with its corner child idle, hovered, pressed and focused
- [ ] the same holds over the tour's screens, each corner child hovered
- [x] `counts` within 2% of the parent commit
- [ ] the owner's look at menus, dropdown lists and cards

**Waits for** nothing.

**Spec.** §18.7.

**Status.** The core's part is done: the rule, the mark and what
`Tokens.look` marks, with tests of each state, of an application's own
item and of every pairing of declarations. Under Callgrind all 245
figures `counts` compares are the same as the parent commit's, +0.00%,
such as 1,312,156 instructions for `endFrame` of 4,096 boxes and 57,033
of the documents view. No core scenario nests corners, so that shows
what a frame without them pays, nothing, and not what one with them
does.

What remains:

- `bannerClose`, `toastAction`, `paletteResult` and `colorPlane` pass
  their look's `nested_corners` on. Until `bannerClose` does, the tour's
  test, *no container's corners change while the child at one is
  hovered, on any screen*, fails on the banner at the head of each
  screen: its right corners go from 16 to 24.5.
- Two tests in `core/zui_widgets/overlays_tests.zig` still expect a menu
  to nest around its focused item, and an item to say nothing.
- The owner's look at menus, dropdown lists and cards.
