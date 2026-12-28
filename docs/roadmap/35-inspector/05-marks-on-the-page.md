## 35-inspector:05-marks-on-the-page — Marks over the application, and finding an element from it

Toggles in the inspector draw over the application what its layout is
doing, and a right click on the application finds that element in the
tree.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- The panel leaves its own subtree out of what it shows
  (`core/zui_debug/zui_debug.zig:370`); marks need the same.
- What can be marked: rectangles, direction, wrapping, floating,
  scrolling, gap, padding, transform and clip. There is no margin to
  mark (`35-inspector:01-inspector-in-spec`).

**Plan.**

- **Marks,** each its own toggle: boxes' borders; the direction of each
  row and column as an arrow; what lays an element out (row, column,
  wrap, float, scroll) as a tag; gaps and padding as tinted bands with
  their sizes; alignment; transforms, with the box before and after;
  clips; the hit areas.
- **For what:** the element hovered or chosen, its children, or
  everything, since everything on a full screen is more than can be
  read. Color is never the only difference between two marks.
- **Both ways:** hovering a row of the tree marks its element on the
  page; hovering the page while picking marks it and shows it in the
  details.
- **Picking,** switched on from the inspector or by a key: a right click
  opens the tree down to the element, scrolls to it and chooses it, and
  the application never sees the press. A second right click in one
  place goes to the parent. Escape ends it.
- The marks are declared after the application, take no space and no
  pointer, and never change its layout.

**Done when.**

- [ ] a test finds the application's own commands identical with every
  mark on
- [ ] a test right-clicks a nested element and finds exactly its
  ancestors opened, the element chosen, and no click in the application
- [ ] a mark on a transformed, clipped or scrolled element lies where
  the element is seen
- [ ] the owner's look over the tour's Dashboard and Schedule

**Waits for** `35-inspector:04-own-window`.

**Spec.** §19.7.6, and picking in §19.7.7: its hover, right click and
Escape, and what the application is given meanwhile.

**Status.** Not started.
