## 11-polish:84-month-and-year — A calendar reaches a far month in a few clicks

Moving the calendar to a far date takes a click a month. The arrows
stay, and the month and the year each get a picker of their own.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `calendar` (`core/zui_widgets_data/zui_widgets_data.zig:1519` now;
  1508 at `e9467fb3`) moved only by its previous and next buttons.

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

**Status.** Built; the owner's review of the grids remains. The
heading's month and year are buttons (`month_button`, `year_button`)
that toggle a grid of twelve months (`month_picker`, three columns) or
of twelve years (`year_picker`, four columns, a page starting four years
before the shown one). In the months' grid the arrows move a year; in
the years' grid they page by twelve, and digits typed there go to that
year, as the type-a-year field of the plan. A click, Enter or Space
chooses and returns focus to the days, Escape returns without choosing,
and Page Up and Down move the cursor a year (months) or a page (years);
the days' Page Up and Down already moved a month, with Shift a year.
`earliest` and `latest` disable the months and years outside them. The
grids use the existing `calendar_day` parts and the navigation button's
look, so no part was added; `DateNames` gained the words `choose_month`,
`choose_year`, `previous_year`, `next_year`, `previous_years` and
`next_years`. The heading's month and year are two texts now, not
"November 2026". Tests in `core/zui_widgets_data/tests.zig`: thirty
years away in five actions by pointer (year button, two page arrows, a
year, a day) and by keyboard (focus the year button, Enter, type "2056",
Enter, Enter), the grids' roles, labels, selected and expanded states,
keys and bounds. No `plugins/zui/` change: its guide only lists
`calendar`.
