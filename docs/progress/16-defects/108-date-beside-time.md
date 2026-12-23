## 16-defects:108-date-beside-time — A date and a time side by side share a middle

In the captain's delay report the date sits at the top of its row beside
a time input five rows tall. The two are centered on one line.

**Where it is wrong.** At the call site.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The row that holds both gives no `child_alignment`
  (`apps/tour/src/screens/captain_portal.zig:798`), so both start at its
  top. The arrival request's row is centered by `labeledRow` (`:543`).
- Wrapped rows center within each line when asked
  (`core/src/layout.zig:811`).

**Plan.**

- Center the row, and check every other place in `apps/` and `examples/`
  that puts a picker beside another control.
- Add the case to `11-polish:77-alignment-pass`'s list, so its check
  would have found it.

**Done when.**

- [x] a test finds the two controls' middles within half a pixel while
  they share a line, and neither overlapping the other once they wrap

**Waits for** nothing.

**Spec.** §8.1.

**Status.** Done with `11-polish:77-alignment-pass`: the delay report's
row is centered. `apps/tour/src/captain_portal_tests.zig` finds the two
controls' middles within half a pixel, and a test of `zui_widgets_data`
finds them apart once they wrap. No other picker in `apps/` or
`examples/` shared a row that did not center it, and the pass's check
finds such a row.
