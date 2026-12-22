## 11-polish:87-clock-face — A clock shows the time chosen, by day or night

The time picker gains a clock that shows the time chosen, with a sun or
a moon for day or night, or a finer phase of the day: morning, day,
twilight and night.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `timePicker` (`core/zui_widgets_data/zui_widgets_data.zig:2268`) is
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

**Waits for** `11-polish:96-icon-font-everywhere`, for its phases'
icons.

**Spec.** §19.2.1.

**Status.** Built; waiting on the owner's look at the ticks, the band
and the phase icons (the `Clock` previews in the review). On 2026-12-18
the owner accepted the face and hands and asked for more: a tick at each
of the twelve hours, and behind them a band round the face that stands
for the minute ticks as an eye sees many small marks from afar, one
shade, without drawing them. The phase symbols drawn from boxes are too
clunky; they become icons with `11-polish:96-icon-font-everywhere`,
which this item waits on for them. Built:
`data.clock(ui, id, time, .{})` in `zui_widgets_data` draws a face with
a tick at each of the twelve hours, turned by transforms, over a band
round the face in one shade that stands for the minute ticks, an hour
hand and a minute hand (a context without transforms shows the four
ticks at the quarter hours and no hands), and beside it the phase of the
day (`DayPhase`: morning from 05:00, day from 12:00, twilight from
18:00, night from 21:00) as an icon drawn through `Widgets.icon`, a
sunrise, a sun, a sunset or a moon, with its name from `DayPhaseNames`.
A design without the icon font counts each phase in
`Diagnostics.missing_icons`. The hands move with the
`disclosure_collapsed` motion the short way round midnight and land at
once under reduced motion. `timePicker` takes `.clock = true` to show
the clock beside its list in the popover; it is off by default. The
`Clock` preview (morning, day, twilight, night) is in `previews.all`, so
the review and the audits across every scheme and density reach it.
Tests: the hands at each of 24 hours, the twelve ticks at thirty degrees
apart, the band, each phase's icon at each of 24 hours, the short way
past midnight, reduced motion, no transforms and its missing icon, and
the picker's popover. The approved review images of `Clock` change.
