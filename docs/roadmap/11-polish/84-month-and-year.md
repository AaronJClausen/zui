## 11-polish:84-month-and-year — A calendar reaches a far month in a few clicks

Moving the calendar to a far date takes a click a month. The arrows
stay, and the month and the year each get a picker of their own.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `calendar` (`core/zui_widgets_data/zui_widgets_data.zig:1508`) moves
  only by its previous and next buttons.

**Plan.** The heading's month and year become buttons: the month opens a
grid of twelve, the year a grid of years in pages with its own arrows,
or a field to type one; each chooses and returns to the days. Keyboard:
Page Up and Down a month, with Shift a year. `earliest` and `latest`
bound both.

**Done when.**

- [ ] a `Driver` test reaches a date thirty years away in five actions
  or fewer, by pointer and by keyboard
- [ ] the grids have semantics and keyboard operation as every control

**Waits for** nothing.

**Spec.** §19.2.1.

**Status.** Not started.
