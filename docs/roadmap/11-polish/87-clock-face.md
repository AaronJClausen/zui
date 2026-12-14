## 11-polish:87-clock-face — A clock shows the time chosen, by day or night

The time picker gains a clock that shows the time chosen, with a sun or
a moon for day or night, or a finer phase of the day: morning, day,
twilight and night.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `timePicker` (`core/zui_widgets_data/zui_widgets_data.zig:1760`) is
  two segments, hours and minutes, and a list of the day's times; it
  draws no clock.
- A clock face needs circles and hands: `17-draw:12-reference-paths`
  draws paths, or boxes and transforms can do without them.

**Plan.** A `clock` in `zui_widgets_data`, shown beside the picker's
field or in its popover: a face, the hands at the time chosen, and the
phase of the day as a symbol from `zui_icons`, from fixed hours until
`11-polish:88-daylight-by-place` gives the sun's. Its hands move with
the design's motion.

**Done when.**

- [ ] a test of the commands at each hour finds the hands and the phase
  right
- [ ] the review shows it in every scheme and size

**Waits for** nothing.

**Spec.** §19.2.1.

**Status.** Not started.
