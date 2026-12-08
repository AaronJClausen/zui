## 33-adaptive:11-short-windows — Short windows and glance views

A wide, short window is laid out for being short, and a small one can
show a view made for it.

**Grounding** (at `cd746798`).

- A breakpoint on width alone treats a window of 1600 by 240 units as a
  large one.

**Plan.** Where height is scarce, the title, tabs and toolbar share a
row and the status bar folds into it, navigation moves to the side,
lists and forms take columns, and a dialog puts its parts side by side.
A page may declare a `glance` view for a strip or a small tile: another
view, not the page made smaller. It is chosen only in the `desktop`
idiom, where a small window sits beside other work; a phone always has
the whole application.

**Done when.**

- [ ] every strategy passes the device lab at 1600 by 240 and 800 by 300
  units, with its main content in view
- [ ] a page of the tour shows live berths in a strip and in a tile, and
  returns to where it was when the window grows

**Waits for** `33-adaptive:08-adaptive-components`,
`33-adaptive:10-page-strategies`.

**Spec.** The section on `zui_adaptive`; §19.2.

**Status.** Not started.
