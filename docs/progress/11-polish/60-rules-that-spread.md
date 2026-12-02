## 11-polish:60-rules-that-spread — Port rules that spread, the handbook, About zui and the easter egg

**Plan.** `apps/tour/STORYBOARD.md` §4.2, §5.12's Port rules and
Simulation, §5.15 to §5.17, and the vessel's *Papers* in six views (§6).
The Overview, Tokens, Field Guide, Settings Form and One Declaration go,
`apps/tour/README.md` describes Berthline, and `docs/feature-tour.*` no
longer name the retired Kanban, Cabin Booking and Voyage.

**Done when.** Raising the under-keel clearance withdraws tide windows
in the Schedule, the map and the portal, in a test; no screen of the old
tour is left; the terminal's dump of every page passes.

**Waits for** `11-polish:56-captain-portal`,
`11-polish:57-operations-pages`, `11-polish:58-telemetry`,
`11-polish:59-incidents-and-stress`.

**Spec.** §18, §19.

**Status.** Done. *Settings › Port rules* is a `propertyGrid` over the
port's rules (`apps/tour/src/screens/settings.zig`), in metres, knots
and kilowatts, a dot marking a rule changed from the port's default: the
under-keel clearance, the berthing wind limit (the model holds one for
every berth, so the storyboard's "per berth" is one limit for all), the
tugs by length and in high wind, what a full grid keeps working and its
soft cap, with *Back to the scenario's rules*. Each change goes to the
model as `set_rules` or `put_reefers_first`, the grid showing what it
sent until the snapshot has it, and every page already plans by the
snapshot's rules: a raised clearance withdraws the Schedule's tide
windows ("no tide window" on a queued card), closes the Harbour map's
safe band and takes the captain portal's earliest window away. The
model's `rules_changed` now counts the tide windows a change withdrew
from the vessels bound in, and Telemetry keeps its line ("rules UKC 3.0
m and a 4500 kW soft cap applied, 1 tide window withdrawn") even while
another page is shown. *Settings › Simulation* chooses the scenario, the
speed, the weather's severity and the traffic's volume
(`port.Conditions`, a new `set_conditions` command, which the feed keeps
for each restart, and the snapshot carries for the forecast), and a
`banner`'s *Restart scenario* runs it again the same; at 100% the run is
the scenario as written, so no checksum moved. The Handbook
(`screens/handbook.zig`, F1 or the rail's More) replaces the Field
Guide: Start here, Berthing, Cargo, Weather, Systems and For developers
on `tabs`, `breadcrumbs`, interactive `card`s with their own menus and
`scrollArea`s, *For developers* listing the zui features each page leans
on and logging the gestures made on a pad. The first section is *Start
here*, not the storyboard's *Getting started*: in the breadcrumbs, the
WebGL drawing of that "g" differs from the CPU reference by 2 in a pixel
`test-draw` classes as a rectangle's interior, whose tolerance is 1.
*About zui*, a `dialog` from the account menu, the command palette's
Help and *Settings › About*, replaces the Overview, with the
storyboard's paragraph and a picture of the frame; chosen from the
palette it opens once the palette has given the focus back, so Escape
closes it. Three clicks on its wave, or "make waves" typed into the
palette, show Sea state 9, Clickable Chaos kept as it was, where the
renderer draws `.transform`; no rail, palette page or Ctrl+PgUp/PgDn
lists it, Escape goes back to the page it came from, and elsewhere the
wave does nothing. A vessel's Papers tab gains *Preview as the master
sees it*: her port dues statement declared once and shown in six views
of one state (`screens/dues_statement.zig`, One Declaration's approach).
The Overview, Tokens, Field Guide, Settings Form and One Declaration are
gone; the terminal's dump and the native remote's script start on the
Dashboard, the web host's checks walk the Handbook, Settings and "make
waves", and `test-draw` compares the thirteen pages. No widget had to be
added. Tests: driven by `zui_testing.Driver` with the loaders after each
frame, a clearance typed into Port rules withdraws Hollis Bay's window
on her Schedule card, closes the map's band and the portal's window, in
pixels and in cells (`apps/tour/src/rules_tests.zig`); two restarts
under chosen conditions give one checksum; the model's withdrawn count
and its conditions; About zui from its three places, the wave and the
words where transforms are drawn and where they are not, F1 and the
gesture log, and the Handbook and the dialog audited in light and dark
in pixels and in cells (`apps/tour/src/about_tests.zig`); the dues
statement's six views fit, settle together and audit clean
(`apps/tour/src/vessels_tests.zig`); and every Settings section, reached
and changed by keyboard. Measured: the tour's `test` passes, 160 tests,
in Debug, ReleaseFast and ReleaseSafe, and `check` natively (with
`wasm32-freestanding`) and for `x86_64-windows`; the terminal's
`--dump --every-screen` cuts nothing short on its 13 pages in four
designs; the raylib cycle drew 600 frames and the native one 300, each
with 0 layer overflows, 0 glyph atlas overflows and
`diagnostics ok: true`; `--measure-idle` on the Dashboard used 59.9 ms
of CPU over 10 s (0.599% of one core), 6 frames and 5 wakes on raylib,
and 26.5 ms (0.265%), 6 frames and 5 wakes on the native host; and the
web host's `check`, `test-demo` (Debug and ReleaseSafe), `test-host`,
`test-draw` and `test-site` pass.
