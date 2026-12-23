## 16-defects:98-steady-corners — A part's corners hold still while its children change

A menu, a list or a card changes its own corner radius when the pointer
enters a child beside its corner. A corner, once worked out, stays as it
is through hover, press and focus.

**Where it is wrong.** At the source, in the core. No skin or call site
can mend it.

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
- It came with `16-defects:92-concentric-corners`, whose rules are the
  interim ones until `11-polish:101-corner-system`, which is why this
  need not wait for it. SPEC.md §18.7 says an undecorated child is
  looked through, and not that hover may change that.

**Plan.**

- A declared radius leads whether or not the part is painted: with
  nested corners on, a decoration that has only a radius is kept as
  shaped but not drawn.
- What draws, and what walks up to a parent
  (`core/src/emission.zig:1185`), still skips such a part; so do
  `childAcrossCorner` (`core/zui_testing/frame_queries.zig:66`) and the
  audit (`core/zui_design/audit.zig:476`).
- SPEC.md §18.7 says so in the same commit.

**To settle.** Which radius is the steady one: planned, the one shown on
hover today, concentric with the child, as decided on 2026-12-18. The
other is the declared one, which gives up nesting there. Resting menus
and cards change their look, so approved images change once.

**Done when.**

- [ ] a test in `core/src/tests/corners.zig` finds a parent's drawn
  radius equal with its corner child idle, hovered, pressed and focused
- [ ] the same holds over the tour's screens, each corner child hovered
- [ ] `counts` within 2% of the parent commit
- [ ] the owner's look at menus, dropdown lists and cards

**Waits for** nothing.

**Spec.** §18.7.

**Status.** Not started.
