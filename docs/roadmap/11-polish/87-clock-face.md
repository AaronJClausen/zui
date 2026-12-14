## 11-polish:87-clock-face — A clock shows the time chosen, by day or night

The time picker gains a clock that shows the time chosen, with a sun or
a moon for day or night, or a finer phase of the day: morning, day,
twilight and night.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `timePicker` (`core/zui_widgets_data/zui_widgets_data.zig:1976`) is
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

**Status.** Built; the owner's review of the face and symbols in every
scheme and size remains. `data.clock(ui, id, time, .{})` in
`zui_widgets_data` draws a face of four ticks, an hour hand and a minute
hand (boxes turned by transforms, so a context without transforms shows
the phase alone), and beside it the phase of the day (`DayPhase`:
morning from 05:00, day from 12:00, twilight from 18:00, night from
21:00) as a sun, a half sun on a horizon or a moon with its name from
`DayPhaseNames`. The hands move with the `disclosure_collapsed` motion
the short way round midnight and land at once under reduced motion.
`timePicker` takes `.clock = true` to show the clock beside its list in
the popover; it is off by default. The `Clock` preview (morning, day,
twilight, night) is in `previews.all`, so the review and the audits
across every scheme and density reach it. Tests: the hands and the phase
at each of 24 hours, the short way past midnight, reduced motion, no
transforms, and the picker's popover. The symbols are drawn from boxes,
not from `zui_icons`: the bundled Tabler subset
(`text/fonts/TablerIcons-Subset.ttf`, 51 glyphs) has no sun or moon, and
re-cutting it needs the full webfont. Swapping them for glyphs is a
change to `text/fonts/` and `zui_icons`.
