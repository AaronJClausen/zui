## 11-polish:53-readouts — Readouts that keep their width, and the status bar

Live values that never move what is around them, and the tour's
performance strip replaced by a readout in a status bar.

**Grounding** (at `34442b3`). The tour's strip
(`apps/tour/src/tour.zig:449`) prints each `stat` (`:602`) in
proportional type into a box sized by its text, in rows whose siblings
follow it, so a value that grows a digit moves every stat after it, and
"on input (sleeping)" becoming "in 0.43 s" shifts its whole row. A text
can be measured while declaring (`ui.measureText`,
`core/src/context.zig:1278`), and the `numeric` role sets tabular
figures (SPEC.md §18.6). `zui_widgets_data` has a `statusBar`
(`core/zui_widgets_data/zui_widgets_data.zig:910`).

**Plan.** `zui_widgets.readout`: a value in the `numeric` role, in a
slot as wide as the widest text its options name, aligned to its end,
with a static unit after it, clamped to the slot, and changing at most
every `hold_seconds` (a quarter of a second by default) while the frames
between keep its last text; its `zuiPreviews`, its row in SPEC.md §19.2
and the feature tour. The tour's strip gives way to a compact readout at
the trailing end of a status bar (the loop's state, the last frame's
time and frames a second) that opens the performance panel, today's
strip and frame inspector together, pinned above it.

**Done when.**

- [x] a `zui_widgets` test declares a readout beside siblings over
  frames whose values change width, and no sibling's rectangle moves
- [x] the tour's test does the same for the status bar over frames of
  different timings, on every screen
- [x] the readout passes the audit in every scheme and density, and is
  in `core/tests/instantiate.zig`

**Waits for** nothing.

**Spec.** §18.6, §19.2.

**Status.** Done. `zui_widgets.readout` formats its value into a fixed
buffer of `readout_value_capacity` (32) bytes kept in its state slot,
and declares it at the end of a slot as wide as `widest` measured in the
new `readout` part, the `numeric` role, then its unit in `readout_unit`;
a value wider than the slot, or past the buffer, shows the overflow
text. Its text changes at most every `hold_seconds` (0.25 s), and while
a newer value waits it asks for a frame at the instant it may show.
`zui_widgets`' tests hold a readout's siblings still over 9.8, 12.4,
1234.5 and 9.8, and check the hold, the frame it asks for, the overflow
and the numeric role's font; `previews.Readout` is in
`previews.feedback`, so it audits clean in every scheme and density. The
tour's strip and floating inspector gave way to a
`zui_widgets_data.statusBar` ending in three readouts (the loop's state,
the last frame's time and the frames of the last second) that open the
performance panel, a pinned `popover` above it holding the strip's
counters as readouts and the inspector's contents, also on Ctrl+I. The
tour's test holds the status bar, its readouts and the stage still on
every screen for all four fake renderers over 0.05 ms to 1234.57 ms
("999+"), 1 to 999 frames a second and every loop state, and opens and
closes the panel by click, Ctrl+I and Escape, inside the window above
the status bar. Core tests rose from 881 to 885 and the tour's from 33
to 35. Idle, the raylib tour declared 23 frames in 10 s against 19 to 20
before (0.86% of one core against 0.79% to 0.81%): a readout whose value
changes twice within its hold asks for one frame to show the newest.
