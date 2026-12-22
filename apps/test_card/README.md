# The test card

`zui_test_card` is a small, fixed application every backend draws, built
for the checks that run it: the picture a station broadcasts so every
receiver can be compared against it and its faults show.

```zig
const App = zui_test_card.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });

pub fn main(init: std.process.Init) !void {
    try zui_app.run(App, init, .{ .title = "zui test card (gpu)", .size = zui_test_card.window_size });
}
```

is an application `zui_app.run` runs. The card is 640×384 units, which
is 80×24 cells of 8×16, so a terminal lays out the same card. It sets
its text in `zui_fonts`' Atkinson Hyperlegible, its bold and Liberation
Mono, and its icons in the Tabler Icons subset, laid out for the
placement the renderer draws, and takes every color from the tokens
`zui_design` resolves from zui's default design, light and compact,
whatever the environment reports. It imports no renderer, host or font
system, and compiles for `wasm32-freestanding`. `host_name` names the
host in the `identity` region; without it, the host's type name does.

## The card

Each region has an id, `zui_test_card.Region.id`, and exists to make one
check fail:

| Region | Where | Contents |
|---|---|---|
| `identity` | 0,0, 640×32 | the scene, the renderer, the host, the viewport, the placement and the fonts' fingerprint |
| `swatches` | 0,32, 640×64 | each color role of the default design as a labelled tile, and a ramp of 16 greys |
| `text` | 0,96, 320×208 | a line per type role, `Hxgjpqy WMW 0123456789`, and a line cut short by its clip |
| `geometry` | 0,304, 320×80 | borders 1, 2 and 3 wide, corners at radii 0, 4 and 12, a box at a half-unit offset, and one-unit hairlines, each a divider between children, so a terminal draws each one cell thick |
| `clip_and_scroll` | 320,96, 320×96 | a scroll box already scrolled, its rows crossing the clip, one with a bar wider than it, and `zui_widgets`' thin scrollbar, shown whenever the rows do not fit |
| `layers` | 320,192, 320×96 | the anchor of a tooltip over the page, and the modal dialog the `dialog` scene opens over it, which the anchor opens in a scripted run |
| `controls` | 320,288, 320×96 | a button, checkbox, slider and text field, each with its value printed beside it |

A swatch's label is its role's code: `o` for `on_`, `c` for
`_container`, so `oacc` is `on_accent_container`:

| Code | Role | Code | Role | Code | Role |
|---|---|---|---|---|---|
| `bg` | background | `ac` | accent | `wnc` | warning_container |
| `sf` | surface | `oac` | on_accent | `ownc` | on_warning_container |
| `sfr` | surface_raised | `acc` | accent_container | `ok` | success |
| `sfs` | surface_sunken | `oacc` | on_accent_container | `ook` | on_success |
| `sfo` | surface_overlay | `sec` | secondary_container | `okc` | success_container |
| `sfi` | surface_inverse | `osec` | on_secondary_container | `ookc` | on_success_container |
| `on` | on_surface | `dg` | danger | `sel` | selection |
| `onm` | on_surface_muted | `odg` | on_danger | `osel` | on_selection |
| `oni` | on_surface_inverse | `dgc` | danger_container | `ol` | outline |
| `ona` | on_surface_accent | `odgc` | on_danger_container | `olm` | outline_muted |
| `wn` | warning | `own` | on_warning | `fo` | focus |
| `scr` | scrim | `sh` | shadow | `rim` | rim |

A **scene** is the card in one state, `zui_test_card.Scene`:

| Scene | What it shows |
|---|---|
| `rest` | the card with nothing hovered, pressed or focused |
| `hovered` | the pointer over the `controls` region's button |
| `pressed` | the primary button down on that button |
| `focused` | Tab pressed from nothing focused: the `layers` region's anchor focused, with its ring and its tooltip above it |
| `dialog` | the modal dialog open over the page, behind its scrim |
| `scrolled` | the scroll box scrolled further |
| `decorated` | the `text` region's lines underlined and struck: at the display and body sizes, in a color and a thickness of its own, and one that wraps, underlined on both its lines, each underline broken around the letters that cross it |

Each scene is a pure function of its state: drawn after any other scene,
or held, its frame is the same. Only a context's very first frame
differs: its scrollbar is placed from the frame before, so it shows from
the second. The card has no clock and no motion: it replaces the host's
measurements and input with its own in `zuiRecord` (its size, a clock of
60 frames a second, an environment with reduced motion, and the pointer,
the press and the Tab its scene is in), keeping only lifecycle events,
and clears the focus as it leaves a scene. `zui_test_card.Card` is the
card alone, for a driver that begins and ends its frames itself, as the
terminal's `--dump` and the tests do, through `declareWithoutHost`, at
the scale its `scale_without_host` names: a pixel a unit unless a dump
into a terminal's cells sets the terminal's.

Its flags:

| Flag | What it does |
|---|---|
| `--scene <name>` | hold one scene; without it, the scenes in turn, a frame each, while `--frames` is given, and `rest` otherwise |
| `--frames <count>` | quit after this many frames, printing the frames drawn, the renderer's overflows where it counts them, and whether every frame's diagnostics were clean: `--frames 7` draws every scene once |
| `--hidden` | for the target: keep the window hidden |
| `--screenshot <path>` | for the target: save the window once the scene settles, then quit; no target saves one yet |
| `--script` | run [the script](#the-script) through the host's own input, checking each step, then quit, exiting with an error at the first step that fails |

Each renderer's or host's `test-card` target names it with its own host,
renderer and font system, and runs it with `zui_test_card.run`, which
runs it as `zui_app.run` does and then reports how `--script` ended:

| Target | Run from |
|---|---|
| a native window, drawn by the GPU renderer | [hosts/native/](../../hosts/native/README.md#the-tour-on-a-native-host) |
| the terminal, and its `--dump` without one | [renderers/terminal/](../../renderers/terminal/README.md#development) |

## The script

`--script` drives the card with input instead of scenes:
`zui_test_card.script.steps` is a table of 16 steps, each a few actions
(point at an element, press, release, a key, typed text) and what the
card shows once they settle. It hovers the `controls` region's button,
presses and releases it, clicks the page, which clears the focus, Tabs
to the anchor, opens the dialog with Enter and closes it with Escape,
Tabs through the button, the checkbox (unchecking it with Space), the
slider and the text field, drags the slider past its end, clicks into
the field and types ` ok`. After each step it checks the values the
`controls` region prints (`clicks 1, off, 1.00, "zui ok"` at the end),
which element has focus, and, where the step lands in a scene
(`hovered`, `pressed`, `rest`, `focused`, `dialog`), the frame: a
reference card in a context of its own draws that scene with the step's
values, and the two frames' commands must be the same, one by one. A
step that fails names itself, what it expected and what it found, and
the run exits with `error.ScriptFailed`:

```text
error: zui_test_card: the script failed at step 2 of 16, "press the button": nothing has focus, expected `button`
```

In a scripted run the card keeps the host's input, each event at its own
clock, the anchor opens the dialog and Escape, Cancel or Confirm closes
it, and the `identity` region names the scene `script`, as the reference
does. `zui_test_card.script.Run` hands out one action a frame as a
`Delivery`, positions in the card's layout units, and a target's
`Config.ScriptDriver` turns each into its host's own events, after its
`begin` has stopped the host taking the display server's input:

| Host | How the script reaches it |
|---|---|
| the terminal | the bytes a terminal sends (SGR mouse reports, Tab, Enter, Escape, text) fed to the host's `InputDecoder`; `--dump --script` feeds them to a decoder of its own with no terminal |
| `zui_host` on Linux | the compositor's or the X server's events handed to the handlers its listeners call (`onPointerEnter`, `onPointerButton`, `onKey` with the evdev code its keymap puts each key at), so it decodes them as it decodes theirs; no virtual pointer or keyboard is asked of the compositor |
| `zui_host` on Windows | not yet: it says so and the run ends without failing |

The headless test runs the script on renderers that draw every optional
command and none, in pixels and in cells, and runs it again with
`Card.button_ignores_press`, a button whose press never reaches it,
which must fail at step 2, "press the button".

## Snapshots

`apps/test_card/snapshots/` holds each scene's frame as text,
`<scene>.<placement>.txt`: `rest.pixels.txt` drawn on the pixel grid and
`rest.cells.txt` in cells of 8×16, each on a renderer that draws every
optional command and nothing else, in `zui_truetype`'s text. Each is
`zui_testing.writeFrameSnapshot`'s: four lines of what drew it, its
viewport, its placement, the fonts' fingerprint and, on the pixel grid,
the count and hash of the glyphs it rasterizes into an atlas as a
renderer does, so a change of font or of the rasterizer changes one
line; then one line per command, every length to 1/64 unit, the card's
regions and the elements its scenes reach named by id:

```text
viewport 640x384, 1 pixels a unit
placement pixel_grid
fonts 447af3491f9ac649
glyphs 132, coverage 108984145008d56c
rectangle id=card x=0 y=0 w=640 h=384 color=#f5f8fe
clip_begin id=card x=0 y=0 w=640 h=384
rectangle id=identity x=0 y=0 w=640 h=32 color=#24272a
```

The headless test holds every scene from a card of its own and compares
its snapshot with the approved one exactly. A difference fails it with
the first lines that differ, each named by the region whose rectangle
holds its command, and how many differ in all:

```text
zui_testing: the snapshot differs from line 121, in the `geometry` region:
  expected: rectangle id=geometry x=0 y=304 w=320 h=80 color=#f5f8fe
  actual:   rectangle id=geometry x=0 y=305 w=320 h=80 color=#f5f8fe
...
18 of its lines differ
in snapshots/rest.pixels.txt; `zig build approve` writes every snapshot again
```

When a change to the card, to layout or to the fonts is meant,
`zig build approve` writes every snapshot again as the tests now draw
them, and `git diff snapshots/` shows what changed for review. A new
scene fails to compile the tests until it has been approved.

Beside them, `<scene>.terminal.txt` holds what the terminal draws of
each scene at 80×24 cells: its glyphs, a row a line, then each row's
backgrounds and the foregrounds of its glyphs as runs of columns. The
terminal's `zig build test-card -- --dump --check`, run from
[renderers/terminal/](../../renderers/terminal/README.md#development),
draws each scene from a card of its own once it settles and compares its
cells with these exactly, naming each cell that differs, its column, row
and region, with the glyph and colors approved and drawn;
`zig build test-card -- --dump --approve` there writes them again. The
target reads and writes them at run time, in the directory its build
step passes, so a missing or stale one fails the check rather than the
build.

A renderer's pixels are compared with the reference's rather than
approved for each rasterizer. `zig build test-card -- --check` in
[hosts/native/](../../hosts/native/README.md) holds every scene until it
settles, reads its frame back from an offscreen surface of the GPU
renderer at each scale of `zui_testing.reference_scales` (1, 1.25, 1.5
and 2) and from the window at its own scale, has the CPU reference draw
the same frame, and compares each pixel within the tolerance of the kind
of primitive that drew it, `zui_testing.reference_tolerances`; a pixel
the reference left to the background must match exactly. At a scale of 1
it compares with `<scene>.reference.png` as well. The CPU renderer's
`zig build conformance` runs the same comparison. With
`ZUI_TEST_CARD_FAILURES` set to a directory, a scene that differs writes
`<scene>-<scale>.drawn.png`, the reference's or approved image beside it
and their `-diff.png` there; every differing region is printed with the
card's region, its kind, its pixel count, its largest difference and its
bounds, and the process exits with an error.

And `<scene>.reference.png` is each scene's approved image: the scene
held until it settles and drawn by the CPU reference
(`zui_draw.CpuRenderer`,
[draw/](../../draw/README.md#the-cpu-reference)) at 640×384 and a scale
of 1, cleared to the card's background, as an 8-bit RGBA PNG. The
reference's pixels are the same on every machine, so `draw/`'s tests
compare each scene with its image exactly, pixel for pixel, on x86-64 in
every optimize mode, 32-bit x86, ARM64 and `wasm32`, naming the pixels
that differ and the first of them. Every other drawing of the card is
compared with these. The card never names `draw/`, so the comparison and
its step live there: `zig build approve`, run from `draw/`, writes each
scene whose pixels changed and leaves the rest untouched.

The approved files can also be approved by looking at them, as
[the review](#the-review) does.

In a browser, the checks of
[hosts/web/](../../hosts/web/README.md#development) store nothing.
`test-draw` draws each scene, held until it settles, on a page's canvas
through `zui_webgl.Renderer` and compares it with the CPU reference's
drawing within `zui_testing.reference_tolerances`, naming a failing
pixel by the region that holds it, from its rectangle in the frame and
its `Region.idName`, such as `test_card.controls`. `test-demo` runs the
card in a worker, its scenes in turn, and checks each frame, byte for
byte, against the one the native build lays out.

## The review

`zui_test_card.review` is the screen that approves by looking,
`Screen(Ui)` on a context and `App(.{ .Host, .Renderer, .Text })` as
`zui_app` runs it. It is handed data and imports no renderer, host or
`draw/`: a `SceneDifference` for each scene that differs, with its
pixels that differ by region, the differing lines of its snapshot files,
as `review.differingLines` finds them, and whether the terminal's
snapshot of it will go stale, and, on a renderer with images, a
`Pictures` for each, which the target made through its renderer: the
approved image, the drawn one and the marks over the pixels that differ.
A renderer with no images shows the regions and the lines. With nothing
to review it says so.

| Key | What it does |
|---|---|
| Right, `n` | the next scene |
| Left, `p` | the previous scene |
| `a` | approve the scene on show: the screen asks, and the target writes its files between frames |
| `d` | show or hide the difference, marked in red over both images |
| Up, Down, Page Up, Page Down, Home, End | scroll the snapshots' differing lines, which have the focus when a scene opens; the wheel and the scrollbar do too |
| Escape, `q` | quit |

Every key is a button as well, and Tab moves between them. A line of a
snapshot is shown as `-` when only the approved text has it and `+` when
only the drawn one does, with two unchanged lines about each change and
a gap standing for the rest.

The target is `zig build test-card -- --review` in
[hosts/native/](../../hosts/native/README.md#the-tour-on-a-native-host).
It has the CPU reference draw every scene, in the order the approved
images were drawn in, compares each with the files of `snapshots/`,
which the build step passes and `--snapshots <dir>` replaces, and on
approval writes that scene's `<scene>.reference.png`,
`<scene>.pixels.txt` and `<scene>.cells.txt` and no other file, through
the code `zig build approve` runs. The terminal's `<scene>.terminal.txt`
stays the terminal's own `--dump --approve`, and the review says so
under a scene whose cells snapshot changed. `--frames <count>` quits
after that many frames. After a change to the card that is meant, the
review shows exactly what moved, and approving each scene it lists makes
`--check` and the tests pass again.

## Development

Run from `apps/test_card/`; the tests measure with `zui_truetype`:

| Command | What it does |
|---|---|
| `zig build test` | declare every scene headlessly, in turn and held, on renderers that draw every optional command and none, in pixels and in cells: each region where the card puts it with its content inside it, each scene's hover, press, focus, dialog and scroll, a scene drawn after another the same as the scene held, clean diagnostics, and the text and focus ring meeting their contrast targets with `zui_design.audit`; compare every scene's snapshot with its approved one in `snapshots/`; find the lines that differ between two snapshots, and run the review's screen with no, one and several scenes to review, by keyboard, on the same renderers; run the script on the same renderers, and fail it with a button that ignores its press; run the card through `zui_app`, ignoring the host's input, and see a clean `--frames` run clean; and check the card's compile errors |
| `zig build check` | compile the tests, natively and for `wasm32-freestanding`, and the program `approve` runs |
| `zig build approve` | write every scene's snapshot, in pixels and in cells, into `snapshots/` |

A target runs the card with `zui_test_card.run`. A `--frames <count>`
run logs its frames, overflows and whether every frame's diagnostics
were ok, and fails with `error.TestCardRunNotClean`, so its process
exits with an error, when a frame was not ok or the renderer counted a
layer or glyph atlas overflow; a `--script` run fails first with
`error.ScriptFailed` when a step failed.
