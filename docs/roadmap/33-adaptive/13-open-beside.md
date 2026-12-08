## 33-adaptive:13-open-beside — Open beside

The user puts two documents or two vessels side by side.

**Grounding** (at `cd746798`).

- Ids are global to a frame (SPEC.md §10.2), so the same pane declared
  twice collides unless its ids are keyed by what it shows.

**Plan.** A pane declared once per thing it shows, its ids and state
keyed by it, opened only by the user: from a menu, by a modified click
or by dragging. Where there is no longer room, the panes become tabs,
and come back when there is.

**Done when.**

- [ ] two vessels are compared in the tour, each with its own scroll
  offset, focus and drafts
- [ ] narrowing the window and widening it again restores both
- [ ] nothing opens beside without the user's action

**Waits for** `33-adaptive:12-wide-windows`.

**Spec.** §10.2, §12; the section on `zui_adaptive`.

**Status.** Not started.
