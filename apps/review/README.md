# The appearance review

`zui_review` shows every permutation of an application's components, one
at a time, with its axis values and what `zui_design.audit` found in it,
and keeps what a person says of each: accepted, flagged, or a remark
about a part of it. Each verdict holds the command hash of what the
permutation drew, so when the drawing changes the verdict is stale and
the permutation is asked again: an approved look is a golden for free
(SPEC.md §18.8).

```zig
const App = zui_review.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });

pub fn main(init: std.process.Init) !void {
    try zui_review.run(App, init, .{ .title = "zui review (gpu)", .size = zui_review.window_size });
}
```

is an application `zui_app.run` runs, and `zui_review.run` runs as it
does and fails with `error.ReviewRunNotClean` after a `--frames` run
with a frame that was not clean. It imports no renderer, host or font
system, and compiles for `wasm32-freestanding`; it reads and writes no
file either: a target gives it the verdict file's bytes and takes the
verdicts and the report as it writes them.

## What it reviews

`Config.components` is a slice of component types, `zui_review.typesOf`
of a tuple of them, at `Config.level` (`glance` by default; `sweep`,
`pairs` and `full` are `zui_design.Level`'s others). Without it, the
review shows every component `zui_widgets.previews`,
`zui_widgets_data.previews` and `zui_widgets_views.previews` hold, at
`glance`. A component is a struct with `declare`, and `zuiPreviews` when
it has content to show:

```zig
pub const Badge = struct {
    pub const Content = struct { text: []const u8 };
    pub const zuiPreviews = .{ .short = Content{ .text = "New" }, .long = Content{ .text = "Waiting for review" } };

    pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
        widgets.badge(ui, .of("preview.badge"), content.text, .{});
    }
};

const App = zui_review.App(.{ .Host = Host, .Renderer = Renderer, .Text = zui_truetype.Text, .renderer_name = "gpu", .components = zui_review.typesOf(.{ Badge, AlbumChip }), .design = darkroom });
```

A component without `declare` is a compile error:

```text
zui_review: app.Badge has no `declare`; a reviewed component declares itself through any zui_widgets.Widgets, as fn (widgets: anytype, ui: anytype, content: Preview) void with `zuiPreviews` or fn (widgets: anytype, ui: anytype) void without
```

At `init`, every permutation is **examined**: declared alone on a stage
of 560×400 units, in a context of its own measured in the review's
fonts, its design's icons in the Tabler Icons subset `zui_fonts`
bundles, for a renderer that draws every optional command on the pixel
grid, so its command hash is the same whichever renderer shows it. It is
styled by `Config.design` resolved for its axes, given its axes'
environment with reduced motion, and declared for three frames after
three empty ones, so nothing an earlier permutation left in the context
reaches it. The last frame is hashed with `zui_design.hashCommands` and
audited with `zui_design.audit` against the tokens' page, focus color
and target floor. A permutation's `WidgetState` is shown by
`PermutationSkin`, which styles every part of the component in it.
`App.examine(design)` examines them again, under another design.

## The keys

The window shows the permutation under the cursor on its own stage, in
the permutation's environment and reading direction, beside its
component, its place, its verdict, every axis's value and the audit's
findings; the review's own text stays in the default look, left to
right.

| Key | Does |
|---|---|
| **Y** | accepts the permutation and moves to the next one stale or unanswered |
| **N** | flags it and moves on |
| **R** | starts a remark: type it, drag over the part of the stage it is about, then Enter keeps it and Escape drops it. A remark keeps the verdict's judgement, or flags a permutation that had none |
| **Left**, **Right** | the permutation before or after |
| **\[**, **\]** | chooses the axis before or after: the component, or one of the permutation's axes |
| **Up**, **Down** | along the chosen axis: the previous or next component, or the nearest permutation of this component with the axis's previous or next value |

Keys held with Control, Alt or Super, and every key the review does not
use, reach the stage.

## The verdict file

ZON, a verdict to a line, sorted by key:

```zig
.{
    .verdicts = .{
        .{ .key = "zui_widgets.previews.Button/primary/theme=dark,contrast=high,spacing=compact,text_scale=200%,color_adjustment=off,direction=right_to_left,corners=as_designed,border_width=thin,transparency=translucent,state=idle", .hash = 0x25f1ac53d6f173d1, .judgement = .flagged, .remark = "The label crowds the edge", .region = .{ 20, 16, 160, 48 } },
        .{ .key = "zui_widgets.previews.Button/primary/theme=light,contrast=normal,spacing=comfortable,text_scale=100%,color_adjustment=off,direction=left_to_right,corners=as_designed,border_width=thin,transparency=translucent,state=idle", .hash = 0xcb9420fba1eb1366, .judgement = .accepted },
    },
}
```

The key is `zui_design.PermutationKey`'s; the region is in stage units.
`App.readVerdicts(bytes)` reads one, and `App.writeVerdicts(writer)`
writes them. The review keeps `Config.verdict_capacity` verdicts (2048
by default), each key up to 384 bytes and remark up to 256; a file with
more keeps the first and counts the rest in `Verdicts.dropped`, a longer
key is left out and counted, and a longer remark is cut at a character
and counted. A file that is not a verdict file keeps the verdicts before
the problem and says where it is, its line, column and what was
expected. A verdict whose permutation is no longer reviewed is kept and
written back.

## The report

`App.writeMarkdown` and `App.writeHtml` write the report: for each
component, its counts, then what needs work grouped by the axes that
bring it, each permutation with its image, its verdict and its remark,
and the findings it does not share with its defaults, each naming the
color roles to change or the element to look at:

```markdown
### Under spacing=compact, text_scale=200%

- **plain**: unanswered
  ![plain](images/16e9367223cf8656.png)
  - line 1 cut short, 4 of its 42 shown; the part at element 10, id 0x1946a38181817b42
```

A permutation that is accepted, and whose findings its defaults have
too, is counted but not listed. Each image is
`images/<hash of the key>.png`, `zui_review.imageFileName`; the native
host's target saves them, each drawn by zui's CPU reference from the
permutation's examined frame, which `App.paintEachPermutation` hands to
it.

`zui_review.writeCheck` writes a line for each permutation stale,
unanswered, flagged or failing the audit, with its findings and the
totals, and returns whether the review passes: what a CI step prints
before it fails.

## The workbench

`--workbench <name>` (`Options.workbench_component`) opens the review as
a workbench instead: one component, named by its type name or its last
part (`Button` for `zui_widgets.previews.Button`), its glance
permutations in a grid, each examined as the review examines it and
drawn by `zui_draw`'s CPU reference into an image at the scale the grid
shows it, the same on every machine. A badge on each permutation the
audit finds fault with names its checks. Each time the design file is
saved, every permutation is examined, audited and drawn again, and the
next frame shows the new images and their badges together.

The design file is ZON that sets any field of `zui.design.Design` but
its name, each struct and table in part, over `Config.design`:

```zig
.{
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.17, .hue = 30 } },
    .shapes = .{ .chip = .smooth, .control = .soft },
    .factors = .{ .corner_shape = .round, .corner_radius = .soft },
    .spacing = .{ .steps = .{ .compact = .{ .space = .{ .s = 6 } } } },
    .motion = .{ .press_scale = 0.95 },
    .pins = .{
        .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a2f3a) } },
        .{ .role = "accent", .light = .{ .unchecked = .{ .color = .rgb(0xff00ff), .reason = "the brand's logo" } } },
    },
}
```

Its pins, so a pin is tried while the review runs, are given whole and
replace the design's; a color is `.rgb(0x…)`, `.rgba(0x…)` or its
fields. `zui_review.readDesign(base, &pins, bytes)` reads one through
`std.zig.Tokenizer`, allocating nothing, into a `DesignRead`: the
design, or the problem's line, column and what was expected. The pins,
with their roles' names and reasons, are kept in a
`zui_review.DesignPins`, at most 64 of them and 4096 bytes of names and
reasons, which the design read points into until it is read into again;
the app keeps two, so a file that is not a design file keeps the last
good design, and the workbench shows its problem above the grid.

The module reads no file. A target hands the file's bytes, up to
`max_design_file_bytes`, to `App.loadDesign`, which restyles and wakes
the loop, and asks `App.designCheckDue()` between frames when to look
again: on a host with a file watch (`zuiFileWatch`), the review watches
the design file's directory and says so once after each change to it; on
one without, every frame, which the workbench asks for every 10 ms
(`design_poll_interval_ns`). On a renderer with images, the target makes
an image of each permutation's texels, `Bench.imageTexels(slot)` at
`Bench.grid.image_size`, gives it to `App.setImage`, and redraws it
whenever `Bench.restyle_count` moves.

The native host's target restyles within 16 ms of a save in Debug and 5
ms in ReleaseFast on Linux, with a component of 19 permutations,
measured by `--measure-restyle`.

## Targets

Its flags, which `zui_review.Options.parse` reads:

| Flag | What it does |
|---|---|
| `--frames <count>` | quit after this many frames, printing the frames drawn, the renderer's overflows where it counts them, and whether every frame and every examination had clean diagnostics; a target that runs the review with `zui_review.run` then fails with `error.ReviewRunNotClean`, so its process exits with an error, when a frame was not ok, an examination was not ok or the renderer counted a layer or glyph atlas overflow |
| `--hidden` | for the target: keep the window hidden |
| `--screenshot <path>` | for the target: save the window once the review settles, then quit |
| `--verdicts <path>` | for the target: read the verdicts from this file, if it exists, and write them back each time they change |
| `--report <dir>` | for the target: write `review.md` and `review.html` into this directory as the review ends |
| `--images <dir>` | for the target: save an image of each permutation, drawn by the CPU reference, into this directory, then quit |
| `--workbench <name>` | show the workbench of the component of that name |
| `--design <path>` | for the target: the workbench's design file, read at the start and each time it is saved |
| `--measure-restyle <count>` | for the target: save the design file `<count>` times, each restyling every permutation, then print how soon after each save a frame showed it, and quit |

| Target | Run from |
|---|---|
| a native window, drawn by the GPU renderer, with the verdict file, the report and the images, and the workbench with its design file | [hosts/native/](../../hosts/native/README.md#development), `zig build review` |
| the web host, in a browser; a page keeps no file, so its verdicts last while it is open | [hosts/web/](../../hosts/web/README.md#development), `zig build review` |

## Development

Run from `apps/review/`; the tests measure with `zui_truetype`:

| Command | What it does |
|---|---|
| `zig build test` | run a scripted session through the review's own loop on a renderer that draws nothing: accept, flag and remark on a region of the stage, check the arrows and brackets, write the verdicts and read them back, change a chip's corners and find stale exactly the chip's permutations, whose hashes moved; compare the verdict file and the report, in Markdown and HTML, with `snapshots/`; run `check-verdicts` on a review not yet done, which must fail; open the workbench through a host whose file watch the test publishes into, save a design that restyles every permutation and one that fails the audit, and find the badges on exactly the failing permutations in the next frame, and a malformed file named by its line and column, keeping the last good design's pins; read design files and their pins; examine every `zui_widgets`, `zui_widgets_data` and `zui_widgets_views` permutation at `glance` in zui's default and each design of `zui_themes`, at each border width, finding nothing in the audit; and check the compile errors |
| `zig build check` | compile the tests and the tools natively, and the tests for `wasm32-freestanding` |
| `zig build approve` | write the scripted session's verdict file and report into `snapshots/` again |
| `zig build check-verdicts -- <file> [--report <dir>]` | examine every `zui_widgets`, `zui_widgets_data` and `zui_widgets_views` permutation at `glance` against a verdict file, print each one stale, unanswered, flagged or failing the audit, and fail when there is one; with `--report`, write the report there too |

`tools/check_verdicts.zig` is the step an application copies for its own
CI, naming its components and its design in place of zui's.

## Limits

- A permutation's widget state styles every part of the component, so
  what a widget draws only while it is focused or hovered, such as a
  focus ring, is not drawn.
- The review in a browser keeps its verdicts while the page is open.
- `zui_review` holds the verdict file and the report, not `zui_design`.
- The workbench shows one component at a time, at glance, in the
  window's size when it opened; the web host's review does not offer it,
  since a page keeps no design file.
- The workbench on a host without a file watch draws a frame every 10 ms
  to look at the design file.
