## 33-adaptive:12-wide-windows — Ultrawide windows

Room past what a page can use goes to something useful, or is left empty
on purpose.

**Grounding** (at `cd746798`).

- A page that caps its line length leaves the rest of an ultrawide
  window empty, and no common pattern fills it.

**Plan.** The shell offers the room in order: each pane its ideal width;
supporting panes that were behind a toggle; the next level down beside
its parent, not in its place; then margins, with the main content near
the centre. Supporting panes appear by themselves only on a window's
change, on navigation or in room already reserved. Going deeper never
scrolls the column that was pressed: there is room for the next level,
or the page shows one at a time.

**Done when.**

- [ ] at 3440 and 5120 units wide, the tour's screens keep their line
  lengths, and their main content lies near the centre
- [ ] going three levels down and back moves the pressed column by 0
  units

**Waits for** `33-adaptive:08-adaptive-components`,
`33-adaptive:10-page-strategies`.

**Spec.** The section on `zui_adaptive`.

**Status.** Not started.
