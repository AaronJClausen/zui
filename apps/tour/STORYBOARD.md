# Berthline: the tour as a harbour management platform

A storyboard for rebuilding the tour as one working application, agreed
with the owner on 2026-11-27. Its build order (§10) is
`11-polish:52-port-model` to `11-polish:60-rules-that-spread` in
`docs/roadmap/11-polish/README.md`, and its decisions are in §11.

## 1. The premise

**Berthline** is the operations platform of the **Port of Saltmere**, a
mid-sized container and bulk port with six berths, a tidal approach, a
container yard, a reefer stack and a gate. The person using it is the
**duty harbourmaster** on the morning shift. A second role, the **ship's
master** (the captain), uses Berthline's captain portal from a vessel
still days out.

The app opens in its **training environment**, the way real port and
traffic-control systems ship a simulator for training staff. This one
choice makes everything honest at once:

- the world is simulated, and the app says so in one quiet banner, as a
  real training environment does;
- the simulator's controls (speed, weather, traffic, stress scenarios)
  are real features of a training product, not demo knobs;
- the simulation is deterministic, so a scenario restarts the same way
  and an incident replays exactly, which is how zui's replay is shown
  without saying "replay".

What the tour proves is no longer listed on a sidebar. It is what the
user notices while doing the job: the map never stutters, nothing jumps
when numbers change, the app sleeps when nothing happens, a setting
changes the whole port, and the platform keeps working when pushed past
its limits.

### 1.1 What stays true from today's tour

- One app, generic over host, renderer and font system, compiled for
  `wasm32-freestanding`, importing no renderer, host or font system.
- A page is offered only where the renderer draws what it needs
  (`Kit.offers`), with a lowered version elsewhere rather than a hole.
- Every page is declared headlessly in pixels and in cells by the tests,
  audited in light and dark, and fits the default window.
- It idles at a frame per second or less when nothing moves.

### 1.2 What goes

- The sidebar of feature screens and its lanes (Start, Flagship, Field
  case, Spectacle).
- Harbor X-ray.
- The Tokens screen, as a page. Its content survives as the live preview
  in *Settings › Appearance*.
- The Overview as a landing page. It becomes *About zui*, a small
  dialog.
- The preferences popover on the top bar. Every setting moves to the one
  *Settings* page.

## 2. The simulation

Everything the user sees comes from one model, `Port`, pure Zig with no
zui in it, stepped by simulated time. The UI never animates anything the
model does not say.

```text
                 ┌──────────────────────── Port (deterministic) ────────────────────────┐
  seed ─────────▶│ tide (12.4 h cycle)   weather fronts   traffic generator (AIS)      │
  scenario ─────▶│ vessels: position, heading, phase, ETA, draft, length, cargo         │
  commands ─────▶│ berths · tugs · pilots · cranes · yard · reefers · shore-power grid  │
  (from the UI)  │ rules: under-keel clearance, wind limits, tug minimums, grid cap     │
                 └──────┬──────────────┬──────────────┬───────────────┬────────────────┘
                        │              │              │               │
              Latest(Snapshot)   Stream(Telemetry)  Stream(Event)   KeyedLoads(...)
              positions, tide,   AIS, weather,      phase changes,  chart tiles,
              KPIs, grid load    cranes, reefers,   requests,       gate photos,
                                 prices, grid       alerts          vessel papers
                        │              │              │               │
                        └──────────────┴──────┬───────┴───────────────┘
                                              ▼
                                  zuiDeclare: the pages
                                              │
                         commands: clear to approach, assign berth,
                         hold, release, reorder, inspect, settings
                                              │
                                              ▼
                                  CommandQueue ──▶ Port
```

- **Where it runs.** The model steps on a producer task on the app's
  `Io`. It publishes into `zui_async` sources and wakes the frame only
  when something visible changed. Commands go back through a small
  single-producer ring the app owns. On `wasm32-freestanding` with no
  threads, the same model steps in `zuiLoader` from the record's `now`.
- **Why activity comes in waves.** Deep-draft ships can only cross the
  bar near high water, so arrivals bunch around each high tide. Cranes
  are busy after arrivals and idle between them. Reefers and cranes
  share the shore-power grid, and its controller sheds and restores
  load. Weather fronts pass through. At night the gate closes. The
  telemetry feed is busy, then quiet, then busy, and the user can see
  why.
- **Balancing.** Two systems visibly hold a balance. The **berth queue**
  trades waiting time against tide windows and berth length. The
  **grid** trades crane throughput against reefer temperature. The user
  steers both, and a bad decision has a cost the model works out: ships
  wait at anchor, reefers warm, or, in high wind with too few tugs, an
  incident happens.
- **Time.** The training environment starts at 05:40 port time at 30×
  speed, so one tide cycle takes about 25 minutes of wall-clock time.
  *Settings › Simulation* offers real time, 10×, 30×, 120× and paused.
- **Demand.** A feed nobody reads stops being published
  (`framesSinceRead`) while the model keeps stepping. The status bar
  says so ("AIS feed paused: not on screen"), the same honesty as
  Harbor's old "values published and skipped", now with a reason a port
  operator would care about.

## 3. The shell

```text
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│ ⚓ Berthline  Port of Saltmere ▾   [ Search vessels, berths, commands…  Ctrl+K ]          │  title bar
│                                          06:12 · ▲ flood 3.1 m · W 18 kn   🔔3  (AS)▾ ─ □ ✕│  (chrome regions)
├──────────────┬──────────────────────────────────────────────────────────────────────────┤
│ TRAINING ENVIRONMENT · simulated at 30× · scenario "Spring tides"     [Scenario ▾] [×]  │  banner
├──────────────┼──────────────────────────────────────────────────────────────────────────┤
│ Operations   │                                                                          │
│  ▸ Dashboard │                                                                          │
│    Harbour   │                          the page                                        │
│    Schedule 4│                                                                          │
│    Vessels   │                                                                          │
│ Cargo        │                                                                          │
│    Manifests │                                                                          │
│    Inspection│                                                                          │
│    Flow      │                                                                          │
│ Systems      │                                                                          │
│    Telemetry │                                                                          │
│    Incidents1│                                                                          │
│              │                                                                          │
│ ⚙ Settings   │                                                                          │
│ ? Handbook   │                                                                          │
├──────────────┴──────────────────────────────────────────────────────────────────────────┤
│ ● Connected · 41 vessels tracked · grid 72%  │  Diagnostics ok  │ ◐ idle   0.15 ms   0 /s │  status bar
└─────────────────────────────────────────────────────────────────────────────────────────┘
```

- **Title bar.** A custom title bar through `features.chrome_regions` on
  hosts that allow one, the system's elsewhere with the same bar beneath
  it. It holds the port switcher (a `dropdown`; Saltmere and a second,
  smaller port, *Brennock*, which loads a different scenario), the
  search box that opens the `commandPalette`, a port clock with the tide
  and wind, the notifications bell (`badgeCount`), and the user's
  `avatar` menu: *Profile*, *Switch to captain portal*, *Settings*,
  *Keyboard shortcuts*, *About zui*, *Sign out*.
- **Rail.** `navigationList` in three sections, with counts that mean
  something: requests waiting in Schedule, open incidents.
- **The system's material.** On a host with `system_material`, one
  continuous material lies behind the title bar, the rail, the page and
  the status bar, with no line between them, and headings stand on it.
  Whatever has a background of its own keeps it: cards and panels let
  the material through a little, and fields, controls, warnings, dense
  boards, the map and the other canvases, and popups are opaque. The
  owner asked for it on 2026-12-22, as Windows' own settings do it; it
  was to show behind the rail alone.
- **Status bar.** `statusBar`: connection, vessels tracked, grid load,
  the frame's diagnostics, and the performance readout (§7).
- **Native menus.** On a host with `zuiMenus.setBar`, a menu bar (File:
  import manifest, export report; View: pages, zoom; Help: handbook,
  About zui). Elsewhere the same items are in the avatar menu.
- **Shortcuts** a user would expect: Ctrl+K search and commands, Ctrl+,
  settings, Ctrl+1 to Ctrl+9 the pages in rail order, Ctrl+= and Ctrl+-
  zoom, F1 handbook. F12 (`zui_debug`) stays, undocumented but for the
  handbook's page for developers.

**Stability.** The clock, tide and wind are numeric readouts with fixed
widths (§7.2), so the title bar never reflows as time passes. The rail's
counts are badges at least two digits wide.

## 4. Two workflows that tie it together

### 4.1 A ship's call, end to end

This is the spine of the app. Every page touches it.

```text
 CAPTAIN (portal)                     HARBOURMASTER                          THE PORT (sim)
 ────────────────                     ─────────────                          ──────────────
 Voyage plan filed ─────────────────▶ Schedule: "Inbound" card appears      vessel tracked by AIS
   (§5.9, 4 days out)                  Vessels: row added, ETA shown         ETA drifts with weather
        │                                    │
 Berth request ─────────────────────▶ 🔔 "Request: MV Aster Meridian"
   (§5.8: ETA, services, hazmat)       Schedule: card in "Requested"
        │                                    │ drag to "Approach queue",
        │                                    │ choose berth + tide window
        │                              conflict check: length, draft vs
        │                              tide, wind limit, tug count ─── ✗ ──▶ banner + refused drop
        │                                    │ ✓
 ◀── "Berth 3 confirmed, 14:20 HW" ── Clear to approach (dialog)  ─────────▶ vessel alters course
   (toast + OS notification)                 │                               to the pilot station
        │                              Harbour map: vessel moves in          pilot boards, tugs fast
 Voyage: "on schedule / 40 min        Schedule: card moves itself to         phases reported by ship
  behind" from the model               Pilot ▸ Berthing ▸ Working cargo
        │                              Manifests: discharge plan live        cranes assigned, grid load
        │                              Inspections: gate photos arrive       holds delay departure
        │                              Telemetry: crane, reefer bursts
        │                                    │
 ◀── "Cleared to sail" ────────────── Departing ▸ exit animation  ─────────▶ vessel leaves, AIS fades
                                       Dashboard: turnaround time counted
```

### 4.2 A setting that spreads

```text
 Settings › Port rules › Minimum under-keel clearance:  0.8 m  ──▶  1.2 m
        │
        ├──▶ Port model: tide windows for deep-draft vessels shrink
        ├──▶ Schedule: two queued cards turn amber, "no tide window today"
        ├──▶ Harbour map: the approach channel's safe band narrows (drawn from the same rule)
        ├──▶ Captain portal: the earliest ETA offered for a 14 m draft moves to tomorrow's HW
        ├──▶ Dashboard: forecast berth utilisation drops; waiting-time KPI rises
        └──▶ Telemetry: "rules: UKC 1.2 m applied, 2 windows withdrawn"
```

Every operational setting is built this way: a rule the model reads, so
its effect shows wherever that rule matters, not only on the page where
it was changed.

## 5. The pages

Each page lists what it is for, its wireframe, what the user can do and
what each action does, the zui features it uses (**out front**: the user
sees them as features; **in support**: they make it work and go
unnamed), what keeps it believable, what keeps it steady, and what it
replaces.

### 5.1 Dashboard (the shift's first page)

**For:** "What do I need to know right now?" The handover at the start
of a shift.

```text
┌───────────────────────────────────────────────────────────────────────────────┐
│ Good morning, Ana · Morning shift 06:00–14:00 · 3 things need you             │
│ ┌──────────────┐┌──────────────┐┌──────────────┐┌──────────────┐┌───────────┐ │
│ │ In port      ││ Waiting      ││ Berth use    ││ Crane moves  ││ Grid      │ │
│ │   7  ▁▂▄▆█▆  ││   3  ▁▁▂▄▃▅  ││  68% ▃▄▅▆▆▇  ││  212/h ▄▆█▇▅ ││  72% ▅▆▇█ │ │
│ └──────────────┘└──────────────┘└──────────────┘└──────────────┘└───────────┘ │
│ ┌ Needs you ──────────────────────────┐ ┌ Tide today ──────────────────────┐  │
│ │ ⚠ Gale warning from 11:00 · Review  │ │  4m ╭─╮          ╭─╮              │  │
│ │ ✉ 2 berth requests waiting · Open   │ │     │ │  now   │ │   windows for  │  │
│ │ ⏱ MV Hollis Bay 50 min behind       │ │  0m╯   ╰──┃───╯   ╰─  >12 m draft │  │
│ └─────────────────────────────────────┘ └──────────────────────────────────┘  │
│ ┌ Berths ───────────────────────────────────────┐ ┌ Activity ──────────────┐  │
│ │ B1 Kestrel Ore   ██████████░░░ working  62%   │ │ 06:11 Aster Meridian   │  │
│ │ B2 —             free until 14:20             │ │       pilot aboard     │  │
│ │ B3 Corran Light  ███░░░░░░░░░░ berthing       │ │ 06:09 grid shed 3 MW   │  │
│ │ …                                             │ │ 06:02 gate opened      │  │
│ └───────────────────────────────────────────────┘ └────────────────────────┘  │
│                                     [Export shift report ▾]  [Copy summary]   │
└───────────────────────────────────────────────────────────────────────────────┘
```

| Action | Consequence |
|---|---|
| A *Needs you* item's action | opens the page and selects the vessel, request or warning; the item clears when it is dealt with there |
| Hover a KPI's sparkline | a `tooltip` with the value at that hour |
| *Export shift report* | a `Task` with a `progressBar`, then the host's file dialog; without one, a `toast` with the text kept for *Copy* |
| *Copy summary* | the clipboard service; a toast confirms |
| A berth row | opens the vessel in the Harbour page's side panel |

- **Out front:** KPI `card`s with `sparkline`s from a `Latest`, the tide
  `chart` with its windows as a band, a `banner` for the weather
  warning, `toasts`, `progressBar`.
- **In support:** the activity feed is a `Stream` of events, declared as
  a virtual list; producers publish only while this page is read; the
  clipboard and file dialog services behind `ServicesOf(Host)` guards;
  continuous corners on the cards.
- **Believable:** greets the user by the profile's name, counts only
  what needs a decision, and reads as a handover, not a monitoring wall.
- **Steady:** KPI tiles are fixed-size; their numbers are readouts
  (§7.2); the activity list adds at the top inside a fixed-height area
  and never pushes the berth list.
- **Replaces:** Harbor's KPI tiles, events feed, toasts and deploy
  dialog.

### 5.2 Harbour (the live map)

**For:** seeing the port: where every vessel is, what the water is
doing, what is moving.

```text
┌───────────────────────────────────────────────────────────────────────────────┐
│ [Traffic ✓][Tide ✓][Weather ✓][Cranes][Grid]   Map: Chart ▾   ⌖ Fit   ◐ 06:12 │
│ ┌──────────────────────────────────────────────────────┐┌───────────────────┐ │
│ │   ~ ~ ~ ~ ~ ~  open sea (depth gradient) ~ ~ ~ ~ ~    ││ MV Aster Meridian │ │
│ │        ▲ Hollis Bay (anchor)       ◆ pilot station   ││ Container · 294 m │ │
│ │   ~ ~ ~ ~ ~ ~ ~ ~ ~ ╲ approach channel ╲ ~ ~ ~ ~ ~    ││ ETA B3 14:20  +0m │ │
│ │                      ╲  ▶ Aster Meridian (rotated)  ││ ───────────────── │ │
│ │   ┌──┐┌──┐┌──┐┌──┐┌──┐┌──┐  berths  ⌐crane booms     ││ Phase: Approach   │ │
│ │   │B1││B2││B3││B4││B5││B6│                           ││ ▁▂▃▄▅ speed 8.2kn │ │
│ │   └──┘└──┘└──┘└──┘└──┘└──┘   yard ▦▦▦▦  gate ▭       ││ [Hold at anchor]  │ │
│ │  ┌minimap┐   (frosted legend over moving water)      ││ [Open schedule]   │ │
│ └──────────────────────────────────────────────────────┘└───────────────────┘ │
└───────────────────────────────────────────────────────────────────────────────┘
```

| Action | Consequence |
|---|---|
| Drag, wheel, pinch | pans and zooms, with momentum; the `minimap` follows and drags back |
| Double-tap | zooms in on the point |
| Click a vessel | selects it; the `splitPane`'s side panel shows it |
| Lasso (Shift+drag, or a long press then drag) | selects several vessels; the panel offers *Hold all at anchor* and *Message masters* |
| Long press or right-click on water | `contextMenu`: *Mark hazard here*, *Restrict area*, *Measure distance*; a hazard closes the channel band in the model, and queued approaches through it turn amber in Schedule |
| *Hold at anchor* | a command to the model; the vessel slows to the anchorage; Schedule moves its card back to *Approach queue*, with a reason |
| Layer chips | turn layers on and off; with Weather off, the weather producer is no longer read and stops publishing |
| Port time ◐ | the map is lit for the port's time of day (§5.2.1) |

#### 5.2.1 Light (the Light Lab, absorbed)

The map is lit from the port clock. At dawn the sea's `gradient` warms;
at night the berths' and the channel buoys' lights `glow` (shadows with
no offset), crane booms cast soft `shadow`s, the legend and side panel
are frosted over the moving water (`backdrop_blur`), and a vessel in
trouble pulses with a glow in the danger color. *Map: Chart / Satellite*
swaps the sea to the renderer's `material` where one is given. Corner
shapes stay as the design sets them: continuous on panels, chamfered on
the chart's labels, as nautical charts print them.

*Settings › Appearance › Map rendering* (Full, Reduced, Flat) is where
the Light Lab's comparison lives now: *Flat* draws exactly what a
renderer without those commands is given by the core's lowering, so the
user can switch and see what each renderer would draw, across the whole
app at once.

- **Out front:** pan and zoom with momentum, pinch, lasso, long press,
  `minimap`, `splitPane`, `chip`s, `contextMenu`, `tooltip`s on vessels.
- **In support:** vessels are `transform`ed to their heading; chart
  tiles load through `KeyedLoads` keyed by tile and zoom, abandoned when
  panned away and released after their frames; hit testing follows the
  transform; positions arrive through a `Latest` snapshot, and a vessel
  glides between snapshots by a `spring`, or jumps under reduced motion;
  each vessel and berth has semantics (a `button` named "MV Aster
  Meridian, container ship, approaching berth 3").
- **Believable:** AIS-style vessel triangles, an anchorage, a pilot
  station, a channel with a safe band from the tide and the rules; ships
  wait at anchor when the berth or the water is not ready.
- **Steady:** the side panel has fixed-width readouts; the map is a
  fixed region, so nothing outside it moves when vessels do.
- **Replaces:** the Gesture Arena (pan, pinch, carousel, lasso, the
  gesture log, now in the handbook's developer page), the Light Lab, and
  Harbor's look.
- **Fallback:** in cells, the map is a coarse chart in glyphs with the
  vessels as arrows; without `.transform`, vessels are drawn as
  eight-way glyphs.

### 5.3 Schedule (the berth plan)

**For:** deciding which ship comes in next, where and when, and then
watching it happen.

```text
┌───────────────────────────────────────────────────────────────────────────────┐
│ Schedule   [Board | Timeline]      Today ▾   ⚠ Gale from 11:00 limits B5, B6  │
│ ─── you plan ────────────────────────────┬── the ships report ─────────────── │
│ Requested 2 │ Inbound 4  │ Approach  3   ┃ Pilot 1  │ Berthing 1│ Working 3 │ Departing 1 │
│ ┌─────────┐ │ ┌────────┐ │ ┌─────────┐   ┃ ┌──────┐ │ ┌───────┐ │ ┌───────┐ │ ┌───────┐ │
│ │Aster M. │ │ │Nordvik │ │ │1 Corran │   ┃ │Kestr.│ │ │Corran │ │ │Kestrel│ │ │Hollis │ │
│ │req 14:20│ │ │ETA 2d  │ │ │ B3 HW   │   ┃ │pilot │ │ │lines  │ │ │crane 2│ │ │tugs   │ │
│ │ 294 m   │ │ │+12 min │ │ │2 Aster  │   ┃ │aboard│ │ │fast 4 │ │ │62% ███│ │ │fast   │ │
│ │[Review] │ │ └────────┘ │ │ ⚠ no win│   ┃ └──────┘ │ └───────┘ │ └───────┘ │ └───────┘ │
│ └─────────┘ │            │ └─────────┘   ┃ read-only: each card shows what the ship last │
│             │            │  drop here ▭  ┃ reported, and moves itself when it changes    │
└───────────────────────────────────────────────────────────────────────────────┘
```

The board is in two halves. The planning half takes drags: a card moves
from *Requested* to *Inbound* (accepted) to *Approach queue* (ordered,
given a berth and a tide window). Dropping into the queue opens a
`dialog` to *Clear to approach*: the berth (a `dropdown` of berths long
and deep enough), the window, tugs (a `numberStepper`, at least the
rule's minimum for the forecast wind) and a pilot. Confirming sends the
command; the ship, not the user, moves the card from then on.

The reporting half is read-only. Each card shows what the ship is doing
in its phase: lines fast, crane 2 working, 62% discharged, waiting on
customs. A ship that reports a new phase moves its card with a `spring`,
and the column it left closes the gap with one too.

| Action | Consequence |
|---|---|
| Drag a card to *Approach queue* | the conflict check runs as it hovers: a berth too short or a window too shallow draws the drop zone as refused (danger, 1.5 s) and says why |
| Reorder the queue (drag, or Ctrl+Up and Down) | the model re-plans pilot and tug times; ETAs on later cards change, each a readout that does not reflow the card |
| *Clear to approach* | the vessel turns toward the pilot station on the map; the captain's portal shows the confirmation |
| Right-click a card | `contextMenu`: *Hold*, *Swap with…*, *Message master*, *Open in Harbour* |
| Undo in the toast | puts the card back and withdraws the command, if the ship has not yet acted on it |
| *Timeline* tab | a `timeline` per berth: occupancy `ranges`, tide windows, the gale as `markers`, a playhead at now; dragging a range moves a booking, with the same checks |

- **Out front:** drag and drop between lists with an insertion indicator
  and auto-scroll, keyboard moves, a refused drop, `dialog`,
  `numberStepper`, `dropdown`, `tabs`, `timeline`, exit animation when a
  ship departs.
- **In support:** cards are moved by the model through a `Stream` of
  phase events; each card has semantics with move actions; Ctrl+arrow
  moves for the keyboard; a `ToastQueue` for undo; `calendar` in the
  *Today ▾* popover to look at another day.
- **Believable:** the planner plans, the ships report. Constraints come
  from the ship's length and draft, the tide and the wind.
- **Steady:** columns have fixed widths and scroll on their own; a
  card's text is clamped to two lines; counts in headers are badges.
- **Replaces:** Kanban.

### 5.4 Vessels (the register, and a vessel's page)

**For:** looking a vessel up, and everything known about one.

```text
┌ Vessels ─────────────────────────────────────────────────────────────────────┐
│ [ Search name, IMO, operator ]  [In port][Inbound][Anchored][Hazmat]  ⋯      │
│ ┌───────────────────────────────────────────────────────────────────────────┐│
│ │ Name ▾          IMO       Type       LOA   Draft  Status      ETA    Δ    ││
│ │ Aster Meridian  9811000   Container  294   12.8   Approach    14:20  +0m  ││
│ │ Hollis Bay      9733104   Bulk       229   13.9   Anchored    15:05 +50m  ││
│ │ …  (12,400 vessels in the regional AIS register; only rows in view)       ││
│ └───────────────────────────────────────────────────────────────────────────┘│
└──────────────────────────────────────────────────────────────────────────────┘

┌ Vessels › Hollis Bay ────────────────────────────────────────────────────────┐
│ (HB) Hollis Bay · bulk carrier · Liberia · Master: Capt. R. Okafor  [Copy IMO]│
│ [Voyage | Ship link | Papers | History]                                      │
│ Voyage: Santos ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━●━━━━━ Saltmere   50 min behind  │
│         speed ▁▂▃▅▄▃▂ 11.2 kn   weather: head sea 2.4 m   new ETA 15:05      │
│ Ship link: engine room log (codeView, levels, follow tail) · fuel chart      │
│ Papers: crew list, dangerous goods, cargo plan (asyncImage, skeletons)       │
└──────────────────────────────────────────────────────────────────────────────┘
```

- **Out front:** `table` with sorting, resizing and multi-select over a
  register that is made row by row as it is asked for, `searchField`,
  filter `chip`s, `breadcrumbs`, `tabs`, `avatar` (the operator's
  initials on its category color), `codeView`, `chart`, `asyncImage`,
  `skeleton`.
- **In support:** papers load through `KeyedLoads`; *Copy IMO* through
  the clipboard; a photo strip of the vessel is the Gesture Arena's
  carousel with momentum, inside a list that scrolls the other way.
- **Believable:** IMO numbers, flags, length overall and draft; the "Δ"
  column is the model's ETA against the booked one.
- **Steady:** Δ and ETA columns are numeric with fixed widths; the log
  shows "Jump to latest" instead of yanking the view.
- **Replaces:** Bridge, and the voyage half of Voyage.

### 5.5 Manifests (cargo)

**For:** what is on each ship, and what happens to it here.

```text
┌ Manifests ── [Import ▾][Release for discharge][Customs hold][Weigh][Seal][More ▾] [Commands] ┐
│ ┌ Holds ─────────┐┌ Containers (Kestrel Ore, 1,000,000 rows) ──────┐┌ Container ─────────┐ │
│ │ ▾ Kestrel Ore  ││ ID ▾        Size  Weight  Contents   Status    ││ ID   MSKU 418820 3 │ │
│ │   ▾ Hold 3     ││ MSKU4188203 40HC  26.1 t  Machinery  On board  ││ Reefer  ● (-18 °C) │ │
│ │     Bay 12     ││ TGHU0912775 20GP  18.4 t  Textiles   Hold ⚑    ││ Hazmat class  —    │ │
│ │ ▸ Corran Light ││ …                                              ││ Customs  [Hold ▾]  │ │
│ └────────────────┘└────────────────────────────────────────────────┘└────────────────────┘ │
│ 1 selected · 41,212 TEU on Kestrel Ore · discharge 62% · 3 cranes · est. finish 13:40      │
└─────────────────────────────────────────────────────────────────────────────────────────────┘
```

| Action | Consequence |
|---|---|
| *Release for discharge* | the model assigns cranes by the TEU released; the Schedule card's progress and the berth's finish time follow; crane telemetry starts |
| *Customs hold* on containers | they are flagged; Inspections queues their gate photos; the vessel cannot reach *Departing* until they are cleared |
| A reefer's set point in the property grid | the reefer's draw joins the grid model; Telemetry shows it |
| *Import ▾* | the host's file dialog, or a `dropZone` that takes a `.csv` dropped from the OS; parsing is a `Task` with progress |
| Ctrl+K | the `commandPalette`, which also reaches every page and setting |

- **Out front:** `toolbar` that spills into *More* as the window
  narrows, `tree`, a million-row `table`, `propertyGrid`, `statusBar`,
  `commandPalette`, `dropZone`.
- **Believable:** container IDs in the ISO 6346 shape, TEU, reefers with
  set points; a hold blocks a departure, as it does.
- **Replaces:** Manifest, and the drop zone of Voyage.

### 5.6 Inspections (gate cameras)

**For:** clearing containers that customs or the gate flagged, from
their photos.

```text
┌ Inspections · 4,980 captures today · 37 flagged ──────────── [All][Flagged][Held] ┐
│ ┌────┐┌────┐┌────┐┌────┐┌────┐┌────┐┌────┐┌────┐   ┌ Clear ┐ ┌ Damage ┐ ┌ Hold ┐ │
│ │▒▒▒▒││▒▒▒▒││░░░░││▒▒▒▒││ ⟳ ││ ⟳ ││▒▒▒▒││▒▒▒▒│   │  212  │ │   9    │ │  4   │ │
│ └────┘└────┘└────┘└────┘└────┘└────┘└────┘└────┘   └───────┘ └────────┘ └──────┘ │
│ ┌────┐┌────┐ … (virtual grid; decodes cancelled when scrolled away)               │
│ Loupe: TGHU 091277 5 · gate 2 · 06:04 · dent, left side, 40 cm                    │
│ decoded 312 · in flight 8 · abandoned 41 · released 96                            │
└──────────────────────────────────────────────────────────────────────────────────┘
```

| Action | Consequence |
|---|---|
| Drag photos to *Clear*, *Damage* or *Hold* (or press C, D, H) | the container's status changes in Manifests; *Damage* raises a claim note on the vessel's page; clearing the last hold lets the ship depart |
| Ctrl+Z | undoes by key, as today |
| Space | the loupe, larger, with the capture's details |

- **Out front:** virtual grid, `KeyedLoads` with progress, cancellation
  when scrolled away, drag onto bins, a loupe, keyboard culling.
- **Believable:** it is the inspector's actual job; the decoder's counts
  sit in a status line as an operator would see a camera system's.
- **Replaces:** Photo Culling.

### 5.7 Cargo flow

**For:** where cargo is moving right now, quay to yard to gate.

A `nodeGraph` of the terminal: berths, cranes, the yard's blocks, the
reefer stack, the gate, rail and truck. Each edge's thickness and label
show its flow from the model; a jammed node glows amber. Dragging a
crane node onto another berth reassigns it, which the model takes as a
command. This is the old Bridge's node graph given a job.

### 5.8 Captain portal: *Request a berth*

**For:** the ship's master, days out, asking for a berth.

The portal is the same app in the captain's role, reached by *Switch to
captain portal* in the avatar menu, on every host alike, the browser
included. The switch keeps the port running: a request submitted as the
captain is waiting in the harbourmaster's Schedule on switching back,
and the bell counts it. A strip under the title bar says which role is
showing and switches back in one click.

```text
┌ Captain portal · MV Aster Meridian ──────────────────────────────────────────┐
│ Request a berth at Saltmere                                     Step 2 of 3  │
│  Vessel        [Aster Meridian ▾]   LOA 294 m · draft 12.8 m (from register) │
│  Arrival       [2026-12-01 ▾📅]  [14:00 ▾🕑]   earliest tide window: 13:50   │
│  Cargo         ( ) Containers  ( ) Bulk  ( ) Reefer  ( ) Ro-ro  (segmented)  │
│  Services      [✓] Pilot  [✓] Tugs [ 2 ±]  [ ] Fresh water  [✓] Shore power  │
│  Dangerous goods  ▸ declare (disclosure) · drop the DG manifest (PDF) here   │
│  Contact       [ master@aster-meridian.example ]   ✓                         │
│  Notes         [ textArea                                                ]   │
│  [✓] I accept the port's tariff and berth rules (link)                       │
│                                        [Save draft]   [Submit request]       │
└──────────────────────────────────────────────────────────────────────────────┘
```

| Action | Consequence |
|---|---|
| Choose a date and time | the portal shows the nearest tide window for this draft, from the same rule the harbourmaster's Schedule uses |
| Tugs below the rule's minimum for the forecast | the field's error says why, and *Submit* waits |
| *Submit request* | the harbourmaster's bell counts one more, a toast and an OS notification (where the host has them) arrive, and a card appears in *Requested* |
| The harbourmaster confirms | the portal shows "Berth 3 confirmed, 14:20", with the same tide chart |
| *Save draft* | the draft persists for the session and reappears in *My requests* |

- **Out front:** a form whose validation, Tab order and *Submit only
  when valid* are the old Settings Form's and Cabin Booking's, now on a
  request that matters; `datePicker`, `timePicker`, `segmented`,
  `numberStepper`, `disclosure`, `dropZone`, `textField` with
  validation, `textArea`, `link` through `open_url`.
- **In support:** IME and the text input area in the fields; the
  notifications service; text editing with selection and the clipboard.
- **Replaces:** Cabin Booking, the form half of Voyage.

### 5.9 Captain portal: *Voyage plan*

**For:** a master telling the port, days ahead, that the ship is coming,
and keeping that up to date.

A route from the last port to Saltmere, a `calendar` range for the
passage, the planned speed, and a progress view the model updates:
position, speed, weather on the route, and whether the ship runs ahead
or behind. The master can *Report a delay* (a reason and a new ETA),
which moves the card's ETA in the harbourmaster's Schedule and may cost
the ship its tide window, which the portal then says plainly. A ship
that runs ahead is offered an earlier window if one is free.

- **Out front:** `calendar` with a range, `chart` of planned against
  actual speed, `progressBar`, `colorPicker` for the operator's line
  color on the map (the old Voyage's livery, which now shows on the
  Harbour map).
- **Replaces:** Voyage.

### 5.10 Telemetry (raw feeds)

**For:** an engineer or the duty officer reading what the port's systems
say.

```text
┌ Telemetry ── Feeds: [AIS][Weather][Cranes][Reefers][Grid][Tide][Markets]  [Filter…] ┐
│ ┌ rates ─────────────────────────────────────────────────────────────────────────┐ │
│ │ AIS   ▁▁▁▂▅█▇▃▁▁▁▁▂▆█▅▂   38/s     Grid load ▃▄▆█▇▅▃  9.8 / 12.0 MW  shedding  │ │
│ └────────────────────────────────────────────────────────────────────────────────┘ │
│ ┌ 06:12:41.208  INFO  crane.Q2   spreader locked, move 1184                      ┐ │
│ │ 06:12:41.330  WARN  grid       load 11.6 MW > 11.5 soft cap: defer reefers B   │ │
│ │ 06:12:41.331  INFO  reefer.B   cycle deferred 90 s (stack B, 212 units)        │ │
│ │ 06:12:44.002  INFO  tide.gauge 3.12 m rising 0.21 m/h                          │ │
│ │ …  4,096-line ring · following ▼                              [Jump to latest] │ │
│ └────────────────────────────────────────────────────────────────────────────────┘ │
│ Controls: [Pause crane shift] [Restore reefers] Grid cap [12.0 MW ±]               │
└────────────────────────────────────────────────────────────────────────────────────┘
```

The feed is not a waterfall. It is quiet between tides, bursts as ships
arrive and cranes start, and shows the grid controller balancing: load
rises, reefers are deferred, load falls, reefers resume, and the
sequence repeats until the load settles. The user's controls change the
system it reports on:

| Control | Consequence |
|---|---|
| *Pause crane shift* | crane telemetry stops; grid load falls; discharge stalls, and the Schedule's finish times slip |
| Grid cap up | fewer deferrals, quieter feed; the Dashboard's grid tile shows the new cap; above the substation's rating the model trips a breaker, an incident |
| *Restore reefers* | load spikes; the controller sheds cranes instead; container temperatures recover in Manifests |
| A feed chip off | that feed's lines are filtered, and its producer, no longer read, stops publishing |

- **Out front:** a `codeView` of a 4,096-line ring with level tags,
  follow-tail that holds while scrolled up, filter, chips, `sparkline`s
  and a `chart` from a `Latest` 30 times a second.
- **In support:** the feeds are a `Stream` with many producers; a burst
  past its capacity is refused and counted, and the status line says
  "dropped 1,212 lines during the AIS storm" rather than pretending.
- **Replaces:** Log Tail.

### 5.11 Incidents (replay)

**For:** understanding what happened, and what would have prevented it.

The training scenario *Night gale* contains a recorded incident: at
03:15 the bulk carrier **Kestrel Ore** struck the quay at berth 4 while
berthing in a 31-knot gust with one tug made fast instead of two.

```text
┌ Incidents › Allision at B4 · 03:15 · Kestrel Ore ────────── [Report ▾][Export] ┐
│ ┌ replay (the Harbour map at that time, zoomed on B4) ───────────────────────┐ │
│ │          ▶ Kestrel Ore  →→→  ▌quay        wind ↘ 31 kn                     │ │
│ └────────────────────────────────────────────────────────────────────────────┘ │
│ 02:40 ●──────────●────●──────────────●━━━━━━━━━━┃━━━━ 03:20                     │
│     pilot     tug 2 cast off  gust 31 kn   contact  (markers)  [◀◀][▶][▶▶]     │
│ Replay matches the recorded run · checksum 7f3a…c2 ✓                           │
│ ┌ What if ───────────────────────────────────────────┐                         │
│ │ from 03:05:  tugs [2 ±]  approach speed [━━●── 0.4 kn]  [Run from here]     │
│ │ outcome: closest approach 4.2 m · no contact ✓                              │
│ └────────────────────────────────────────────────────┘                         │
│ [Add to report]  [Propose rule: 2 tugs above 25 kn → Settings › Port rules]     │
└────────────────────────────────────────────────────────────────────────────────┘
```

- **Out front:** a `timeline` scrubber with markers (Ctrl+Left and Right
  jump between them), the replay drawn by the same map, the checksum
  that proves the replay equals the recording, and branching from any
  instant.
- **The consequence that spreads:** *Propose rule* opens the rule in
  Settings, prefilled; accepting it makes Schedule's *Clear to approach*
  ask for two tugs whenever the forecast is above 25 knots, from then
  on.
- **The live sim can cause one too.** Clear a long ship into a gale with
  one tug, and the model may produce a new incident; it is listed here,
  replayable, with the user's own commands in its log.
- **Replaces:** Time Machine.

### 5.12 Settings (the one place)

**For:** everything the user can set, in one page that looks like a real
app's settings.

```text
┌ Settings ─────────────────────────────────────────────────────────────────────┐
│ ┌──────────────────┐ [Presets] [Color and theme] [Size, spacing and shape]    │
│ │ Profile          │ [Text and layout] [Animation, motion and performance]    │
│ │ ▸ Appearance     │ ┌ Presets ─────────────────────────────────────────────┐ │
│ │ Notifications    │ │ Design      [Default ▾]  Fluent · Libadwaita · …     │ │
│ │ Units & time     │ │ Density     (Compact | Comfortable | Roomy | Custom) │ │
│ │ Port rules       │ ├ Color and theme ─────────────────────────────────────┤ │
│ │ Simulation       │ │ Theme       (System (Dark) | Light | Dark)           │ │
│ │ Developer        │ │ Page color  [Design's own] ■ ■ ■ ■ ■ ■ [More colors] │ │
│ │ About            │ │ Accent      [System (…)] ■ ■ ■ ■ ■ ■ [More colors]   │ │
│ └──────────────────┘ │ Contrast    [✓] System  [●━━━━] 0%                   │ │
│                      │ Transparency, Color adjustments                      │ │
│                      ├ Size, spacing and shape ─────────────────────────────┤ │
│                      │ Spacing     [━━●━━] Comfortable                      │ │
│                      │ Target size, Corner shape, Corners, Border width     │ │
│                      ├ Text and layout ─────────────────────────────────────┤ │
│                      │ Text size   [━━●━━] Regular                          │ │
│                      │ Text scale, Typeface                                 │ │
│                      │ Layout direction (Left to right | Right to left)     │ │
│                      │ Zoom        [-] 100% [+]                             │ │
│                      ├ Animation, motion and performance ───────────────────┤ │
│                      │ Animation style (Instant | Smooth | Bouncy)          │ │
│                      │ Animation speed, Animations, Sample                  │ │
│                      │ Map rendering (Full | Reduced | Flat)                │ │
│                      │ Readout, Live mode, Refresh, [Open performance panel]│ │
│                      └──────────────────────────────────────────────────────┘ │
│                      [Reset appearance]                                       │
│                      ┌ Preview ─────────────────────────────────────────────┐ │
│                      │ a card, a button and status chips                    │ │
│                      └──────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────────────┘
```

| Section | Settings | Where it shows |
|---|---|---|
| Profile | name, initials or photo (`avatar`), email, role | the title bar, the Dashboard's greeting, the captain portal's sender |
| Appearance | one page of `zui_appearance`'s five groups, with a button for each above them that brings it to the top. Presets: design, density. Color and theme: theme, page color, accent, contrast, transparency, color adjustments. Size, spacing and shape: spacing, target size (larger targets for a finger), corner shape, corners, border width. Text and layout: text size, text scale, typeface; then the tour's own layout direction and zoom. Animation, motion and performance: animation style (instant, smooth, bouncy), animation speed and animations (all, no slow ones, quick ones only, off), the style and the speed disabled with "Animations are off." while animations are off, and a sample, a mark that crosses a track when pressed or when one of them changes; then the tour's own map rendering, readout (hidden, status bar, status bar and strip), live mode, 1 Hz refresh and *Open performance panel* | every page at once; a color adjustment also re-colors vessel status on the map and the chart's series; the readout in the status bar (§7) |
| Notifications | per category (requests, incidents, weather, ETA changes): in app, on the desktop, both or none; quiet hours (two `timePicker`s); a *Send test* button | the bell, toasts, the host's notifications |
| Units & time | knots or km/h; metres or feet; port time or UTC; 24-hour or 12-hour | every readout, the timeline's ticks, the portal |
| Port rules | under-keel clearance, the berthing wind limit (the model holds one for every berth), the tugs by length and in high wind, reefer priority, grid soft cap, as a `propertyGrid` with changed-from-default dots | the model, so the Schedule, the map's channel band, the portal's windows and the grid (§4.2) |
| Simulation | scenario (Spring tides, Night gale, Peak season, Quiet Sunday), speed, weather severity, traffic volume, *Restart scenario* | the whole port; a restart is identical each time, which a `banner` notes |
| Developer | `zui_debug` panel (F12), *Stress scenarios* (§5.13), *Watch window* | — |
| About | Berthline's version, and *About zui* (§5.15) | — |

- **Out front:** the settings are real and spread; a `groupBox` per
  group, a `labeledRowWith` per setting with its description,
  `segmented`, `slider`, `dropdown`, `toggle`, `colorPicker`,
  `propertyGrid`. Appearance is `zui_appearance`'s groups, in the tour's
  words, the tour's own settings after those they belong with, so a
  setting `zui_design` describes later shows there with no edit to the
  tour.
- **In support:** the tokens resolve again only in the frame a choice
  changes; a choice set "System" follows the host's environment until
  the user overrides it.
- **Replaces:** Settings Form, Tokens, One Declaration's environment
  buttons, the preferences popover.

### 5.13 Stress scenarios (Break It, as a training tool)

Under *Settings › Developer › Stress scenarios*, and as the *Peak
season* scenario's own controls: sliders that raise the vessels tracked,
the telemetry rate, the container rows in view and the overlays on the
map past the engine's limits. The app keeps working: the map draws the
vessels that fit and says "showing 4,096 of 6,212 vessels: display
limit"; the status bar's *Diagnostics* turns amber and opens to what was
kept and dropped; nothing is corrupted, and moving the sliders back
recovers. A port's systems do degrade under a surge, and the app shows
how it degrades without breaking.

### 5.14 The watch window (Quiet Machine)

A button on the Dashboard and in *Settings › Developer*: **Watch**. It
opens a small window (or, where windows cannot be opened, a pinned
`popover`) of the readings a duty officer glances at: the port clock,
the tide, the wind, the next arrival's countdown, the grid. Each updates
only when its value changes, and the window's foot says, in small type:
"12 frames in the last minute · a 60 Hz loop would have drawn 3,600".
Its *Compare* toggle runs it as a game loop for contrast. It is the most
idle-friendly thing in the app, and the place where the idle claim is
measured, beside a page that barely moves.

### 5.15 About zui

The little button the owner asked for: *About zui* at the bottom of the
avatar menu, in Help, and in *Settings › About*. A `dialog`, one
paragraph and one picture of the frame (declare, lay out, draw, sleep):

> Berthline is built with zui, an immediate-mode UI engine for Zig. The
> application describes its whole interface every frame; zui lays it
> out, draws it on any renderer and host, and sleeps until something
> changes.

Nothing in it lists the app's pages or features. Its wave is where the
easter egg starts (§5.17).

### 5.16 Handbook (Field Guide, absorbed)

F1, or *? Handbook* on the rail: the port's operator handbook, the
standard operating procedures a real platform links to. Sections on
`tabs` (Start here, Berthing, Cargo, Weather, Systems, For developers),
`breadcrumbs`, interactive `card`s, `scrollArea`s whose bar widens under
the pointer. *For developers* is where the app admits what it is: how
Berthline is built, which zui feature each page leans on, and the
gesture log of the Gesture Arena, kept on a pad of its own. It is the
one place the tour explains itself, and the user has to go looking for
it.

### 5.17 The easter egg (Clickable Chaos, kept as it is)

Click the wave in *About zui* three times, or type "make waves" in the
command palette: the 240 cards of Clickable Chaos rise and turn in their
wave, each still hit where it is drawn, under the title "Sea state 9".
Escape returns to the app. Offered only where the renderer draws
`.transform`; elsewhere the wave does nothing. The tide and waves the
storyboard builds elsewhere are their own, practical idea; this one
stays a toy.

## 6. Where every current screen goes

| Today | Goes to |
|---|---|
| Overview | *About zui* (§5.15) |
| Tokens | *Settings › Appearance*'s preview (§5.12) |
| Harbor | Dashboard (§5.1) and the map's look (§5.2) |
| Harbor X-ray | removed; *Handbook › For developers* covers what it explained |
| Photo Culling | Inspections (§5.6) |
| Log Tail | Telemetry (§5.10) |
| Kanban | Schedule (§5.3) |
| Settings Form | Settings (§5.12), and the portal's form validation (§5.8) |
| Field Guide | Handbook (§5.16), and its components across every page |
| Cabin Booking | *Request a berth* (§5.8) |
| Manifest | Manifests (§5.5) |
| Voyage | *Voyage plan* (§5.9), and its drop zone in Manifests |
| Bridge | the vessel's *Ship link* tab (§5.4) and Cargo flow (§5.7) |
| Quiet Machine | the watch window (§5.14) |
| Time Machine | Incidents (§5.11) |
| Break It | Stress scenarios (§5.13) |
| Gesture Arena | the Harbour map (§5.2), the vessel's photo carousel (§5.4) |
| Light Lab | the map's lighting and *Map rendering* (§5.2.1) |
| One Declaration | *Preview as the master sees it* on a port dues statement: the vessel's *Papers* tab shows one invoice in the six views at once (their theme, contrast, text size, direction, density), since the captain's settings are not the harbourmaster's |
| Clickable Chaos | the easter egg (§5.17) |
| Preferences menu | Settings (§5.12) |

## 7. Performance, on every page, without moving anything

### 7.1 Where it lives

A **readout at the trailing end of the status bar**, on every page. It
is in the same place on every page, takes a fixed width, and never
pushes anything else:

```text
│ … Diagnostics ok │ ◐ idle   0.15 ms   0 /s │        compact (default)
│ … Diagnostics ok │ ● live   0.42 ms  60 /s │        while frames are being declared
```

- The dot says what the loop is doing: sleeping until input, waiting for
  a deadline, or declaring every refresh.
- A click opens the **performance panel**, a pinned `popover` above the
  status bar (or its own window, *Pop out*): today's strip and frame
  inspector together, with the 120-frame sparkline, the split of the
  last frame, the limits and diagnostics, and the environment.
- *Settings › Appearance* chooses hidden, compact, or compact with the
  full strip docked above the status bar for those who want it always.

### 7.2 Why today's strip moves, and the rule that fixes it

Today each `stat` in the strip (`apps/tour/src/tour.zig`, `fn strip`)
prints its value in proportional type into a box sized by that text, in
rows whose siblings follow it. "9.8 us" becomes "12.4 us" and every stat
to its right moves; "on input (sleeping)" becomes "in 0.43 s" and the
whole row shifts. Several values changing at once compound it.

The rule for every live value in the app (the strip, KPI tiles, the
clock, ETAs, table cells, the grid's MW):

1. **A slot, not a string.** The value's box is as wide as the widest
   text its format can make ("-9999.9" for a signed decimal, "23:59:59"
   for a clock, the longest name for an enumeration), measured once per
   style through `ui.measureText` (`core/src/context.zig:1278`) and
   cached until the tokens change.
2. **Tabular figures.** Values use the `numeric` type role, whose
   figures are all one width (SPEC.md §18.6), so digits do not shift
   each other inside the slot.
3. **Aligned to the end,** so the units' column stays put.
4. **Labels and units are separate, static texts,** measured once and
   cached.
5. **Clamped to the slot.** A value past its template shows the
   template's ceiling ("9999+ µs") rather than overflowing.
6. **Read at a human rate.** A readout changes at most four times a
   second, showing the latest value then; the sparkline beside it still
   draws every frame. It adds a frame only to show a value it held back,
   at the moment the hold ends; otherwise it chooses which of the frames
   already declared change the text.

This is a component other applications need too: a `readout` in
`zui_widgets`, built on the public API (a module before core):

```zig
widgets.readout(ui, .of("strip.declare"), .{ .widest = "9999.9", .unit = "µs" }, "{d:.1}", .{latest.declare_us});
widgets.readout(ui, .of("clock"), .{ .widest = "23:59:59" }, "{d:0>2}:{d:0>2}:{d:0>2}", .{ hours, minutes, seconds });
```

## 8. Every zui feature, and where it is used

| Feature | Out front | In support |
|---|---|---|
| Declaration, layout, scroll, clip, floating | every page | the shell |
| Text caching and the fast path | Telemetry, Manifests' table | readouts measure nothing after their first frame |
| Ids, persistent state | — | every card, panel and springing vessel |
| Focus, Tab order, intents | the portal's form, Schedule's keyboard moves | every page |
| Gestures: pan, zoom, momentum, double tap, long press, lasso, custom | Harbour map, vessel carousel | Schedule's long press to lift a card on touch |
| Drag and drop, refused drops | Schedule, Inspections | Cargo flow's crane reassignment |
| Files dropped from the OS | Manifests' import | the portal's DG manifest |
| Host requests: cursor, text input area | — | every field, the map's grab cursor |
| Chrome regions, system material | the title bar | the rail |
| Semantics | — | every vessel, card, berth and control |
| Many windows | the watch window and the performance panel, where the host opens windows | the role switch, which needs none |
| Services: clipboard, notifications, file dialogs, open URL, menus | *Copy summary*, request alerts, export, tariff link, menu bar | each behind `ServicesOf(Host)`'s guard, with an in-app fallback |
| `Latest` | KPIs, positions, tide, grid | — |
| `Stream` and refusals | Telemetry, activity | Schedule's phase events |
| `Task` | report export, manifest import | route ETA in the portal |
| `KeyedLoads` | Inspections | chart tiles, vessel papers |
| Demand (`framesSinceRead`) | the status bar's "paused: not on screen" | every producer |
| `nextFrame`, sleeping, deadlines | the watch window | the clock ticks by `requestFrameAt` |
| Replay, determinism | Incidents | scenario restarts |
| Limits and `Diagnostics` | Stress scenarios | the status bar |
| Motion: tween, spring, exit ghosts, reduced motion | Schedule's cards, departing ships | vessels gliding, every overlay |
| Effects: gradient, shadow, glow, backdrop blur, transform, materials | the map's lighting, *Map rendering* | vessel headings, panels over the map |
| Corner shapes | the map's chamfered labels | every card |
| Design tokens: theme, high contrast, density, color adjustments, text scale, direction, motion | Settings › Appearance | everything |
| Designs (`zui_themes`) | the design dropdown | — |
| Zoom | Ctrl+= and Ctrl+- | — |
| `zui_widgets`, every widget | listed per page in §5 | — |
| `zui_widgets_data`, every component | Manifests, Schedule, the portal, Settings | — |
| `zui_widgets_views`, every view | Telemetry, Dashboard, vessel page, Cargo flow, Incidents, the map's minimap | — |
| `zui_debug` | F12, *Settings › Developer* | — |
| `zui_reflect` | Port rules' property grid | — |

## 9. What zui lacks for it, found while storyboarding

- **Lines and curves.** The tide chart, the channel, routes and the
  approach track are curves; `zui_widgets_views` draws curves in boxes
  until `17-draw:07-vocabulary`. The map's coastline will look blocky
  until then; the storyboard accepts that and draws the coast from boxes
  at the chart's resolution.
- **Wheel zoom on the map:** `Manipulation` does not say a wheel moved
  it (`11-polish:24-the-tour`'s Status). The map zooms with Ctrl+wheel
  only once it does.
- **Many windows on the web and the terminal:** the watch window and the
  performance panel fall back to pinned popovers.
- **A localized captain:** the portal in Arabic would show right to left
  for real; until `27-locale`, *Layout direction* mirrors English.
- **The readout component** (§7.2) is new, in `zui_widgets`.

## 10. Build order

Each is a slice that leaves every check green, the tour runnable, and
the documents current. Proposed as items of
`docs/roadmap/11-polish/README.md`:

1. **The port model** (`apps/tour/src/port/`): tide, vessels, berths,
   rules, grid; deterministic; tested headlessly with no zui. Its
   scenarios and checksums.
2. **Readouts and the status bar:** `zui_widgets.readout`, the shell's
   status bar with the compact performance readout and the panel; the
   strip goes. This fixes the instability first, on today's screens.
3. **The shell:** title bar, rail, banner, Settings with Appearance; the
   preferences popover goes; folds in `11-polish:47-design-switcher`.
4. **Schedule and Harbour** on the model, with the command queue;
   Kanban, Gesture Arena and Light Lab go.
5. **The captain portal:** request and voyage, behind a role switch on
   every host; Cabin Booking and Voyage go.
6. **Dashboard, Vessels, Manifests, Inspections, Cargo flow;** Harbor,
   X-ray, Manifest, Photo Culling and Bridge go.
7. **Telemetry and the grid's balance;** Log Tail goes.
8. **Incidents, Stress scenarios, the watch window;** Time Machine,
   Break It and Quiet Machine go.
9. **Port rules and Simulation settings that spread; Handbook; About
   zui; the easter egg;** Overview, Tokens, Field Guide, Settings Form
   and One Declaration go.

Through every slice: the tour's headless test declares every page in
pixels and in cells, audits it in light and dark, and drives each
workflow of §4 with `zui_testing.Driver`; the terminal's
`--every-screen` becomes `--every-page`; the cycle and `--measure-idle`
run on the Dashboard with the simulation paused, and on the watch window
with it running.

## 11. Decisions

Made with the owner on 2026-11-27:

1. **The name** is Berthline, the port the Port of Saltmere.
2. **The training banner** stays, always shown.
3. **The captain portal is a role switch** in the one window, so it
   works the same in the browser.
4. **The default speed** is 30×, a tide cycle in about 25 minutes.
5. **The build steps keep the name `tour`:** the simulation is the
   tour's substrate, so nothing in CI or the documents is renamed.
