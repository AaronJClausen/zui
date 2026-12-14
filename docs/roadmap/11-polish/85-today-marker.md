## 11-polish:85-today-marker — Today is marked so it reads as today

The calendar's mark for today looks like a focus ring, and does not say
what it means. Try several marks and choose one.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- Today is `calendar_today`
  (`core/zui_widgets_data/zui_widgets_data.zig:1646`, `:1651`), a part
  that loses to a selected or in-range day, so today inside a range is
  not marked at all.

**Plan.** Draw today's mark on top of the day, inset by the border width
and a gap, so it shows over a selection or a range, and try in the
review:

- a border alone, inset, on top;
- a fill of another color with no border, its text's color chosen for
  contrast against it;
- a fill and a border, the text likewise;
- any of these with a tooltip, "Today", on hover;

and let the owner choose. The tooltip's word is the application's to
replace.

**Done when.**

- [ ] today is marked over a selected day and inside a range, in a test
  of the commands
- [ ] its text meets contrast in every scheme and color adjustment
- [ ] the owner has chosen the mark

**Waits for** `11-polish:83-date-range-shapes`.

**Spec.** §19.2.1.

**Status.** Not started.
