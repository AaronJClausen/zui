## 11-polish:59-incidents-and-stress — Incidents, stress scenarios and the watch window

**Plan.** `apps/tour/STORYBOARD.md` §5.11, §5.13 and §5.14: *Night
gale*'s allision replayed with a checksum and branched; stress scenarios
that push the map past its limits; the watch window, a window where the
host opens one and a pinned popover elsewhere. Time Machine, Break It
and Quiet Machine go.

**Done when.** The replay's checksum matches the recording; two tugs in
the branch avoid contact; the stress scenario's frames keep within their
limits and report what they dropped; the watch window idles.

- [x] The replay's checksum matches the recording, in a test that drives
  the Incidents page.
- [x] Two tugs kept fast in a branch from before 03:08 avoid contact, in
  a test.
- [x] A stress scenario past the limits keeps every frame within them,
  reports what it dropped, and recovers.
- [x] The watch window idles.

**Waits for** `11-polish:55-schedule-and-harbour`.

**Spec.** §6.6, §6.8, §17.2.

**Status.** Done. The Incidents page
(`apps/tour/src/screens/incidents.zig`) replaces Time Machine. It
records *Night gale* once, the first time it is shown: 240 ticks of a
copy of the port model, 02:40 to 03:20, on rings sized for the page
(`replay_capacity`, the tour's 96 vessels), keeping each tick's checksum
and what the replay draws of Kestrel Ore, and the markers her events
make: cleared 02:41:00, tugs fast 03:03:50, one tug cast off 03:08:00
and contact 03:15:10 at 1.42 m/s in a 31.4 kn gust (the storyboard said
03:12; the model puts it at 03:15:10, and the storyboard now does too).
A `timeline` scrubs it, Ctrl+Left and Right jump between the markers, a
button per marker jumps to it, and Play runs it at 60×, asking for a
frame only at each tick. Every seek steps the replay on, or again from
the scenario's start when it goes back, and a line under it says whether
its checksum is the recording's. *What if* copies the run to the
scrubber's instant with only the commands scripted before it, then keeps
the `numberStepper`'s tugs fast (1 or 2) instead of the rest, and runs
on for up to three hours: from 03:04:00 two tugs bring her alongside at
no more than 0.15 m/s and one strikes the quay again. The page also
keeps the live run's incidents from the model's events, on any page, and
lists them beside the recorded one with their account; their replay,
which needs the live model's command log, is left for later. (Carrying
them in the snapshot instead took `zui_wire`'s comptime check of the web
host's deliveries past its branch quota.) The storyboard's *Propose
rule* is left out until `11-polish:60-rules-that-spread` adds Settings ›
Port rules, the approach is drawn as a schematic of the channel and the
last 400 m rather than by the Harbour map, which draws only the live
snapshot, and the approach speed is not offered, since in the model it
changes how long she takes and not whether she touches. Tests
(`apps/tour/src/incidents_tests.zig`): at each marker, forward and back,
the replay's checksum is the recording's and that of the tour's own
`Model` stepped alone; a branch from 03:04:00 with two tugs has no
contact and with one has, and one from 02:40:00 begins at the
recording's checksum; Ctrl+Right and Left on the focused track jump
marker to marker; Play advances at most a tick a frame and stops at
03:20; an allision of the live run, on *Night gale*, is listed and
opens; and the page audits clean in light and dark, within 256 layers
from 1100×700 to 2560×1440.

*Settings › Developer* replaces Break It: `zui_debug`'s panel, and
*Stress scenarios*, two sliders the Harbour map follows. Up to 8,000
extra AIS targets are scattered on the chart, each where its number puts
it, and drawn to the map's display limit of 4,096, unclipped so that
they start no layer of their own; up to 24,000 range rings are declared
after the rest of the frame, so its element limit (16,384) drops them
and nothing else. Under the toolbar the map says "showing N of M
vessels: display limit" and how many rings the last frame kept; the
status bar's *Diagnostics* turn amber, and a click opens the performance
panel, which lists the limit; *Back to normal* recovers. The
storyboard's telemetry rate and container rows in view, and the *Peak
season* scenario's own controls, are left out: Telemetry already shows a
burst past its stream's capacity, and Manifests' table is virtual. Tests
(`apps/tour/src/stress_tests.zig`): both sliders driven to their ends,
in pixels and in cells, keep the frame within its element limit, the
shell, the map and the port's vessels whole, with both notices and the
warning shown and the panel opened by it, and after *Back to normal* the
frame is ok and every count is back; 6,000 targets add no more than 16
layers to the map's at any window size from 1100×700 to 2560×1440;
Settings › Developer and the stressed map audit clean; and the keyboard
reaches and changes the section's controls.

*Watch*, on the Dashboard and in *Settings › Developer*, replaces Quiet
Machine. Where the tour opens no window of its own, which is every host
today, the watch is a `popover` pinned above the status bar on every
page: the port clock, the tide, the wind, the next arrival's countdown
and the grid's load, each a `readout`, and in its foot the frames of the
last minute against a 60 Hz loop's 3,600; *Compare* asks for every
frame, and `--watch` opens it at start. A window of its own, on a host
that opens many, needs the tour's `zuiDeclare` and `zuiLoader` to take a
`zui.WindowId` in `zui_tour.App` and every target, so it is left for a
later item (ARCHITECTURE.md §7). Tests
(`apps/tour/src/watch_tests.zig`): the Dashboard's *Watch* opens it
pinned above the status bar on every page in both windows, in pixels and
in cells, a page changes beneath it, and *Close* closes it; following
the frames a sleeping host runs with the heartbeat off, each of 40 shows
a changed text or, the frames stepping the model, is the step whose wake
shows it next, 40 frames over some 40 s; *Compare* asks for frames at
once; the foot's count; and the watch audits clean within 16 layers of
its page from 1100×700 to 2560×1440. The rail's tenth page is now
Settings, so its shortcut test checks the ninth.

Measured: the tour's `test` passes, 140 tests, in Debug, ReleaseFast and
ReleaseSafe, and `check` natively (with `wasm32-freestanding`) and for
`x86_64-windows`; the terminal's `--dump --every-screen` cuts no text
short; the raylib cycle drew 600 frames and the native one 300, with and
without `--watch`, each with 0 layer overflows, 0 glyph atlas overflows
and `diagnostics ok: true`; raylib's `--measure-idle` on the Dashboard
used 55.5 ms of CPU over 10 s (0.555% of one core), 6 frames and 5
wakes, and 58.0 ms (0.580%), 6 frames and 5 wakes with the watch open;
and the web host's `check`, `test-demo` (Debug and ReleaseSafe) and
`test-site` pass.
