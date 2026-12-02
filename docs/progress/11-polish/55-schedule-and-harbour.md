## 11-polish:55-schedule-and-harbour — The schedule and the harbour map on the port

**Plan.** `apps/tour/STORYBOARD.md` §5.2 and §5.3 on the model of
`11-polish:52-port-model`: the model stepped by a producer through the
tour's sources (in `zuiLoader` where there are no threads), commands
back through a ring the tour owns; the Schedule's planning half taking
drags with the conflict check, the reporting half moved by the ships;
the Harbour map with its layers, lighting and `Map rendering`. Kanban,
the Gesture Arena and the Light Lab go.

**Done when.**

- [x] a test drags a vessel to the approach queue with the pointer
  (through the tour's harness, as `zui_testing.Driver` would), clears
  it, and sees it reach *Working cargo* on the board and its berth on
  the map;
- [x] a refused drop says why;
- [x] every page declares in pixels and in cells.

**Waits for** `11-polish:52-port-model`, `11-polish:54-tour-shell`.

**Spec.** §11.4, §11.5, §14, §19.2.

**Status.** Done. Slice 1 of 3 — the port model runs in the tour.
`apps/tour/src/port_feed.zig`'s `PortFeed` owns a `Port(.{})`, steps it
on a producer task by the time the app's `Io` reads, at 30× (real time,
10×, 120× and paused are values of `Speed`), or on the frames where the
`Io` has no concurrency, and publishes a `Snapshot` into a `Latest`, the
model's events into a 256-item `Stream` and its readings into a 512-item
`Stream` only while a page reads them; commands come back through a
32-command ring the tour owns, and the scenario restarts by stopping the
producer through its group. Pages see it as `shell.port`: the frame's
snapshot with `hasWater`, `nextTideWindow`, `forecastWindAt`,
`minimumTugsAt`, the frame's events, `readings`, `followMotion` and
`submit`. The title bar's clock, tide and wind, the status bar's
"Connected · N vessels tracked · grid N%" and the training banner's
scenario and speed read the snapshot; the banner's *Scenario* dropdown
and the port switcher restart the model. The producer sleeps until the
shown minute turns, or a command or a new speed nudges it, and wakes the
frame only when the minute, a count, the wind or a phase changes:
`--measure-idle` on the Overview with raylib went from 22 frames, 0
wakes and 79.6 ms of CPU in 10 s to 6 frames, 5 wakes and 22.5 ms, and
on the native host from 1 frame, 0 wakes and 2.8 ms to 6 frames, 5 wakes
and 15.0 ms: a frame for each minute the port's clock turns. The tour's
tests rose from 25 to 37: the model stepped on the frames equals the
model stepped alone, to the checksum, every run; a command through
`shell.port` reaches the model and a refusal comes back with its reason;
a full ring and a full stream refuse and count; the readouts hold still
as the model runs; both controls restart the model from the scenario's
start. Slice 2 done: the Schedule replaces Kanban as the tour's first
page. Its Board's seven columns follow each vessel's phase in the
snapshot; drags and the keyboard plan calls under a conflict check that
refuses in words and sends nothing; *Clear to approach* sends accept,
queue and clear, with Undo by `hold`; the model's refusals show in a
banner; Ctrl+Up/Down and drops reorder the queue through `reorder`;
cards open and close their room on springs; the Timeline shows each
berth's bookings, deep water, high waters, fronts and now. Tour tests 37
→ 46 in all three modes. raylib `--measure-idle` on the Schedule: 6
frames, 5 wakes, 0.18% of a core. The native cycle panics at frame 150
on Manifest's `overflow_while_shrinkable` in the window Hyprland tiles
it to, as it does on slice 1's commit: a core layout bug, not the
Schedule's. Slice 3 done: the Harbour map
(`apps/tour/src/screens/harbour_map.zig`) draws the port from the
model's snapshots: depth-graded sea, Hollis Bay's anchorage, the pilot
station, the channel with a safe band the tide and the rules narrow and
close, six berths, crane booms, yard and gate. Vessels are AIS triangles
turned to their heading (eight-way glyphs without `.transform`, arrows
in cells), gliding by a spring between snapshots. Click selection fills
a side panel in a `splitPane` (readouts, speed sparkline, *Hold at
anchor*, *Open schedule*); pen, Shift or chip lasso offers *Hold all at
anchor*. The context menu's *Measure distance* works and its hazards are
disabled until the model has them. Pan and zoom with momentum, double
tap and a minimap; layer chips, Weather off pausing the telemetry; lit
from the port clock, with *Map rendering* Full/Reduced/Flat in Settings
› Appearance, Flat matching command by command what a renderer with no
optional commands is given. The Gesture Arena and the Light Lab are
gone. Tour tests 46 → 58. `--measure-idle` on Harbour draws every frame
while a vessel moves (raylib 601 frames, 2.5 s of CPU in 10 s; native
631, 3.1 s), so the rail keeps the Schedule, which idles at 6 frames,
first. The test across both pages
(`apps/tour/src/schedule_and_harbour_tests.zig`) drags Aster Meridian
from Inbound to the Approach queue, clears her in the dialog, steps the
model until her card is in *Working cargo* and finds her drawn inside
her berth on the Harbour map, and sees a refused drop say why and send
nothing, on all four renderers, pixels and cells: tour tests 58 → 60.
