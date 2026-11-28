# The tour

The tour is being rebuilt as Berthline, a harbour management platform on
a simulated port: [STORYBOARD.md](STORYBOARD.md) is the plan, and
`11-polish:52-port-model` to `11-polish:60-rules-that-spread` its items.
What follows describes the tour as it stands.

`zui_tour` shows what zui does today, four ways, for any host, renderer
and font system: a product built on it, the same product with each
feature pointed out, real problems solved plainly, and pages built to
impress:

```zig
const Tour = zui_tour.App(.{ .Host = zui_raylib.Host, .Renderer = zui_raylib.Renderer, .Text = zui_truetype.Text, .renderer_name = "raylib" });
```

is an application `zui_app.run` runs. It sets its text in the three
`zui_fonts` typefaces, laid out for the placement the renderer draws,
draws every color from the tokens `zui_design` resolves from zui's
default design and the user's preferences, and offers a screen only when
the renderer draws what it needs. It imports no renderer, host or font
system, and compiles for `wasm32-freestanding`. Each renderer's or
host's `tour` target names it with its own host, renderer and font
system:

| Target | Run from |
|---|---|
| raylib's window and renderer | [renderers/raylib/](../../renderers/raylib/README.md#the-tour) |
| a native window, drawn by the sokol renderer | [hosts/native/](../../hosts/native/README.md#the-tour-on-a-native-host) |
| the terminal | [renderers/terminal/](../../renderers/terminal/README.md) |
| a browser, in a Web Worker | [hosts/web/](../../hosts/web/README.md) |

A status bar along the bottom names the screen and whether the last
frame's diagnostics were ok, and ends in a compact performance readout:
a dot and a word for what the loop is doing (`idle` until input, `wait`
for a `requestFrameAt` deadline, `live` while it declares every
refresh), the last frame's time in milliseconds, and the frames of the
last second. Each is a `zui_widgets` `readout`, a value in a slot as
wide as the widest text its format makes, so nothing on the bar moves as
the values change, and none changes more than four times a second. A
click on it, or **Ctrl+I**, opens the performance panel, a pinned
`popover` above the status bar that leaves the screen taking input: how
many frames were declared, and in the last second; why the last frame
was declared (input, a resize, `requestFrame`, a `requestFrameAt`
deadline, a source); what `nextFrame` asked for; the cost of
`beginFrame`, declaration, layout and emission, and the renderer's
drawing; element and command counts; how many texts missed the
measurement cache; the last 120 frames; the frame's limits and
diagnostics; and the environment. A second click, Ctrl+I or Escape
closes it. **F12** opens zui's own inspector, `zui_debug`, along the
right edge: the frame's diagnostics, the fallbacks in effect (what the
renderer lowers and the host lacks), each zone's time from its
`ZoneTimer` tracer, the element tree, and the configs of the element
under the pointer. `zui_app`'s `zuiObserve` hands it each frame. The
tour sets the record's zoom and the environment changes it makes up,
hands each frame to `zui_debug` while its panel is open, and times each
step for the status bar.

Each screen belongs to a lane. The rail is `zui_widgets`'
`navigationList`, a section for each lane holding its screens, each row
showing the shortcut that reaches it; a click, or Up and Down while it
has focus, shows another screen.

| Screen | Lane | What it shows |
|---|---|---|
| Overview | Start | zui in one sentence, how a frame goes (declare, lay out, draw, sleep), and every screen this renderer is offered, by lane, opened by click or key; it asks for no frame, so the tour idles here |
| Harbor | Flagship | an operations console for 5,000 services: KPI tiles from a `Latest` source with sparklines, a sortable table that declares only the rows in view, a details panel, an events feed from a `Stream`, a deploy dialog in a focus scope, tooltips anchored to their element, toasts that leave with an exit animation, panels with continuous corners (round on a renderer that draws only round ones), and semantics on rows, tiles and the dialog; its producers run only while it is read |
| Harbor X-ray | Flagship | the same console from the same state, with 14 numbered nodes attached to its real elements. Each opens a card saying what the feature is, why it matters, and live proof from this frame (rows declared, values published and skipped, `framesSinceRead`, texts measured, why the frame was declared, what the renderer lowered, which corner shapes it drew round), with buttons that try it: a burst of events, right to left, 200% text, high contrast. It also outlines regions and shows a timeline of why each frame was declared |
| Photo Culling | Field case | 5,000 photos in a virtual grid, each decoded through `KeyedLoads` on other threads with progress and cancelled when scrolled away; pick, reject and undo by key, drag onto bins, a loupe, and the decoder's counts |
| Log Tail | Field case | a busy service's log through a `Stream`, with its rate through a `Latest` 30 times a second: a 4,096-line ring in a virtual list, level chips, a filter, follow-tail that holds when scrolled up, and a 10,000-line burst that shows what the stream refused |
| Kanban | Field case | four lists of cards dragged within and between lists with a drop indicator and auto-scroll, moved by Ctrl+arrows, deleted with an exit animation, and an actions menu in a focus scope |
| Settings Form | Field case | an account form with validation, a sensible Tab order and Save only when valid, and switches that change the real environment (right to left, high contrast, text at 150% and 200%) so it is seen to hold up |
| Field Guide | Field case | a documentation browser built from `zui_widgets`' containers and navigation: its sections (Getting started, Layout, Containers, Navigation, Tokens, Changelog) on underline tabs, each with its own guides, example and update to follow; an overview, examples and settings in a pill groove; how many guides the section holds; breadcrumbs that follow both; interactive cards, group boxes of settings, and scroll areas whose scrollbar widens under the pointer and fades when idle |
| Manifest | Field case | a cargo manifest of a million containers built from `zui_widgets_data`: a toolbar whose items spill into a More menu as the window narrows, the ships' holds in a tree beside the containers in a sortable table that declares only the rows in view, the selected container's papers in a property grid, a status bar, and a command palette on Ctrl+K or the toolbar's Commands |
| Quiet Machine | Spectacle | a busy page (a clock, a sensor, a countdown, a ticker) that declares a frame only when something changes, counted against a 60 Hz loop, with why each frame was declared and what `nextFrame` says; a toggle compares it with a game loop |
| Time Machine | Spectacle | a small deterministic world of flung balls, a pure function of its input log: a scrubber replays it to any step, interacting in the past branches, and a checksum proves the replay matches the live run |
| Break It | Spectacle | sliders that push elements, depth, text bytes, render commands, effects and state slots past their limits, with the frame's `Diagnostics`: what was kept and dropped, and nothing corrupted |
| Gesture Arena | Spectacle | a map that pans and pinch-zooms, holding a list that holds a carousel with momentum, and a lasso that claims presses; a log says which element took each gesture and why |
| Light Lab | Spectacle | gradients mixed in OKLab, shadows and glow, frost over a moving scene, the renderer's materials, and round, continuous and chamfered corners at the radius the controls set, each beside how a renderer without it lowers it, with its declaration printed as Zig. Frost needs `.backdrop_blur` and materials a `MaterialHandle` of patterns |
| One Declaration | Spectacle | one function's invoice in six views (dark, light, high contrast, 150% text, right to left, compact) sharing one state, and buttons that change the real environment |
| Clickable Chaos | Spectacle | offered only to a renderer that draws `.transform`: 240 cards turned and scaled in a wave, each hit where it is drawn |
| Tokens | Start | what `zui_design` resolved the tokens to from the preferences the menu chose: the preferences, control heights, status colors and widgets they give |

Every setting the tour offers is in one menu, a `popover` that
**Preferences** on the top bar opens, or Ctrl+,: the zoom and the light
or dark theme; density, color vision, contrast and text size, chosen
over what the environment reports and resolved by `zui_design` into new
tokens only when one changes, which every screen follows; live mode, the
1 Hz refresh and the performance panel; and, while a screen that keeps
toggles of its own is open, a section of them (Harbor X-ray's outlines
and timeline, Log Tail's following, the Field Guide's cards, the Quiet
Machine's game loop, the Gesture Arena's lasso, the Light Lab's moving
scene and glow, the Clickable Chaos wave). Opening it focuses its first
control; Tab and Shift+Tab move between its settings, each control takes
its own arrows, and Escape or a click outside closes it and gives focus
back to its button. **Keep open** pins it: it stays open beside the
screen, which still takes the pointer and Tab, so a change shows as it
is made, until the button or Ctrl+, closes it.

Ctrl+1 to Ctrl+0 jump to the first ten screens, Ctrl+PgDn and Ctrl+PgUp
to the next and previous, Ctrl+= and Ctrl+- zoom (through
`FrameParams.zoom`), Ctrl+L declares a frame at every refresh to watch
the costs live, Ctrl+, opens the preferences, and Tab moves focus.

![Harbor, the flagship console](../../renderers/raylib/docs/harbor.png)

## Development

Run from `apps/tour/`; the first build fetches stb, since the tests
measure with `zui_truetype`:

| Command | What it does |
|---|---|
| `zig build test` | run the simulated port's tests (`src/port/tests.zig`): its runs repeat to the checksum, its tide, traffic and grid behave, and the night gale's allision happens only as recorded; declare every screen headlessly on renderers that draw every optional command and none, in pixels and in cells; audit every screen with `zui_design.audit` in light and dark, expecting no text contrast finding and exactly the causes `11-polish:25-focus-ring-on-fills` and `11-polish:26-small-targets` record; open the preferences menu, pinned and not, on every screen, inside the window in pixels and in cells and audited clean in light and dark; drive it with `zui_testing.Driver`, reaching and changing every setting by keyboard, pinning it while the screen takes clicks, and showing each screen's toggles only on that screen; resolve the menu's choices over the environment's and audit the Tokens screen clean; and check the tour's compile errors |
| `zig build check` | compile the tour and its tests, natively and for `wasm32-freestanding`, and the simulated port for `wasm32-freestanding` |
