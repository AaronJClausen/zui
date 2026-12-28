# The tour

The tour is Berthline, the operations platform of the Port of Saltmere,
a simulated harbour, in its training environment:
[STORYBOARD.md](STORYBOARD.md) is its plan, built as
`11-polish:52-port-model` to `11-polish:60-rules-that-spread`.

`zui_tour` is Berthline, for any host, renderer and font system:

```zig
const Tour = zui_tour.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });
```

is an application `zui_app.run` runs. It sets its text in `zui_fonts`'
typefaces and draws every design's icons in its Tabler Icons subset
(`zui_icons.tabler`), laid out for the placement the renderer draws,
draws every color from the tokens `zui_design` resolves from zui's
default design and the user's preferences, and offers a page only when
the renderer draws what it needs: Sea state 9 only where it draws
`.transform`. It imports no renderer, host or font system, and compiles
for `wasm32-freestanding`. Each renderer's or host's `tour` target names
it with its own host, renderer and font system:

| Target | Run from |
|---|---|
| a native window, drawn by the GPU renderer | [hosts/native/](../../hosts/native/README.md#the-tour-on-a-native-host) |
| the terminal | [renderers/terminal/](../../renderers/terminal/README.md) |
| a browser, in a Web Worker | [hosts/web/](../../hosts/web/README.md) |

A status bar along the bottom says the port is connected, how many
vessels it tracks and the grid's load as a share of its cap, each number
a readout, then that the telemetry is paused while no page reads it, and
whether the last frame's diagnostics were ok, and ends in a compact
performance readout: a dot and a word for what the loop is doing (`idle`
until input, `wait` for a `requestFrameAt` deadline, `live` while it
declares every refresh), the last frame's time in milliseconds, and the
frames of the last second. Each is a `zui_widgets` `readout`, a value in
a slot as wide as the widest text its format makes, so nothing on the
bar moves as the values change, and none changes more than four times a
second. A click on it, or **Ctrl+I**, opens the performance panel, a
pinned `popover` above the status bar that leaves the screen taking
input: how many frames were declared, and in the last second; why the
last frame was declared (input, a resize, `requestFrame`, a
`requestFrameAt` deadline, a source); what `nextFrame` asked for; the
cost of `beginFrame`, declaration, layout and emission, and the
renderer's drawing; element and command counts; how many texts missed
the measurement cache; the last 120 frames; the frame's limits and
diagnostics; and the environment. A second click, Ctrl+I or Escape
closes it. **F12** opens zui's own inspector, `zui_debug`, along the
right edge: the frame's diagnostics, the fallbacks in effect (what the
renderer lowers and the host lacks), each zone's time from its
`ZoneTimer` tracer, the element tree, and the configs of the element
under the pointer. `zui_app`'s `zuiObserve` hands it each frame. The
tour sets the record's zoom and the environment changes it makes up,
hands each frame to `zui_debug` while its panel is open, and times each
step for the status bar.

Where the host shows the system's material
(`Environment.system_material`), such as Mica on Windows 11, it lies
behind the whole window as one surface: the title bar, the rail, the
page and the status bar draw no background and no line between them, the
root alone painting a translucent tint of the theme, and headings and
labels stand on it. Cards and panels are translucent, a step lighter;
fields, controls, warnings, the Schedule's columns, the maps, graphs and
other canvases, and every popup keep an opaque background. Over a
material the system already tints to the theme shown, which
`Environment.system_material_range` says, as for Mica, the tint is 5%,
and the desktop's colors show plainly. Over any other, such as a desktop
only blurred, or Mica in the system's theme while the user chose the
other, it is 92% in light and 72% in dark. Either keeps every page's
text legible over all the material may come to. *Settings › Appearance ›
Transparency* at its opaque end, or high contrast, hides the material,
and every other host draws the tour as it does without one.

The rail is `zui_widgets`' `navigationList` in Berthline's sections,
Operations, Cargo, Systems and More, each row showing the shortcut that
reaches it; a click, or Up and Down while it has focus, shows another
page. The tour opens on the first, the Dashboard:

| Screen | Section | What it shows |
|---|---|---|
| Dashboard | Operations | the shift's first page, which the tour opens on: a greeting by the profile's name, five fixed-size KPI `card`s whose readouts and `sparkline`s come from the port's snapshots, *Needs you* (a forecast wind `banner`, berth requests waiting, the vessel furthest behind, each opening its page), the tide today `chart` with a deep draft's windows, the berths (a row opens her on the Harbour map), an activity feed declared as a virtual list, *Export shift report* as a `Task` with a `progressBar`, saved where the host's save dialog says, and *Copy summary* through the host's clipboard; where the host has neither, a toast keeps the report for *Copy* or says so; it idles between port minutes |
| Vessels | Operations | the regional AIS register of 12,400 vessels made row by row in a `table` that sorts, resizes and selects, with a `searchField` and filter `chip`s, the port's own vessels with their phase, ETA and Δ; a vessel's page with `breadcrumbs`, an `avatar`, and `tabs`: Voyage, Ship link (a `codeView` that follows its tail and a fuel `chart`), Papers (`KeyedLoads` behind `skeleton`s, and *Preview as the master sees it*: her port dues statement, declared by one function and shown in six views at once, dark, light, high contrast, 150% text, right to left and compact, each its own tokens and `layout.mirrored`, all sharing one state) and History; *Copy IMO* copies her IMO number through the host's clipboard |
| Schedule | Operations | Berthline's berth plan. The Board's seven fixed-width columns follow the port model: Requested, Inbound and the Approach queue are planned by dragging cards, or with Ctrl+Right, Enter and Ctrl+Up/Down; Pilot, Berthing, Working cargo and Departing move themselves as the ships report. Dropping into the queue runs the conflict check (berth length and depth, tide window, forecast wind, tugs) and either says why it is refused or opens *Clear to approach* (a berth `dropdown`, the window, a tugs `numberStepper`, the pilots free). A toast's Undo withdraws a clearance; the model's refusals show in a banner; a right-click opens Hold, Open in Harbour and Message master. Cards move between columns on springs. The Timeline tab draws a `timeline` per berth with bookings, high water, fronts and now. Every number is a `readout`. |
| Harbour | Operations | Berthline's live map, drawn from the model's snapshots through one pan-and-zoom transform: the sea, the anchorage, the pilot station, the channel and its safe band, the berths, cranes, yard and gate. Vessels are buttons turned to their heading where the renderer draws `.transform`, eight-way glyphs where it does not, and arrows in cells, each gliding between snapshots by a spring, or jumping under reduced motion. Drag, the wheel and a pinch pan and zoom with momentum; a double tap zooms in; the `minimap` follows and drags back. Click a vessel to see her in the side panel and hold her at anchor; a pen, Shift or the Lasso chip lassos several; a right click or long press opens the chart's menu. Chips switch the Traffic, Tide, Weather, Cranes and Grid layers. The map is lit from the port clock with gradients, glows, soft shadows, frost and, under *Satellite*, the renderer's material; *Settings › Appearance › Map rendering* picks Full, Reduced (no frost or glows) or Flat (what a renderer with no optional commands is given). Every per-frame count has a named limit, and the side panel shows what the last frame left out |
| Manifests | Cargo | what is on each ship in port: her holds in a `tree`, her containers in a virtual `table` of up to a million rows with ISO 6346 ids, a container's papers in a `propertyGrid`, a status bar of readouts; a toolbar spilling into More releases cargo for discharge and holds containers for customs through the port's commands, and imports a .csv dropped on it or chosen in the host's file dialog, read and parsed in a `Task` with progress, its lines (an ISO 6346 ID, a size code, the gross weight in tonnes and the contents; at most 256 lines of a 16 KiB file, the rest counted in its toast) taking the place of the first of the next inbound vessel's; on a host that reads no files, her lines stay the port's own; a reefer's papers show and set the set point of the yard's reefer stack it plugs into, which the grid's controller and Telemetry follow |
| Inspections | Cargo | the day's gate captures and every held box in a virtual grid, each decoded through `KeyedLoads` with progress and cancelled when scrolled away; C, D and H or a drag onto a bin, Ctrl+Z, Space for the loupe; clearing a held box clears its hold in the port, so her vessel may sail, and a *Damage* verdict raises a claim in the port, which her History in Vessels lists |
| Cargo flow | Cargo | the terminal as a `nodeGraph`: berths, cranes, yard blocks, reefer stack, gate, rail and trucks, each edge as thick as its boxes an hour and labelled with them, a jammed node glowing amber; the yard's flows to the gate and the rail are the port model's, trucks leaving only in the gate's hours as its rules set them; dragging a crane onto a berth reassigns it in the port |
| Request a berth | Captain portal | a master's request for a berth: her vessel, arrival and tide window, cargo, services, dangerous goods and contact, *Submit* only when valid, and *My requests* following it to the harbourmaster's confirmation |
| Voyage plan | Captain portal | her passage in a calendar, her progress from the model, a delay reported and what it does to her tide window, planned against sailed speed, and her line color for the Harbour map |
| Telemetry | Systems | the port model's raw feeds (AIS, weather, cranes, reefers, grid, tide, markets) through one `Stream` with a producer per feed, quiet between tides and busy as ships arrive and cranes start: a 4,096-line ring in a virtual list with INFO and WARN tags, a chip per feed that hides its lines and stops its producer, a filter, follow-tail that holds when scrolled up with *Jump to latest*, each feed's lines a second as `sparkline`s from a `Latest` 30 times a second, the grid's load against its soft cap in a `chart`, and a status line that says how many lines a burst past the stream's capacity dropped. *Pause crane shift*, *Restore reefers* (the grid's controller then sheds cranes rather than defer reefers) and the grid's soft cap change the port it reports on; above the breaker's 5,000 kW rating a peak trips it |
| Incidents | Systems | *Night gale*'s allision at berth 4, replayed from its scenario by a copy of the port model: a `timeline` scrubber with the approach's markers (cleared, tugs fast, tug cast off, contact), which Ctrl+Left and Right jump between, Play at 60×, her approach drawn as it stood, and a checksum at every instant that proves the replay is the recording; *What if* runs a copy from the scrubber's instant with the tugs kept fast a `numberStepper` sets, and says whether she touches the quay; the live run's incidents are listed beside it |
| Settings | More | every setting Berthline has, below |
| Handbook | More | the port's operator handbook, which F1 opens: its sections (Start here, Berthing, Cargo, Weather, Systems, For developers) on underline tabs, each with its procedures, a worked example and an update to follow; procedures, example and settings in a pill groove; how many procedures the section holds; `breadcrumbs` that follow both; interactive `card`s with their own menus, group boxes of settings, and `scrollArea`s whose bar widens under the pointer. *For developers* says how Berthline is built, lists the zui features each page leans on, and logs each tap, drag, pinch and long press made on a pad; it asks for no frame, so the tour idles here |

*About zui*, from the avatar's menu, the command palette's Help and
*Settings › About*, is a `dialog`: one paragraph and a picture of the
frame (declare, lay out, draw, sleep), above a wave. Three clicks on the
wave, or "make waves" typed into the command palette, show **Sea state
9**, the easter egg no rail or list of pages shows: 240 cards turned and
scaled in a wave, each hit where it is drawn, which Escape leaves for
the page it came from. It is offered only to a renderer that draws
`.transform`; elsewhere the wave does nothing and the words find
nothing.

### The shell

Every page sits in Berthline's shell:

- **The title bar:** Berthline's wordmark, the port switcher (*Port of
  Saltmere*, *Brennock*), a search button that opens the command
  palette, the port's clock, tide and wind, the alerts button with its
  count, and the user's avatar. The clock, the tide and the wind are the
  port model's, from its snapshot. All three are `readout`s, so the bar
  never moves as they change. The port switcher starts the model again:
  *Port of Saltmere* on *Spring tides*, *Brennock* on *Quiet Sunday*.
  Where the host draws no title bar of its own
  (`Environment.custom_title_bar`), the bar is the window's: it is
  marked `.chrome = .title_bar` and ends in minimize, maximize and
  close.
- **The avatar's menu:** *Profile* and *Settings* open the Settings
  page, *Switch to captain portal* flips the role, *Keyboard shortcuts*
  lists every shortcut in a `dialog`, *About zui* opens its `dialog`,
  and *Sign out* explains, in a `dialog`, that this is a training
  environment.
- **The training banner:** the speed and the scenario the model runs,
  and a *Scenario* `dropdown` of the four scenarios, which starts the
  model again on the one chosen; dismissible for the session.
- **The page header:** the page's title and tagline, and, for a page
  with toggles of its own (Telemetry's following, the Handbook's cards,
  Sea state 9's wave), a **View options** button opening them in a
  `popover`.
- **The watch:** *Watch* on the Dashboard and in *Settings › Developer*
  opens a `popover` pinned above the status bar on every page, where the
  tour opens no window of its own: the port clock, the tide, the wind,
  the next arrival's countdown and the grid's load, each a `readout`
  that changes only when its value does, and in its foot the frames of
  the last minute against a 60 Hz loop's 3,600; *Compare* runs it as a
  game loop. `--watch` opens it at start.
- **The status bar's Diagnostics:** "Diagnostics ok", or, when the last
  frame dropped or refused something, an amber warning that opens the
  performance panel.
- **The command palette** (`zui_widgets_data`' `commandPalette`), which
  Ctrl+K or the search button opens: every page, live mode, the
  performance panel, the keyboard shortcuts and *About zui*.

### The port

Everything the shell shows of the port comes from one model,
`src/port/`'s `Port`, which `src/port_feed.zig`'s `PortFeed` runs. A
producer task on the app's `Io` steps it by the time that `Io`'s clock
reads, at 30× (one 10-second tick every third of a second; real time,
10×, 120× and paused are its other speeds), and publishes into the
tour's sources: a `Snapshot` of every vessel, berth, crane, tug, reefer
stack, the grid, the rules, the weather and the tide into a `Latest`,
the model's events into a `Stream`, and its readings into another
`Stream` only while a page reads them. It sleeps until the shown minute
turns, or until a command or a new speed nudges it, and wakes the frame
only when the minute, a count, the wind, the speed or a phase changes,
or a command is answered, so a tour with the model running still idles:
a frame a minute of the port's, every 2 s at 30×. Where the `Io` has no
concurrency the frames step the model from each frame's instant instead,
and ask for a frame when the shown minute turns. A page reads the port
through `shell.port`: the frame's snapshot with its rule checks
(`hasWater`, `nextTideWindow`, `forecastWindAt`, `minimumTugsAt`), the
frame's events, and `submit`, which sends the model a command through a
32-command ring the tour owns; a full ring, a full stream and a stepper
that falls more than an hour behind each refuse what does not fit and
count it: the ring and the stepper in the snapshot, the stream in the
frame's `Diagnostics`, keeping what it refused for the next frame. Pages
never touch the model itself. The headless tests step it on the frames,
so every run is the same.

### Settings

The Settings page (Ctrl+,) lists its sections in a `navigationList`
beside a `groupBox` of the open one's settings, each a `labeledRowWith`
saying what it changes:

| Section | Settings |
|---|---|
| Profile | name and email, the initials the title bar's avatar shows, and the role |
| Appearance | every setting `zui_design` describes, on one page of `zui_appearance`'s five groups; a button for each group stays above them and brings it to the top. **Presets:** design (zui's default, or any design of `zui_themes`: the desktops' Fluent, libadwaita and Breeze, and the designs for kinds of application) and density. Choosing a design shows its factors in their rows; moving one makes Design read *Custom*, and moving the spacing or text size Density. **Color and theme:** theme, page color (*Design's own*, swatches of light and dark pages, and a `colorPicker`; a page chosen makes the theme its side, and a theme chosen returns the design's page), accent (swatches, and a `colorPicker`), contrast, a slider from the design's own to high contrast, transparency, a slider from opaque to all the design allows, and color adjustments. **Size, spacing and shape:** spacing, target size (larger targets make every control as large as a finger needs), corner shape, corners and border width. **Text and layout:** text size, text scale and typeface, then the tour's own layout direction and zoom. **Animation, motion and performance:** animation style, animation speed and animations (all, no slow ones, quick ones only, or off), with a sample of them, then the tour's own map rendering, readout (hidden, in the status bar, or there with the strip of the last frames docked above it), live mode, 1 Hz refresh, and *Open performance panel*. Below them, a reset of `zui_design`'s settings, and a preview of a card, a button and status chips |
| Notifications | for requests, incidents, weather and ETA changes: in app, on the desktop, both or none; quiet hours; *Send test*, which shows a toast |
| Units and time | knots or km/h, metres or feet, port time or UTC (port time is UTC+1), a 24- or 12-hour clock; the title bar's readouts follow them |
| Port rules | a `propertyGrid` of the port's rules, a dot marking each changed from the port's default: the under-keel clearance, the berthing wind limit (one for every berth), the tugs for a small and a large vessel and for every vessel in high wind, what a full grid keeps working (the cranes or the reefers) and its soft cap; *Back to the scenario's rules*. Each change goes to the model, so it shows wherever the rule matters: a raised clearance withdraws tide windows from the Schedule's cards, narrows or closes the Harbour map's safe band, moves the captain portal's earliest window, and Telemetry logs "rules UKC 1.2 m and a 4500 kW soft cap applied, 2 tide windows withdrawn" |
| Simulation | the scenario (Spring tides, Night gale, Peak season, Quiet Sunday), the speed (paused, real time, 10×, 30×, 120×), the weather's severity and the traffic's volume against the scenario's own, and a `banner` whose *Restart scenario* runs it again from its start, the same each time |
| About | Berthline's version, and *About zui* |
| Developer | `zui_debug`'s panel, where the build has it; *Watch*, which opens the watch; *Stress scenarios*: sliders that load the Harbour map with up to 8,000 extra AIS targets, which it draws to its display limit of 4,096, saying "showing N of M vessels: display limit", and up to 24,000 range rings, declared after the rest of the frame so that its element limit drops them alone and the map says how many it kept; the status bar's *Diagnostics* turn amber and open the performance panel; *Back to normal* recovers |

Each preference the system reports (theme, accent, contrast, text size,
reduced motion and transparency) offers *System* first, with what the
system says beside it, such as "System (Dark)", and is the user's once
another is picked. The tour keeps the environment the host reported,
dark until a host reports a theme, and resolves the choices over it with
`zui_design` into new tokens only when one changes, which every page
follows; reduced motion is also sent to the environment, as core's
motion reads it there, and layout direction is asked of the next frame
as an environment change, as an OS would report it. Every target takes
`--design <name>` (`default`, `fluent`, `libadwaita` or `breeze`) to
start in one design.

The words of the shell and of every page are messages of one
`zui_locale` catalog, `src/locales/en.zon`, declared with
`pseudo = true` (`src/messages.zig`). The tour follows the locale its
environment reports, and every target takes `--locale <tag>` to show it
in `en`, in `en-XA`, where each message is accented, 40% longer and
bracketed so that text cut short or joined from pieces shows, or in
`ar-XB`, the same text read right to left, which mirrors the layout. The
catalog's memory is part of the `Tour`, made in its `init`. Tabs,
segmented controls, choices and enum dropdowns take their labels from it
through `Shell.tagLabels`, a message for each of the enum's tags. What
stays English in the code is what is not the tour's to say: the
performance panel and its strip, Telemetry's and the engine room's log
lines, the names and numbers the model makes, units and money, and the
labels of the grids `zui_inspector` labels at comptime.

Ctrl+1 to Ctrl+0 show the first ten pages in the rail's order, Ctrl+PgDn
and Ctrl+PgUp the next and previous, Ctrl+K opens the command palette,
Ctrl+, Settings, F1 the Handbook, Ctrl+= and Ctrl+- zoom (through
`FrameParams.zoom`), Ctrl+I the performance panel, Ctrl+L declares a
frame at every refresh to watch the costs live, and Tab moves focus.

![The Dashboard, Berthline's first page](../../docs/images/tour-dashboard.png)

## Development

Run from `apps/tour/`; the tests measure with `zui_truetype`:

| Command | What it does |
|---|---|
| `zig build test` | run the simulated port's tests (`src/port/tests.zig`): its runs repeat to the checksum, its tide, traffic, grid and yard behave, damage claims and reefer set points are taken or refused, and the night gale's allision happens only as recorded; replay that allision on the Incidents page (`src/incidents_tests.zig`), its checksum at every marker the recording's and the tour's own model's, branch it from before 03:08 with two tugs to no contact and with one to contact again, jump between its markers by Ctrl+Left and Right, play it on at a frame a tick, list an allision of the live run, and audit it clean within a few hundred layers at every window size; push a stress scenario past the map's display limit and the frame's element limit (`src/stress_tests.zig`), in pixels and in cells, and see every frame within its limits, the shell and the map whole, both left out on the map and in the status bar's *Diagnostics*, and every count back once its sliders go back, its thousands of targets starting no layer of their own; open the watch (`src/watch_tests.zig`) from the Dashboard, pinned above the status bar on every page in both windows, in pixels and in cells, until *Close*, follow the frames a sleeping host runs with it open, each showing a changed value or stepping the model for the next, *Compare* asking for every frame, and audit it clean; run the port's feed (`src/port_feed_tests.zig`): a full event stream refuses and keeps what it refused, the snapshot's rule checks agree with the model's, the producer steps the model on its `Io` and restarts it, speeds and catch-ups step what they should; step the model on the tour's frames the same every run and as the model stepped alone, send it commands through `shell.port` and see their effect and their refusal, refuse and count a full command ring, restart it from the port switcher and the banner's dropdown; declare every screen headlessly, with the model running, on renderers that draw every optional command and none, in pixels and in cells; audit every screen with `zui_design.audit` in every design, in light and dark, in pixels and in cells, expecting no finding; audit them again on the system's material, over a black and a white desktop and over all that Mica may come to, see its tint nearly clear only over a material tinted to the theme shown, and see it hidden by the host, the user's transparency or high contrast, popups opaque over it, and every screen drawn as if it had never shown once it is gone; step the Settings page's *Design* dropdown through every design and back by keyboard, each next frame resolved in the new design (`src/designs_tests.zig`); fit every screen beneath the shell in the default window, and its height in a 1100×700 one, in English and in `en-XA` and `ar-XB`, and audit every screen clean in those two pseudo-locales in the default design, in light and dark, in pixels and in cells, as `--locale` shows them, and with them each page's states its first frame does not show, every section of Settings and every view of the Handbook's sections among them (`src/pseudo_states_tests.zig`); open the Settings page by Ctrl+, and drive it with `zui_testing.Driver`, reaching and changing every setting by keyboard, every setting `zui_design` describes among them, in pixels and in cells, choose Professional and see its factors in their rows, Design read *Custom* after its corners move and Density after its spacing, follow the system's next theme once a fixed theme is set back to *System*, hold a fixed reduced motion through the system's changes, show every *System* option with what the system says, and audit it clean in every design, in light and dark, with each section open; open the command palette by Ctrl+K and the search button, choose each item of the avatar's menu, show each screen's toggles in View options only on that screen, follow Units and time in the title bar's readouts, and keep the title bar's and the status bar's readouts in place as the model runs; resolve the Settings page's choices over the environment's and audit Settings › Appearance clean; raise the under-keel clearance in Settings › Port rules, driven with `zui_testing.Driver`, and see tide windows withdrawn on the Schedule, the Harbour map and the captain portal, in pixels and in cells, and restart the scenario under chosen conditions to one checksum (`src/rules_tests.zig`); open About zui from its three places, make waves from its wave and the palette where transforms are drawn and not where they are not, log gestures on the Handbook's pad, and audit the Handbook's sections and the dialog (`src/about_tests.zig`); show a vessel's dues statement in six views of one state that fit and audit clean (`src/vessels_tests.zig`); run the tour through `zui_app`, showing every offered screen for the same number of frames, every frame ok and the run clean, and a run with a frame limit not clean after a frame that was not; and check the tour's compile errors |
| `zig build check` | compile the tour and its tests, natively and for `wasm32-freestanding`, the tests again with `-Dzui-profile=true` and `-Dzui-profile-commit=false`, so that a commit does not rebuild them, and the simulated port for `wasm32-freestanding` |

A target runs the tour with `zui_tour.run`, and takes the flags
`Options` lists. `--visit-every-screen <frames>` shows every screen the
renderer is offered for that many frames, in order, and quits;
`--frames <count>` with `--cycle <frames>` is the same run by hand, and
`--visit-every-screen` refuses either. A run with a frame limit logs its
frames, overflows and whether every frame's diagnostics were ok, and
fails with `error.TourRunNotClean`, so its process exits with an error,
when a frame was not ok or the renderer counted a layer or glyph atlas
overflow. `--list-screens` prints the screens a target is offered, one a
line, and quits.

A target built with `-Dzui-profile=true` records every zone of zui's
frame, and the tour's `zuiDeclare` and `zuiLoader`, into
`zui-profile.trace` in the working directory, which `zui-profile report`
reads; the tour's `Kit` chains `zui_profile.TracerOver` over its zone
timer, so the inspector still reads its times. Without the option the
zones are not compiled in.
