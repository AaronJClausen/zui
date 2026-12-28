## 35-inspector:03-inspector-view — The inspector, built from zui's own components

A tree that starts closed, beside a details pane that never moves.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- `zui_debug` imports only `zui` (`core/build.zig:380`). No widget
  module imports it, so it can import them.
- `zui_widgets_data.tree` takes the set of open nodes
  (`core/zui_widgets_data/zui_widgets_data.zig:476`), so closed is its
  default. It declares every open row (`:557`), has no way to say which
  row is hovered or to bring one into view, and a click chooses one row
  only (`:567`).
- `splitPane` (`:682`) and `codeView` exist.
- The Performance section is `32-stats:09-tour-without-readout`'s to
  remove.

**Plan.**

- **The tree,** closed but for its root, each row its kind, name and
  size with an icon, its text dimmed after it, and a search over names,
  kinds and text that opens the way to what it finds. What is open stays
  open from frame to frame.
- **The details pane,** in its own place whatever is hovered or chosen:
  a line that identifies the element and its path; the box, drawn to
  scale with its padding, gap and size; the layout in words ("a row, its
  children 8 apart, centered"); its styling with each color as a swatch,
  its role where the application offers its tokens (`zuiTokens`), and
  its corners, border, effects and text style; its floating, scroll and
  transform; and its semantics. A value left at its default is folded
  away.
- It follows the pointer until an element is chosen, and then stays with
  that one.
- **Diagnostics** as a list of their own with a count on its tab.
- **`tree` gains** what it lacks for everyone: only the rows in view
  declared, the hovered row reported, a row brought into view, and Ctrl
  and Shift clicks.
- The default design, whatever the application's own, with its own theme
  and text size.

**Done when.**

- [ ] a test finds only the root at first, and a node opened stays open
  as the application's frames change
- [ ] a test finds the details pane's rectangle unchanged as elements of
  every kind are hovered
- [ ] ten thousand elements, all open, declare only the rows in view
- [ ] the inspector passes the contrast and target audit in both schemes
- [ ] the owner's look, from images first

**Waits for** `35-inspector:02-snapshot-and-picker`.

**Spec.** §19.7.4, and its compile errors (§19.7.10); §19.2.1 for
`tree`.

**Status.** Not started.
