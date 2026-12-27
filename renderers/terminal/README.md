# The terminal renderer

`zui_terminal` decodes keys, mouse reports, focus reports and bracketed
pastes into the events of zui's frame records, measures text in cells
through zui's text contract, and paints zui's frames as 24-bit-color
cells, as a renderer; `zui_terminal.Host` is a host on the terminal the
process runs in, so `zui_app` runs an application there. It declares
cell placement (`Renderer.glyph_placement`), so its `Text`, or any font
system laid out for it, measures every glyph one cell wide, as it is
drawn. It needs no library besides zui, and a terminal with VT
sequences, 24-bit color and SGR mouse reports: Windows Terminal, the
Windows 10+ console, or any xterm-compatible terminal on Linux and
macOS.

```zig
// build.zig, with `zui` the dependency from the main README
const zui_terminal = zui.builder.dependency("zui_terminal", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("zui_terminal", zui_terminal.module("zui_terminal"));
```

```zig
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_terminal = @import("zui_terminal");
const Ui = zui.Context(zui_terminal.config(.{}));

pub const panic = zui_terminal.panic; // puts the terminal back before a panic's message

const App = struct {
    pub const Host = zui_terminal.Host;
    pub const Renderer = zui_terminal.Renderer;
    pub const Text = zui_terminal.Text;

    pub fn zuiDeclare(app: *App, ui: *Ui) void {
        // ... declare your UI ...
    }
};

pub fn main(init: std.process.Init) !void {
    try zui_app.run(App, init, .{}); // until Ctrl+C
}
```

The host enters raw mode on the alternate screen, decodes what the
terminal sends into each record, and hands the renderer, in each
`.terminal` surface, whose `pixel_size` is the grid in cells, and its
writer on stdout. The renderer keeps the screen, which `init` sizes to
the first surface, from the allocator in the `zui.RendererSetup` it is
started with. A line written to stdout or stderr meanwhile stays among
the cells until they change, so its targets pass `zui_app` a `notify`
that leaves out the `.started` report. The same parts make a loop of
your own:

```zig
var terminal = try zui_terminal.Terminal.enter(io);
defer terminal.leave();
var text: zui_terminal.Text = .{};
var ui = try Ui.init(gpa, io, &text);
var renderer: zui_terminal.Renderer = .{ .gpa = gpa, .background = background };
defer renderer.deinit();
var decoder: zui_terminal.InputDecoder = .{};

var running = true;
while (running) {
    const events = decoder.take();
    for (events) |event| if (event == .lifecycle and event.lifecycle == .terminate_requested) {
        running = false; // Ctrl+C; finish this frame first
    };
    const surface = terminal.surface(stdout); // .terminal: the grid in cells and the writer
    ui.beginFrame(&.{ .params = .{ .now = terminal.now(), .viewport = viewportFor(surface), .scale = zui_terminal.scale }, .events = events });
    // ... declare your UI ...
    const frame = ui.endFrame();
    try renderer.zuiSubmit(surface, frame); // paints the cells and writes what changed
    ui.release(frame);
    if (running) terminal.wait(ui.nextFrame());
    decoder.feed(terminal.readAvailable(&read_buffer), terminal.now());
}
```

`zui_terminal.config(...)` builds the `Config` from `Renderer`'s
declarations: it declares no optional commands and no payload types, so
its `switch` over the commands names only the five base commands. To
paint into a `CellBuffer` of your own, call `zui_terminal.render`
instead, with the frame's `zui_terminal.cellsPerUnit(frame.params)`.

`terminal.wait`, and the host's `zuiWait`, sleep as `nextFrame` says:
not at all, until a requested instant, or until input, a resize or a
wake, so an idle UI uses no CPU. `terminal.waker()`, and the host's
`zuiWaker`, is a `zui.Waker` for sources' producers: on Windows it
writes a console input record, elsewhere it writes to a pipe, and either
way a wake that arrives before the wait still ends it. On Linux and
macOS a resize's SIGWINCH writes to the same pipe, so it ends the wait
at once and the next frame is drawn at the new size; an idle wait never
wakes on its own.

The host keeps a frame clock (`zuiFrameClock`, `zuiPresenting`) at a
fixed 60 Hz, since a terminal reports no vblank: ticks fall every
sixtieth of a second from `init`, each record's `predicted` is the next
tick after it was polled, and `zuiWait(.next_display_frame)` ends at
that tick, or earlier at input, a resize or a wake. `zuiPresenting`
names the frame the next flush of the host's output writer shows, and
`shown` is the instant that flush finished. Each frame is written inside
synchronized output (`CSI ? 2026 h` to `CSI ? 2026 l`), so a terminal
that supports it shows the whole frame at once and one that does not
ignores the mode. A resize appends one `.redraw` to the next record
(SIGWINCH on Linux and macOS, the console's buffer-size record on
Windows); the terminal's focus reports stay environment changes.
`Terminal.wait` alone, with no clock, returns at once for
`.next_display_frame`. `Terminal.attach` and `Host.initOn` serve a host
on pipes or a pseudo-terminal of the program's own, as the pacing checks
of `src/conformance.zig` drive it; they are not available on Windows. An
application with nothing animating asks for `.on_event`, and the wait
polls with no timeout: no tick wakes it.

Layout stays in pixel-like units: a cell is 8×16 units, so a UI written
for a pixel renderer still lays out sensibly. The cell has one source,
`zui_terminal.scale`, `.{ 1.0 / 8.0, 1.0 / 16.0 }`: the host declares it
as its records' scale, the device step zui snaps to, as it snaps to a
display's pixels. Every edge of a frame drawn at that scale lies on a
cell's, so the renderer paints whole cells, reading cells per unit from
the frame's scale and zoom, with no mapping of its own; a one-unit
divider or a thin scrollbar is one cell, never none. At a zoom, the
host's viewport and the pointer shrink by it, over the same cells.
`Renderer.glyph_placement` and `Text` lay text out in cells of
`zui_terminal.units_per_cell`.

| zui | terminal |
|---|---|
| `rectangle` | cell backgrounds; translucent colors blend over what is below |
| `border` | box drawing (`┌─┐`, or `╭─╮` with a corner radius, of any corner shape, since zui draws the others round here); `[` `]` on a one-row box |
| `text` decoration | the underline attribute (SGR 4, ended by 24), in a color of its own (`58:2::r:g:b`, ended by 59) where the decoration has one, and the strike attribute (SGR 9, ended by 29), always in the text's color, since a terminal has no color for it; a decoration's thickness is not used, and a decoration whose color is transparent is not drawn |
| `text` | one glyph per code point, one line per command, in the cell where `zui_glyphs`' cell placement puts it; letter spacing moves each glyph to the nearest cell; C0, DEL and C1 control characters are painted as spaces, so none reaches the terminal |
| `clip_begin` / `clip_end` | a stack of cell rectangles |
| pointer | SGR mouse reports as `pointer_move`, `pointer_down` and `pointer_up`, in the order they arrived, with the Shift, Alt and Control the report names as `modifiers` and every button held after the event as `buttons`; buttons 8 to 11 are `back`, `forward` and two numbered buttons; a move that names no button, as a terminal sends once a button is let go outside the window, ends every press |
| wheel | SGR wheel reports (buttons 4 to 7) as one step of `.steps` each, `device = .wheel`, with the modifiers held, in four directions, so `Environment.wheel_scroll` decides how far a notch scrolls |
| keys | navigation, function and editing keys, F1 to F15 and F17 to F20 where a terminal's sequence names them, and `menu`, which takes xterm's `CSI 29~` that rxvt calls F16; letters and digits also as keys, so Ctrl+S and Alt+S are chords; every Ctrl+letter, Ctrl+C and Ctrl+Q among them, reaches the application; Shift, Alt, Control and Super (bit 8 of xterm's modifier parameter) on the sequences that carry them |
| keypad | the keypad in application mode (`ESC O p` to `ESC O y`, `j` to `o`, `X` and `M`) as `numpad_*` keys, each also typing its character as text, as the keypad does in numeric mode, except Enter; the host does not turn application mode on |
| text input | none is reported: a terminal composes by itself and sends only the text it commits. The renderer moves the terminal's cursor, which stays hidden, to the cell of the focused field's caret after each frame's cells, since terminals put an input method's window at the cursor |
| Ctrl+C | the key, then a `.terminate_requested` lifecycle event; the host ends the run after the record that carries it |
| paste | bracketed paste (`CSI 200~` … `CSI 201~`) as one text event, held until the paste ends, its line breaks as `\n` and its keys and sequences as text; what does not fit `InputDecoder.text_capacity` is dropped from the first code point that does not, and counted in the record's `dropped_text_bytes` |
| focus | focus reports (`CSI I` / `CSI O`) as the environment's `window_focused` |
| the user's settings | none: a terminal tells no UI font, clock, first weekday, double click, drag threshold, long press, caret blink, wheel lines, key repeat or scroll bar setting, so each stays at its default |

What a terminal cannot do:

- **One row a line.** Every line of text takes one row, whatever
  `line_height` its style declares; space between lines is a gap or a
  padding.
- **One font, one size.** `Text.zuiMeasure` ignores both: every code
  point is one cell, plus the letter spacing after it, and an invalid
  byte one cell of U+FFFD. Wide characters (CJK, most emoji) take two
  cells on screen but are measured as one.
- **No icon font.** An icon is a private-use code point of an icon font,
  which a terminal cannot be told to draw, so the cell holds a small
  square, ▪, in the icon's color.
- **Borders never overwrite glyphs.** zui draws borders after their
  children, so a border cell that already holds text keeps it.
  `zui_terminal.countTextLinesOnRules(frame)` counts the lines of text
  that share a row with a border or a divider around them. A box two
  rows tall with a line in each has no other row, and is not counted.
- **No cursor shapes.** The frame's cursor request is not applied.
- **No composition, text edits or physical keys.** An input method
  composes inside the terminal and hands over its text when it commits;
  the surrounding text and purpose of a field's session go nowhere, so a
  terminal sends no `composition` or `text_edit`; a Unix terminal names
  no physical key, so every key's `physical` is `unidentified`; and a
  terminal reports no lock state, no key releases, no touch, pen,
  gamepad or gesture, and no sleep, background or memory report: its one
  lifecycle event is Ctrl+C's `terminate_requested`. The console on
  Windows hands its key records over as the UTF-16 units of the same
  sequences, so it reports no scan code, AltGr or lock either.

Only Ctrl+C ends the host's run. `HostWith(.{ .closing_chords = ... })`
is a host that also ends it after any of those chords, which still reach
the application first; the targets close on Ctrl+Q that way:

```zig
pub const Host = zui_terminal.HostWith(.{ .closing_chords = &.{.{ .key = .q, .modifiers = .{ .control = true } }} });
```

## Leaving the terminal as it was found

`Terminal.enter`, which the host calls in `init`, saves the terminal's
modes; `Terminal.leave` puts them back, leaves the alternate screen and
turns mouse reports, focus reports and bracketed paste off. So does
`zui_terminal.restoreTerminal()`, at most once an `enter`, from wherever
the process is ending:

- **Signals.** On Linux and macOS, SIGTERM, SIGHUP, SIGINT and SIGQUIT
  restore the terminal from their handler, which only writes the leave
  sequence and sets the saved modes back, then end the process as the
  signal would have. A signal the application already handles or ignores
  is left alone; when that is SIGWINCH, a resize is seen at the next
  input or wake. Raw mode turns Ctrl+C into a key, so SIGINT comes only
  from `kill`.
- **The console closing.** On Windows, a console control handler
  restores the console's modes and code page before the system ends the
  process.
- **A panic.** Zig takes the panic handler from the program's root
  source file, which a library cannot declare, so the program does:
  `pub const panic = zui_terminal.panic;` beside its `main`, as the
  targets do. It restores the terminal, then panics as
  `std.debug.defaultPanic` does, so the message and the trace land on
  the main screen. A program with a panic handler of its own calls
  `zui_terminal.restoreTerminal()` first.

One terminal is entered at a time: `enter` returns
`error.TerminalAlreadyEntered` until the last one has left. A `SIGKILL`
cannot be caught; `reset` or `stty sane` then puts the terminal back.

Its targets name the terminal's host and renderer and
`zui_truetype.Text`, laid out one glyph per cell: `zig build tour` runs
the whole [tour](../../apps/tour/README.md), less the screens whose
commands a terminal does not draw (Transforms and Materials), which
`zui_tour` leaves out as it does on any renderer, and
`zig build test-card` the [test card](../../apps/test_card/README.md),
whose 640×384 units are 80×24 cells. `--dump` draws either into cells
without a terminal and prints the glyphs: the tour's a screen at 180×56
cells (`--screen <name>`, in a design with `--design <name>`), or every
screen it is offered in every design (`--every-screen`), failing when
one cuts text short; the test card's every scene once, in turn
(`--frames 7`), or one scene once it settles (`--scene <name>`), ending
with whether every frame's diagnostics were clean. `--frames <count>`
ends a run after that many frames, through `Host.close`.

The test card's `--dump --check` draws every scene, or the one `--scene`
names, from a card of its own once it settles, and compares its cells
with its approved snapshot in the card's `snapshots/`,
`<scene>.terminal.txt`, exactly, and `--dump --approve` writes them
there again. The build step names that directory in `--snapshots <dir>`
when either is given; the installed program is given it the same way. A
snapshot is `writeSnapshot`'s text: the glyphs framed in `|`, a row a
line, then each row's backgrounds and the foregrounds of its glyphs as
runs of columns, both ends included. A blank cell's foreground is not
drawn, so it is not kept. Where any cell is underlined or struck, a
`decorations` section follows with a line for each row that has one, its
runs `underline`, `underline:#3b82f6` for a color of its own, or
`strike`:

```text
cells 80x24
glyphs
| zui test card   scene: rest   renderer: terminal   host: none (--dump)         |
...
backgrounds
00 0-79 #24272a
...
foregrounds
00 1-70 #f2f5fb
...
```

A difference fails the check with each differing cell, up to 20 a scene,
named by the region whose rectangle holds its center, and how many
differ:

```text
rest: 2 cells differ from rest.terminal.txt:
  column 41, row 5, in `swatches`: expected ' ' on #777777, actual ' ' on #777778
  column 42, row 5, in `swatches`: expected ' ' on #777777, actual ' ' on #777778
...
error: 7 of 7 scenes differ from their snapshots in .../apps/test_card/snapshots; zig build test-card -- --dump --approve writes them again
```

`readSnapshot` reads a snapshot back into a `CellBuffer` of its size,
`cellsLookAlike` compares two cells as a terminal shows them, and
`writeSnapshotDifferences` writes the cells that differ between two
buffers with their `SnapshotRegion`s, so a check of one frame of your
own, or of one scene, as `matchesApprovedSnapshot` in
`examples/test_card.zig` does, compares the same way.

## Development

Run from `renderers/terminal/`; the targets lay `zui_truetype`'s fonts
out one glyph per cell:

| Command | What it does |
|---|---|
| `zig build test` | run its unit tests and zui's renderer suite against it |
| `zig build conformance` | run zui's renderer suite alone |
| `zig build check` | compile the renderer and the targets without producing output |
| `zig build tour` | run the tour in this terminal, every screen whose commands a terminal draws; Ctrl+C or Ctrl+Q quits, and `-- --frames <count>` quits after that many frames |
| `zig build tour -- --dump --screen harbor` | render a screen offscreen at 180×56 and print its glyphs; `--design <name>` shows it in one of `zui_themes`' designs, and `--locale <tag>` in one of the tour's languages, `en`, `en-XA` or `ar-XB` |
| `zig build tour -- --dump --every-screen` | print every screen a terminal is offered, in every design, the same way, failing when one cuts a line of text short at the side of its clip (a line in an element that scrolls sideways is scrolled, not cut short) or draws one over a border or a divider around it; `--locale <tag>` does so in that language |
| `zig build test-card` | run the test card in this terminal, at rest; `-- --scene <name>` holds one scene |
| `zig build test-card -- --dump --frames 7` | print every scene of the test card once, in turn, at 80×24, and whether every frame's diagnostics were clean (`diagnostics ok: true`) |
| `zig build test-card -- --dump --check` | compare every scene's cells, each drawn from a card of its own once it settles, with `apps/test_card/snapshots/<scene>.terminal.txt`, failing with the cells that differ and their region; `--scene <name>` checks one |
| `zig build smoke` | print every screen of the tour a terminal is offered, failing on text cut short or drawn over a border or a divider, compare the test card's cells with its snapshots, and run its script; it fails by its exit code, and keeps each run's standard output, so a failing snapshot shows its summary and how to reproduce it but not the cells that differ, which `zig build test-card -- --dump --check` prints |
| `zig build test-card -- --dump --approve` | write every scene's cells into `apps/test_card/snapshots/<scene>.terminal.txt` |
| `zig build test-card -- --dump --script` | run the test card's [script](../../apps/test_card/README.md#the-script) with no terminal, each input the bytes a terminal sends (SGR mouse reports, Tab, Enter, Escape, typed text) fed through an `InputDecoder`, checking each step's values, focus and scene, then print the last frame's glyphs; it exits with an error naming the first step that fails |
| `zig build test-card -- --script` | the same in this terminal, the bytes fed to the host's own decoder before each poll; the outcome is printed once the terminal is given back |

Without `--dump`, the targets take over the terminal they run in; to run
one outside a terminal of its own, run it under `script` and `timeout`,
with `--frames`.
