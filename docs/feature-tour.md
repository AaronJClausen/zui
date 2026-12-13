AaronJClausen/zui · **main** @ 075fbbd · Zig 0.16

# zui Feature Tour

Everything a zui consumer can build with today, one feature at a time,
each shown in the code you would write. The examples follow one running
application: **Darkroom**, a photo library with albums, a thumbnail
grid, a viewer and a settings panel.

- **7** modules beside core
- **3** renderers + 1 native host
- **0** allocations after init
- 4,096 boxes: ~57 µs declare, ~109 µs layout, at 3.7 GHz

> **How to read the snippets.** Every zui name and signature is checked
> against the source at this commit. Application names (`App`, `Photo`,
> `Fonts`, `decodeThumbnail` and so on) are made up for the example, and
> the snippets were not compiled as a whole program.

<a id="core"></a>

## 01. Declaring UI

The core: a context sized at compile time, elements declared as nested
calls each frame, layout, text, and a flat list of render commands out.

<a id="context"></a>

### Configuring a context · *shipped*

A `zui.Context` is a type built from a `Config`. Everything that varies
between applications goes in the `Config`: the text contract, the
payload types the renderer understands, the sources, and every limit.
All memory is reserved in `init`, and nothing allocates after it.

Payload types that stay `void` remove their API. If `ImageHandle` is
`void`, then `ui.image` doesn't exist and the render command union has
no `image` variant. `initBuffer` runs the same context in memory you
provide, with no allocator.

- `zui.Context(config)`
- `Config.limits`
- `Ui.init`
- `Ui.initBuffer`
- `frames_in_flight`

`src/main.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const Fonts = @import("fonts.zig").Fonts;
const Texture = @import("gpu.zig").Texture;
const AppSources = @import("sources.zig").AppSources;

pub const Ui = zui.Context(.{
    .Text = Fonts,
    .Sources = AppSources,
    .ImageHandle = Texture,
    .FontId = Fonts.Face,
    .limits = .{
        .max_elements = 8192,
        .max_render_commands = 16384,
        .max_text_bytes = 128 * 1024,
        .state_slots = 2048,
    },
    .frames_in_flight = 2,
});

pub fn main(init: std.process.Init) !void {
    var fonts: Fonts = try .load(init.gpa, init.io, "assets/fonts");
    defer fonts.deinit(init.gpa);

    var ui: Ui = try .init(init.gpa, init.io, &fonts);
    defer ui.deinit(init.gpa);

    try runLoop(&ui);
}
```

Limits are validated at compile time. For example, `state_slots` must be
a power of two, and the message says so (see
[compile errors](#compile-errors)).

<a id="elements"></a>

### Elements, layout and decoration · *shipped*

Each frame you declare a tree. `open` and `close` bracket a container,
`box` is a leaf, and `text` is a leaf with content. An element is a
struct literal: `layout` sets direction, sizing, padding, gap and
alignment, and `decoration` sets background, border and corner radius. A
border's `between_children` draws a divider between each two children,
centered in the gap, over the children and under the border; with no
`widths` it draws the dividers alone. A border's `offset` draws it that
far outside the element, as a focus ring, taking no space. Because
`defer ui.close()` keeps the tree balanced, a helper function reads like
markup.

`src/ui/shell.zig`

```zig
const zui = @import("zui");
const Ui = @import("../main.zig").Ui;
const App = @import("../app.zig").App;

pub fn declareShell(app: *App, ui: *Ui) void {
    ui.open(.{
        .id = .of("window"),
        .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
        .decoration = .{ .background = .rgb(0x15161b) },
    });
    defer ui.close();

    toolbar(app, ui);

    ui.open(.{ .layout = .{ .sizing = .grow_both } });
    defer ui.close();
    albumSidebar(app, ui);
    photoGrid(app, ui);
}

fn toolbar(app: *App, ui: *Ui) void {
    ui.open(.{
        .id = .of("toolbar"),
        .layout = .{
            .direction = .left_to_right,
            .sizing = .{ .width = .grow, .height = .fixed(44) },
            .padding = .symmetric(12, 6),
            .child_gap = 8,
            .child_alignment = .{ .y = .center },
        },
        .decoration = .{
            .background = .rgb(0x202028),
            .border = .{ .color = .rgb(0x2c2c38), .widths = .{ .bottom = 1 } },
        },
    });
    defer ui.close();

    ui.text("Darkroom", .{ .size = 15, .color = .white });
    ui.text(app.currentAlbum().name, .{ .size = 13, .color = .rgb(0x9a9aae) });
    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
    importButton(app, ui);
}

fn settingsList(app: *App, ui: *Ui) void {
    ui.open(.{
        .id = .of("settings"),
        .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = 9 },
        .decoration = .{ .border = .{ .color = .rgb(0x2c2c38), .between_children = 1 } },
    });
    defer ui.close();
    for (app.settings.items) |setting| settingRow(ui, setting);
}
```

Elements without an `id` get an internal one. Give an element an id when
you want to query it, keep state on it, scroll it, or focus it.

<a id="sizing"></a>

### Sizing rules · *shipped*

Each axis takes one `Sizing` rule, with optional `min` and `max`. The
grow basis landed in `06-text-and-layout:07-grow-basis`: `grow` starts
from the content and adds a share of the free space, and `grow_equal`
shares the whole width, so columns come out equal whatever they hold.

| Rule | Behaves like | Use it for |
|---|---|---|
| `.fit` | shrink-wrap | buttons, labels, the default |
| `.fixed(44)` | a fixed length | toolbars, icons, thumbnails |
| `.percent(0.3)` | a share of the parent | split panes |
| `.grow` | CSS `flex: auto` | spacers, a content area |
| `.grow_equal` | CSS `flex: 1` | equal columns |
| `.growWeighted(3)` | `flex-grow: 3` | uneven splits |
| `.fitBetween(180, 320)` | fit, clamped | a sidebar that respects its content |
| `.aspectRatio(16.0 / 9.0)` | CSS `aspect-ratio`, on the height | a video frame at whatever width it gets |

`src/ui/library.zig`

```zig
fn albumSidebar(app: *App, ui: *Ui) void {
    ui.open(.{
        .id = .of("albums"),
        .layout = .{
            .direction = .top_to_bottom,
            .sizing = .{ .width = .fitBetween(180, 320), .height = .grow },
            .padding = .all(8),
            .child_gap = 2,
        },
    });
    defer ui.close();
    for (app.albums.items, 0..) |album, index| albumRow(app, ui, album, index);
}

fn photoInfoColumns(ui: *Ui, photo: *const Photo) void {
    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16 } });
    defer ui.close();

    const columns = [_][]const u8{ photo.camera, photo.lens, photo.exposure };
    for (columns, 0..) |value, column| {
        ui.open(.{ .id = .indexed("info_column", column), .layout = .{ .sizing = .{ .width = .grow_equal } } });
        ui.text(value, .{ .size = 13 });
        ui.close();
    }
}
```

<a id="right-to-left"></a>

### Right-to-left layout · *shipped*

When the host reports a right-to-left language, the whole layout
mirrors: rows flow from the right, `.start` alignment is the right edge,
a padding's `left` is its start side and lands on the right, floating
anchors and offsets flip, text lines align to the right, and a
horizontal scroller starts at its right edge. You write the layout once,
in logical terms. `.mirrored = .yes` or `.no` sets a subtree either way
whatever its parent, and `direction = .right_to_left` reverses one row
alone, as CSS `row-reverse` does. Positions in the frame are physical,
so hit testing and `rectOf` need nothing. Borders stay physical too.

`src/ui/compose.zig`

```zig
fn composeHeader(app: *App, ui: *Ui) void {
    ui.open(.{ .layout = .{
        .sizing = .{ .width = .grow, .height = .fixed(40) },
        .padding = .{ .left = 12, .right = 4 },
        .child_gap = 8,
        .child_alignment = .{ .y = .center },
    } });
    defer ui.close();
    ui.text(app.strings.to, .{ .size = 13 });

    ui.open(.{ .layout = .{ .mirrored = .no } });
    ui.text(app.draft.recipient_phone, .{ .size = 13 });
    ui.close();

    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
    sendButton(app, ui);
}
```

In Arabic or Hebrew the label sits on the right, 12 units in, the send
button on the left, and the phone number still reads left to right.

<a id="wrap"></a>

### Wrapping rows · *shipped*

With `.features = .{ .flex_wrap = true }`, calling `ui.wrapChildren()`
right after a row's `open` moves each child that would overflow the row
onto a new line, as CSS `flex-wrap` does. Each line grows and shrinks
its own children, so a `.grow` chip fills the rest of its line, and a
child wider than the row gets a line to itself and shrinks to fit. A
line is as tall as its tallest child, lines are `child_gap` apart, and
`child_alignment.y` places the lines as a group and each child within
its line. The row's fit width is one line, but it narrows to its widest
child, and its height follows its lines, so it scrolls like any other
content. Dividers go between the children of a line and between lines.
Breakpoints need nothing more: branch on `ui.viewport()` or `rectOf` in
your own code. Without the feature, `wrapChildren` fails to compile, and
none of this is in your binary.

`src/ui/tags.zig`

```zig
fn tagBar(app: *App, ui: *Ui) void {
    ui.open(.{ .layout = .{
        .sizing = .{ .width = .grow },
        .padding = .all(8),
        .child_gap = 6,
    } });
    defer ui.close();
    ui.wrapChildren();
    for (app.tags, 0..) |tag, index| tagChip(ui, .indexed("tag", @intCast(index)), tag);
}
```

In a wide window the tags sit on one line; narrow it and they flow onto
as many lines as they need, each line starting at the left edge (the
right, in Arabic).

<a id="static-styles"></a>

### Static styles · *shipped*

`zui.static` builds a `Style` at comptime and stores it in read-only
memory. Elements reference it instead of copying it, so it costs one
pointer per element. A `layout` or `decoration` set beside `style`
replaces the style's. This is what brought 4,096 styled boxes down to
about 28 µs to declare.

`src/ui/styles.zig`

```zig
const zui = @import("zui");

pub const card = zui.static(zui.Style{
    .layout = .{ .direction = .top_to_bottom, .padding = .all(10), .child_gap = 6 },
    .decoration = .{ .background = .rgb(0x23232d), .corner_radius = .all(8) },
});

pub const selected_card = zui.static(zui.Style{
    .layout = .{ .direction = .top_to_bottom, .padding = .all(10), .child_gap = 6 },
    .decoration = .{
        .background = .rgb(0x2b3350),
        .border = .{ .color = .rgb(0x5b8cff), .widths = .all(2) },
        .corner_radius = .all(8),
    },
});

fn photoCard(app: *App, ui: *Ui, photo: *const Photo, index: usize) void {
    const id: zui.Id = .indexed("photo", index);
    ui.open(.{
        .id = id,
        .interactive = true,
        .style = if (app.selection.contains(index)) selected_card else card,
    });
    defer ui.close();
    thumbnail(app, ui, photo);
    ui.text(photo.file_name, .{ .size = 12, .wrap = .none });
}
```

<a id="effects"></a>

### Gradients, shadows, glow and backdrop blur · *shipped*

`effects` points at a `zui.Effects`: a linear `gradient`, interpolated
in OKLab, and a `shadow`, which with no offset is a glow. They take the
shape of the element's decoration and its corner radius, and paint from
the bottom up as shadow, background, gradient, then the element's
content. A `backdrop_blur` is frosted glass: it blurs what zui drew
beneath the element, within its rounded box, and lays its `tint` over
it, painted between the shadow and the background. A renderer that does
not declare `.backdrop_blur` draws the tint alone, so pick a tint that
reads well unblurred. The GPU renderer blurs it; the terminal renderer
draws the tint. The effects are copied when the element is declared, so
a pointer to a local works, and an element without effects pays nothing
for them, nor does a frame without any. Up to `limits.max_effects`
elements a frame keep their effects, 256 by default; past it, an element
is drawn without them and the diagnostics name the limit. A renderer
that declares `.gradient` and `.shadow` in `zui_commands` gets those
commands. For any other renderer, a gradient is lowered to a rectangle
in its middle color and a shadow to nothing, and
`frame.diagnostics.lowered` names what was lowered. The GPU renderer
draws both and the backdrop blur, and the tour shows them on its Light &
Depth screen; the terminal renderer draws the lowered forms.

`src/ui/viewer.zig`

```zig
const std = @import("std");
const zui = @import("zui");

const raised: zui.Effects = .{ .shadow = .{ .color = .rgba(0x00000060), .offset = .{ 0, 4 }, .blur = 12 } };

fn exposureBar(ui: *Ui, selected: bool) void {
    const highlight: zui.Effects = .{
        .gradient = .{ .from = .rgb(0x1c1c24), .to = .rgb(0xffaf7b), .angle = std.math.pi / 2.0 },
        .shadow = if (selected) .glow(.rgba(0x5b8cff80), 8) else null,
    };
    ui.box(.{
        .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(24) } },
        .decoration = .{ .corner_radius = .all(6) },
        .effects = &highlight,
    });
}

const frosted: zui.Effects = .{ .backdrop_blur = .{ .radius = 12, .tint = .rgba(0x1c1c24c0) } };

fn filmstripOverlay(ui: *Ui) void {
    ui.open(.{
        .floating = .{ .attach_point = .bottom_left, .anchor = .bottom_left },
        .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(72) } },
        .decoration = .{ .corner_radius = .all(8) },
        .effects = &frosted,
    });
    defer ui.close();
}

fn photoCard(ui: *Ui, photo: *const Photo) void {
    ui.open(.{ .style = styles.card, .effects = &raised });
    defer ui.close();
    ui.text(photo.file_name, .{ .size = 12, .wrap = .none });
}
```

<a id="transforms"></a>

### Transforms · *shipped*

`effects` can also hold a `transform`: a translation, a scale and a
rotation about an `origin` inside the element's box, applied to the
element, its other effects and everything inside it as they are painted.
Layout ignores it, so `rectOf` is still the box the element was laid out
in and its neighbours stay put, which suits animation: a dialog that
grows in, a card that tilts while dragged. A pointer hits a transformed
element where it is drawn, through nested transforms and the clips
around them. A renderer that declares `.transform` gets
`transform_begin` and `transform_end` around the element's commands, and
`affine(bounds)` maps its units to its parent's; for any other, the
element is drawn and hit as laid out, and `frame.diagnostics.lowered`
names `.transform`. The GPU renderer draws transforms, on the tour's
Transforms screen; the terminal renderer draws the element as laid out.

`src/ui/import.zig`

```zig
const std = @import("std");
const zui = @import("zui");

fn importDialog(app: *App, ui: *Ui) void {
    const appearing = app.dialog_shown.progress(app.now);
    const grow_in: zui.Effects = .{ .transform = .{ .scale = @splat(0.92 + 0.08 * appearing), .origin = .{ 0.5, 0 } } };
    ui.open(.{ .id = ids.import, .floating = .{ .attach_to = .root, .attach_point = .center, .anchor = .center }, .style = styles.dialog, .effects = &grow_in });
    defer ui.close();
    ui.text("Import photos", .{ .size = 16 });
}

fn draggedCard(ui: *Ui, photo: *const Photo, drag: zui.Drag) void {
    const tilted: zui.Effects = .{ .transform = .{ .rotation = std.math.clamp(drag.translation[0] / 400, -0.1, 0.1) } };
    ui.open(.{ .style = styles.card, .effects = &tilted });
    defer ui.close();
    ui.text(photo.file_name, .{ .size = 12, .wrap = .none });
}
```

<a id="materials"></a>

### Materials · *shipped*

A renderer with shaders of its own names them in `MaterialHandle`, an
enum or an id, and the context's decoration gains a `material`: drawn
over the element's box, in its corners, in place of its `background`.
The background is the material's fallback, so a renderer that does not
declare `.material` draws the background instead and
`frame.diagnostics.lowered` names `.material`. A material sits under the
gradient and over the shadow and backdrop blur, and a static style can
carry one. Without a `MaterialHandle` the field is `void` and
`Ui.Element`, `Ui.Decoration` and `Ui.Style` are `zui.Element`,
`zui.Decoration` and `zui.Style`; with one they are the context's own,
so a helper that returns an element names `Ui.Element`. The GPU
renderers, `zui_gpu_renderer.Default` natively and `zui_webgl.Renderer`
on the page, draw a pattern between two colors (`solid`, `sheen`,
`aurora`) moved by a phase the application turns, as on the tour's
Harbour map under *Satellite*, as `zui_gpu.Material`s, through
`zui_gpu.Material.PatternMaterial`'s `material()`; Direct3D 12 still
draws its fallback. The terminal renderer draws the fallback.

`src/ui/panels.zig`

```zig
const Ui = zui.Context(zui_app.contextConfig(Renderer, .{}));

const sidebar_style = zui.static(Ui.Style{
    .layout = .{ .sizing = .{ .width = .fixed(240), .height = .grow }, .direction = .top_to_bottom },
    .decoration = .{ .background = .rgb(0x1c1c24), .material = .brushed_metal },
});

fn histogramPanel(ui: *Ui, photo: *const Photo) void {
    ui.open(panelFor(.of("histogram")));
    defer ui.close();
    ui.text(photo.file_name, .{ .size = 12, .wrap = .none });
}

fn panelFor(id: zui.Id) Ui.Element {
    return .{ .id = id, .decoration = .{ .background = .rgba(0x1c1c24e0), .material = .frosted_glass, .corner_radius = .all(8) } };
}
```

<a id="corner-shapes"></a>

### Corner shapes · *shipped*

Every corner is round by default. `Decoration.corner_shape` makes an
element's four corners `.continuous`, a superellipse that meets its
sides with no break in curvature, or `.chamfer`, a 45° cut; an image
takes `corner_shape` beside its `corner_radius`. Emission clamps each
radius to half the element's shorter side, so `.all(1000)` makes a pill
of any box. A renderer names the shapes it draws in `zui_corner_shapes`,
always with `.round`, and `zui_app.contextConfig` carries them into
`Config.corner_shapes`; only then do its commands carry `corner_shape`,
so a context whose renderer draws round corners alone emits the same
commands as before. A shape the renderer does not draw is drawn round,
and `frame.diagnostics.lowered_corner_shapes` names it.
`zui.cornerShapeOf(payload)` reads a command's shape either way.
`Tokens.look` gives each part its shape role's shape with its radius.
The GPU renderers, native and the page's, trace all three, point for
point alike; the terminal renderer draws them round. The renderer suite
reads pixels near each shape's corners, where the three differ.

`src/ui/albums.zig`

```zig
const Ui = zui.Context(zui_app.contextConfig(Renderer, .{}));

fn albumCover(ui: *Ui, album: *const Album) void {
    ui.open(.{ .id = .of(album.name), .decoration = .{ .background = .rgb(0x23232d), .corner_radius = .all(14), .corner_shape = .continuous } });
    defer ui.close();
    ui.image(.{ .handle = album.cover, .corner_radius = .all(10), .corner_shape = .continuous }, .{ .layout = .{ .sizing = .{ .width = .fixed(160), .height = .fixed(160) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0xe0a030), .corner_radius = .all(6), .corner_shape = .chamfer }, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(16) } } });
}

fn reportShapes(frame: *const Ui.Frame) void {
    if (frame.diagnostics.lowered_corner_shapes.count() != 0) std.log.info("this renderer draws some corners round", .{});
}
```

<a id="nested-corners"></a>

### Nested corners · *shipped*

With `features.nested_corners` on, `Decoration.nested_corners` gives an
element corners concentric with those of its nearest decorated ancestor,
in place of its own `corner_radius`. Each corner follows the ancestor's
at the element's inset from that corner, the larger of its distances
from the two sides, as laid out: `round` and `continuous` take the
ancestor's drawn radius less the inset, so a card of radius 16 with
padding 6 gives its filling child 10, and `chamfer` shortens its cut by
(2 − √2) × the inset, keeping the cuts parallel. A corner the element
does not reach, one farther in than the ancestor's radius, takes
`minimum`, as does any radius below it; a child touching only a card's
top edge follows only the top corners. A row or column without a
decoration is passed over, and nested elements resolve outermost first,
so a thumbnail in a panel in a card follows the panel. Emission resolves
it, since only it knows both boxes, and every effect and border on the
element takes the resolved corners. With the feature off the field holds
nothing, a context's `Decoration` keeps its size and its frames cost the
same, and declaring the field fails to compile with "zui:
Decoration.nested_corners needs Config.features.nested_corners = true".
With it on, `Ui.Decoration` is the context's own type, as it is with
materials, so a `zui.Decoration` such as a look's is copied in field by
field.

`src/ui/library.zig`

```zig
const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .features = .{ .nested_corners = true } }));

fn albumCard(ui: *Ui, album: *const Album) void {
    ui.open(.{ .id = .of(album.name), .decoration = .{ .background = .rgb(0x23232d), .corner_radius = .all(16) }, .layout = .{ .direction = .top_to_bottom, .padding = .all(6), .gap = 6 } });
    defer ui.close();
    ui.box(.{ .decoration = .{ .background = album.tint, .nested_corners = .{} }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(120) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0x2e2e3a), .nested_corners = .{ .minimum = 4 } }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(28) } } });
}
```

<a id="extended-color"></a>

### HDR and wide-gamut color · *shipped*

`Config.Color = zui.ExtendedColor` declares colors in linear scRGB,
where 1.0 is SDR white: above it for HDR, outside 0 to 1 for wide gamut,
written `.linear(4, 4, 4, 1)` or with `Color`'s own `.rgb(0x3366ff)`.
Every type that holds a color follows it: `Ui.Decoration`, `Ui.Border`,
`Ui.Effects`, `Ui.TextStyle`. For a renderer that draws only
`zui.Color`, each is clamped as it is emitted, and
`frame.diagnostics.clamped_colors` says when that changed one;
`zui_wire` carries them unclamped when its context's renderer draws
them. A host and a renderer that both declare `.scrgb_fp16` in
`zui_output_formats` open the window with it in
`WindowOptions.output_formats`, and the host picks it while its display
shows HDR; `surface.format` says which it chose. the native Windows host
picks it on a monitor in HDR and reports
`ui.environment().hdr_headroom`, the monitor's peak over SDR white (1 in
SDR), so a theme can tell how bright a highlight may go. The GPU
renderer draws that window into a half-float scRGB swapchain, with SDR
white where other windows show theirs, and the native
hosts'`zig build hdr` shows two and four times SDR white beside it,
measured off the desktop at 2.00× and 4.00×. The renderer suite reads an
FP16 target back and expects HDR white there at four times SDR white.

`src/ui/exposure.zig`

```zig
const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Color = zui.ExtendedColor }));

const caption: zui.ExtendedColor = .rgb(0xe0e0e0);

fn highlightSwatch(ui: *Ui, photo: *const Photo) void {
    const brightest = @min(ui.environment().hdr_headroom, photo.peak_over_white);
    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 6 } });
    defer ui.close();
    ui.box(.{
        .id = .of("highlight"),
        .layout = .{ .sizing = .{ .width = .fixed(96), .height = .fixed(96) } },
        .decoration = .{ .background = .linear(brightest, brightest, brightest, 1), .corner_radius = .all(6) },
    });
    ui.text("Highlights", .{ .size = 12, .color = caption });
}
```

<a id="ids"></a>

### Ids · *shipped*

Ids are hashes, built at comptime where they can be. `.of` names one
element, `.indexed` names one per list item, `child` and `indexedChild`
scope ids under a parent so two dropdowns' options never collide,
`keyedChild` takes a 64-bit key that names the same element on every
target, and `.dynamic` hashes a runtime string. `zui.ids` builds a
struct of ids and fails to compile on a repeated name or a hash
collision. Build with `-Dzui-debug=true` and duplicate-id panics name
the element.

`src/ui/ids.zig`

```zig
pub const ids = zui.ids(.{ "window", "toolbar", "albums", "grid", "viewer", "import" });

fn albumRow(app: *App, ui: *Ui, album: Album, index: usize) void {
    const row: zui.Id = .indexed("album", index);
    ui.open(.{ .id = row, .interactive = true, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6 } });
    defer ui.close();
    ui.text(album.name, .{});
    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
    ui.box(.{ .id = row.child("pin"), .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(16), .height = .fixed(16) } } });

    if (ui.clicked(row.child("pin"))) app.togglePinned(index);
    if (ui.clicked(row)) app.openAlbum(index);
}

fn tagChip(ui: *Ui, tag: []const u8) void {
    ui.open(.{ .id = .dynamic(tag), .interactive = true });
    ui.text(tag, .{ .size = 12 });
    ui.close();
}
```

<a id="text"></a>

### Text · *shipped*

`ui.text` copies its bytes into the frame, so the caller's buffer can be
reused immediately. A `TextStyle` carries font, size, letter spacing,
line height, color, wrap mode and alignment. Measurements go through two
caches, one per segment and one per whole string, so warm text costs one
lookup. Text that fits on one line is laid out without walking its
words. With a thread-safe text contract, a cold frame with many misses
measures them in parallel, which is 4.3× as fast on 10 cores.

- `ui.text`
- `Ui.TextStyle`
- `TextWrap`
- `ui.measureText`
- `ui.measureCalls`

`src/ui/viewer.zig`

```zig
const caption_style: Ui.TextStyle = .{ .font = .serif, .size = 15, .line_height = 22, .color = .rgb(0xdcdce4) };
const label_style: Ui.TextStyle = .{ .font = .sans, .size = 11, .letter_spacing = 1.2, .color = .rgb(0x8a8a9c) };

fn photoDetails(ui: *Ui, photo: *const Photo) void {
    ui.open(.{
        .id = .of("details"),
        .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(320) }, .padding = .all(16), .child_gap = 8 },
    });
    defer ui.close();

    ui.text("CAPTION", label_style);
    ui.text(photo.caption, caption_style);

    ui.text("FILE", label_style);
    ui.text(photo.path, .{ .size = 12, .wrap = .none, .color = .rgb(0x9a9aae) });

    var buffer: [64]u8 = undefined;
    const dimensions = std.fmt.bufPrint(&buffer, "{d} × {d}", .{ photo.width, photo.height }) catch "";
    ui.text(dimensions, .{ .size = 12, .alignment = .end });
}

fn truncatedWidth(ui: *Ui, name: []const u8) f32 {
    return ui.measureText(name, .{ .size = 12 })[0];
}
```

In a test, `ui.measureCalls()` confirms that a steady-state frame never
reaches the text contract.

<a id="text-contract"></a>

### The text contract you implement · *shipped*

zui's core never touches fonts. You give it a type with `zuiMeasure`,
and optionally `zui_thread_safe` to allow parallel measurement and
`zuiSegment` to report where a paragraph may break. Without
`zuiSegment`, text breaks after spaces. With it, CJK and Thai wrap
between characters. A misspelled declaration such as `zui_threadsafe` is
a compile error rather than silently ignored.

`src/fonts.zig`

```zig
const std = @import("std");
const zui = @import("zui");

pub const Fonts = struct {
    pub const Face = enum(u8) { sans, serif, mono };
    pub const zui_thread_safe = true;

    faces: std.EnumArray(Face, Atlas),
    breaker: LineBreaker,

    pub fn zuiMeasure(self: *Fonts, text: []const u8, key: zui.MeasureKey(Face)) [2]f32 {
        const atlas = self.faces.getPtr(key.font);
        const advance = atlas.advance(text, key.size) + key.letter_spacing * @as(f32, @floatFromInt(text.len));
        return .{ advance, atlas.lineHeight(key.size) };
    }

    pub fn zuiSegment(self: *Fonts, paragraph: []const u8, sink: *zui.BreakSink) void {
        var opportunities = self.breaker.iterate(paragraph);
        while (opportunities.next()) |offset| sink.add(offset);
    }
};
```

<a id="fonts"></a>

### Fonts out of the box · *shipped*

`zui_truetype.Text` is a text contract you do not write: TrueType fonts
read and rasterized in Zig, laid out through `zui_glyphs`, whose one
layout both measures a run and tells every renderer where to draw each
glyph, so text is drawn where it was measured. Given no fonts it draws
in Atkinson Hyperlegible Regular as font 0; `zui_fonts` bundles that,
its bold, italic and bold italic, and Liberation Mono, and only the ones
you reference are embedded. Each renderer declares how it places glyphs,
on the pixel grid or one per terminal cell, and the text lays out for
it; a renderer has no fonts of its own, so the same typefaces draw on
the GPU and CPU renderers, the browser and the terminal, and text in a
font the text lacks is not drawn. Its fingerprint covers its fonts and
placement, so a remote renderer with other fonts refuses your stream.
The `zui` dependency re-exports it: `zui.module("zui_truetype")`. Every
face of a collection loads: `Face.countIn(bytes)` says how many a `.ttc`
holds and `text.addFontInCollection(bytes, 1)` adds its second. Bytes
that are not a font are refused with `error.InvalidFont`, and a
malformed glyph is drawn blank, never read past the font's end.

`src/typefaces.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_truetype = @import("zui_truetype");
const zui_fonts = @import("zui_fonts");
const zui_gpu_renderer = @import("zui_gpu_renderer");

pub const Ui = zui.Context(.{ .Text = zui_truetype.Text });

pub const Typefaces = struct {
    body: u16,
    code: u16,

    /// Before the first frame: measuring may run on other threads.
    pub fn add(text: *zui_truetype.Text) !Typefaces {
        text.placement = zui_glyphs.placementOf(zui_gpu_renderer.Default);
        return .{
            .body = try text.addFont(zui_fonts.atkinson_hyperlegible_regular),
            .code = try text.addFont(zui_fonts.liberation_mono_regular),
        };
    }
};

fn snippet(ui: *Ui, typefaces: Typefaces) void {
    ui.text("Measured and drawn by one layout:", .{ .font = typefaces.body, .size = 16 });
    ui.text("const x = 1;", .{ .font = typefaces.code, .size = 14 });
}
```

<a id="images"></a>

### Images and self-drawn elements · *shipped*

`ui.image` places the renderer's own image handle. `ui.custom` places a
payload your renderer draws itself, such as a 3D viewport or a
histogram. Both are leaves that take an `Element`, so they size, clip
and hit-test like any box. Give an image its `natural_size` and a `fit`
image takes it, keeping its proportions when its width grows or is
squeezed. Its `tint` is multiplied into its pixels and its
`corner_radius` rounds each corner; both reach the renderer in the
`image` command, and the GPU renderer draws them.

`src/ui/viewer.zig`

```zig
const HistogramPayload = struct { photo_id: u64, channel: Channel };

pub const Ui = zui.Context(.{ .Text = Fonts, .ImageHandle = Texture, .CustomData = HistogramPayload });

fn viewer(app: *App, ui: *Ui, photo: *const Photo, texture: Texture) void {
    ui.open(.{ .id = .of("viewer"), .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_alignment = .{ .x = .center } } });
    defer ui.close();

    ui.image(.{
        .handle = texture,
        .natural_size = .{ photo.width, photo.height },
        .tint = if (photo.rejected) .rgba(0xffffff66) else .white,
        .corner_radius = .all(6),
    }, .{
        .id = .of("full_image"),
        .layout = .{ .sizing = .{ .width = .grow } },
    });
    ui.custom(.{ .photo_id = photo.id, .channel = app.histogram_channel }, .{
        .id = .of("histogram"),
        .layout = .{ .sizing = .{ .width = .fixed(256), .height = .fixed(80) } },
    });
}
```

<a id="content-streams"></a>

### Content streams: pixels another thread draws · *shipped*

`ui.stream` shows pixels another thread draws on its own schedule, such
as a game's minimap, clipped, rounded and transformed as an image is,
and `ui.streamInput` gives that thread's input in the element's own
units. Neither side waits: the element keeps the producer's last
finished frame, and a new one wakes an idle UI, which draws it at the
next display frame. The GPU, CPU and WebGL renderers show pixels written
on the processor. With `.streams = .{ .on_device = 1 }` in the GPU
renderer's options, a `.gpu` producer draws straight into the stream's
textures with Vulkan, OpenGL or Direct3D 12, on the device `make`
returns.

`src/minimap.zig`

```zig
pub const App = struct {
    pub const Renderer = zui_gpu_renderer.Default;
    pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Fonts }));

    io: std.Io = undefined,
    streams: zui_app.Streams(App) = .none,
    minimap: zui_app.Streams(App).Made = undefined,
    drawing: std.Io.Future(void) = undefined,

    pub fn init(app: *App, start: zui_app.Start(App)) !void {
        app.io = start.io;
        app.streams = start.streams;
        app.minimap = try start.streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 512, 512 } });
        errdefer app.streams.destroy(app.minimap.handle.id);
        app.drawing = try start.io.concurrent(drawMinimap, .{ start.io, app.minimap.producer });
    }

    pub fn zuiDeclare(app: *App, ui: *Ui) void {
        var events = ui.streamInput(.of("minimap"));
        while (events.next()) |event| game.minimap_input.push(event);
        ui.stream(.{ .handle = app.minimap.handle, .natural_size = .{ 192, 192 }, .corner_radius = .all(12) }, .{ .id = .of("minimap"), .interactive = true });
    }

    pub fn deinit(app: *App) void {
        app.drawing.cancel(app.io);
        app.streams.destroy(app.minimap.handle.id);
    }
};

// On a thread of its own, 20 times a second:
fn drawMinimap(io: std.Io, producer: zui.StreamProducer) void {
    while (true) {
        io.sleep(.fromMilliseconds(50), .awake) catch return;
        const placement = producer.placement() orelse continue;
        const target = producer.acquire() orelse continue;
        const drawn: [2]u32 = .{ @min(placement.pixel_size[0], 512), @min(placement.pixel_size[1], 512) };
        game.paintMinimap(target.pixels.bytes, target.pixels.stride, drawn);
        producer.finish(target, drawn);
    }
}
```

<a id="input"></a>

## 02. Input, interaction and state

Pointer, keyboard, focus, scrolling, floating layers and per-element
memory, all queried by id during declaration.

<a id="interaction"></a>

### Hover, press, click, disabled and cursor · *shipped*

An element with `interactive` or `focusable` is hit-tested. Querying by
id answers for the frame being declared: `clicked`, `hovered`,
`pressed`, `focused`, and `widgetState`, which folds them into one enum
for styling. A disabled element still blocks what is beneath it but is
never pressed, clicked or focused. `cursor` picks the pointer shape
while the element is hot.

Without the widgets module, this is the whole recipe for a button:

`src/ui/controls.zig`

```zig
const tool_colors = std.EnumArray(zui.WidgetState, zui.Color).init(.{
    .idle = .rgb(0x2c2c3c),
    .hovered = .rgb(0x3a3a50),
    .pressed = .rgb(0x4a6ad0),
    .focused = .rgb(0x2c2c3c),
    .disabled = .rgb(0x24242e),
});

fn toolButton(ui: *Ui, id: zui.Id, label: []const u8, enabled: bool) bool {
    const state = ui.widgetState(id);
    ui.open(.{
        .id = id,
        .focusable = true,
        .disabled = !enabled,
        .cursor = if (enabled) .pointer else .not_allowed,
        .layout = .{ .padding = .symmetric(12, 6), .child_alignment = .{ .y = .center } },
        .decoration = .{
            .background = tool_colors.get(state),
            .border = if (ui.focused(id) and ui.focusVisible()) .{ .color = .rgb(0xffc65c), .widths = .all(2), .offset = 2 } else null,
            .corner_radius = .all(5),
        },
    });
    ui.text(label, .{ .size = 13, .color = if (enabled) .white else .rgb(0x5c5c6e) });
    ui.close();
    return ui.clicked(id);
}

fn importButton(app: *App, ui: *Ui) void {
    if (toolButton(ui, .of("import"), "Import…", !app.importing)) app.startImport();
}
```

There's no built-in keyboard activation here. [zui_widgets](#widgets)
adds Enter and Space activation on top of this.

<a id="focus"></a>

### Focus, tab order and focus scopes · *shipped*

`focusable` puts an element in the tab order, which follows declaration
order. `focus_scope` keeps Tab cycling inside a subtree, as a dialog
needs. `requestFocus` moves focus programmatically.

The focus ring shows only for navigation without a pointer, as browsers
decide `:focus-visible`: `ui.focusVisible()` turns on at Tab, an arrow
or a gamepad's directional pad, an accessibility action that moves
focus, or any key but a shortcut, so Space on a clicked button shows its
ring and Ctrl+S does not; a pointer's release turns it off. A focused
control keeps its ring while hovered or pressed, and a text field shows
it however it was focused. `widgetState` answers `.focused` only while
it is on, and a custom control asks for it beside `focused`, as the
button above does. The ring is drawn after the rest of its layer, so a
later neighbour's hover never covers it, as far from the control's fill
on every side in whole pixels, and its corners follow the control's at
any `offset`, inside the control when it is negative.

`src/ui/rename_dialog.zig`

```zig
fn renameDialog(app: *App, ui: *Ui) void {
    if (!app.rename.open) return;
    const dialog = ui.state(.of("rename_dialog"), struct { focused_once: bool });
    if (!dialog.focused_once) {
        ui.requestFocus(.of("rename_field"));
        dialog.focused_once = true;
    }

    ui.open(.{
        .id = .of("rename_dialog"),
        .focus_scope = true,
        .floating = .{ .attach_to = .root, .anchor = .center, .attach_point = .center, .z = 200 },
        .layout = .{ .direction = .top_to_bottom, .padding = .all(16), .child_gap = 10, .sizing = .{ .width = .fixed(360) } },
        .decoration = .{ .background = .rgb(0x262634), .corner_radius = .all(10) },
    });
    defer ui.close();

    ui.text("Rename photo", .{ .size = 15 });
    _ = widgets.textField(ui, .of("rename_field"), &app.rename.text, .{});
    if (toolButton(ui, .of("rename_ok"), "Rename", app.rename.text.slice().len > 0)) app.commitRename();
    if (toolButton(ui, .of("rename_cancel"), "Cancel", true) or ui.keyPressed(.escape)) app.rename.open = false;
}
```

<a id="keyboard"></a>

### Keyboard and typed text · *shipped*

Input arrives as an ordered event log in each frame record. You can ask
about a key, about a chord (a key with exactly those modifiers), for the
raw key events with repeat flags and scancodes, or for the committed
UTF-8 typed this frame.

`src/ui/shortcuts.zig`

```zig
fn shortcuts(app: *App, ui: *Ui) void {
    if (ui.chordPressed(.{ .key = .i, .modifiers = .{ .control = true } })) app.startImport();
    if (ui.chordPressed(.{ .key = .a, .modifiers = .{ .control = true } })) app.selection.selectAll();
    if (ui.chordPressed(.{ .key = .z, .modifiers = .{ .control = true, .shift = true } })) app.history.redo();
    if (ui.keyPressed(.delete) and !app.selection.isEmpty()) app.confirmDelete();

    for (ui.keyEvents()) |event| switch (event.key) {
        .left => app.viewer.previous(),
        .right => app.viewer.next(),
        else => {},
    };

    if (ui.focused(.of("search"))) app.search.appendSlice(ui.typedText());
}
```

<a id="clicks"></a>

### Clicks of any button, with modifiers and count · *shipped*

`clicked` is the primary button's. `click(id)` reports the frame's last
click of any button on an element: the button, how many clicks in a row
within the system's double-click interval and distance, the modifiers
held at the press, and the pointer's kind. Enter, Space and an `invoke`
action click as the primary button with a count of 1. A click's
`origin`, and `inputOrigins(id)` for anything else that acted on an
element, say whether the user, the application or an agent did it. A key
also says where it is, `physical`, by its USB HID usage, so a binding by
position holds on any layout. The hosts report pointer modifiers and
physical keys with `20-input:04-hosts-adopt`; `zui_testing.Driver` makes
them today. `lastPressDevice()` says what made the last press, a key or
a pointer of one kind, until the next: `dialog` asks it as it opens, and
is a sheet along the bottom only in a window under 600 units that a
touch opened it in, whatever the window does while it is open.

`src/ui/library.zig`

```zig
fn photoTile(app: *App, ui: *Ui, index: usize) void {
    const id: zui.Id = .indexed("photo", index);
    const click = ui.click(id) orelse return;
    if (click.button == .middle) return app.openInNewTab(index);
    if (click.button != .primary) return; // contextRequested(id) opens the menu
    if (click.count == 2) app.viewer.open(index) else if (click.modifiers.control) app.selection.toggle(index) else if (click.modifiers.shift) app.selection.extendTo(index) else app.selection.selectOnly(index);
}

fn viewerKeys(app: *App, ui: *Ui) void {
    if (ui.physicalKeyPressed(.key_w)) app.viewer.zoomIn(); // the same key on AZERTY
}
```

<a id="scroll"></a>

### Clipping, culling and wheel scrolling · *shipped*

`scroll` makes a container scroll with the wheel on the axes it names
and clips them. `clip` clips without scrolling. Content outside a clip
is culled, so it emits no render commands. The offset lives in the state
table under the container's id, so you can read it and set it. A wheel's
line is the system's UI font's, or 40/3 units where the host reports
none.

`src/ui/library.zig`

```zig
fn photoGrid(app: *App, ui: *Ui) void {
    const grid = ids.grid;
    if (app.jump_to_top) {
        ui.setScrollOffset(grid, .{ 0, 0 });
        app.jump_to_top = false;
    }

    ui.open(.{
        .id = grid,
        .scroll = .{ .vertical = true },
        .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(12), .child_gap = 12 },
    });
    defer ui.close();

    const photos = app.currentAlbum().photos;
    var row_start: usize = 0;
    while (row_start < photos.len) : (row_start += app.columns) {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12 } });
        defer ui.close();
        const row_end = @min(row_start + app.columns, photos.len);
        for (photos[row_start..row_end], row_start..) |*photo, index| photoCard(app, ui, photo, index);
    }

    app.scrolled_past_header = ui.scrollOffset(grid)[1] > 48;
}
```

<a id="gestures"></a>

### Gestures and intents · *shipped*

An element declares what it accepts from pointers with `gestures`. Once
a pointer moves 8 units from where it pressed, or as far as the system
says (`drag_threshold` in the environment), its axis locks, and it goes
to the innermost element under the press that pans on that axis and can
still move that way. So a vertical swipe on a horizontal filmstrip
scrolls the page around it, a swipe past the strip's end does too, and
the button it started on loses the press: no click. Scroll containers
pan by touch and pen on their scrolled axes; the mouse keeps the wheel,
so a mouse drag in a list stays with what it pressed.
`ui.manipulation(id)` reports what pans and the wheel did to an element
this frame. Declaring a gesture makes the element interactive, and
without `features.gestures` it is ignored, so widgets declare it for
every context: `zui_widgets`' slider keeps a horizontal drag. Two
pointers pressed inside an element with `.gestures.zoom` zoom the
innermost one, even when the pinch starts on a list inside it, and
`manipulation` adds their scale, rotation and pivot. A touchpad's pinch
that the OS recognized does the same, and Control with the wheel scales
by 1.2 a notch about the pointer, so the code below zooms with all
three. An element with `.long_press` turns a press held still for half a
second (`long_press_seconds`) into `contextRequested`, as a right click
and the menu key do, and one with `.double_tap` reports `doubleTapped`,
delaying only its own single tap until the window
(`double_click_seconds`) passes. `dismissed`, `adjusted` and `navigated`
read Escape and the arrows on the focused element. A flick coasts on
after the finger lifts, slowing down, through the same `manipulation`
and scrolling, with `nextFrame` asking for each frame until it stops. An
element with `.custom` runs your own recognizer: `ui.pointerEvents(id)`
gives it the pointers pressed on it, and every other gesture waits until
it calls `ui.claim(pointer)` or `ui.decline(pointer)`, which apply a
frame later, a declined pointer keeping all its motion. `zui_widgets`'
`lasso` is one, drawing with a pen over a map that fingers still pan.

`src/ui/album.zig`

```zig
fn albumPage(app: *App, ui: *Ui) void {
    ui.open(.{ .id = ids.album_page, .scroll = .{ .vertical = true }, .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both } });
    defer ui.close();

    // A vertical swipe on the filmstrip scrolls the page; a horizontal one the strip.
    ui.open(.{ .id = ids.filmstrip, .scroll = .{ .horizontal = true, .vertical = false }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(96) }, .child_gap = 4 } });
    for (app.currentAlbum().photos, 0..) |*photo, index| thumbnail(app, ui, photo, index);
    ui.close();

    viewer(app, ui);
}

fn viewer(app: *App, ui: *Ui) void {
    const id = ids.viewer;
    if (ui.manipulation(id)) |moved| {
        app.viewer.offset[0] += moved.translation[0];
        app.viewer.offset[1] += moved.translation[1];
        app.viewer.zoomBy(moved.scale, moved.pivot);
    }
    if (ui.clicked(id)) app.viewer.toggleChrome(); // a tap, not the end of a pan
    if (ui.doubleTapped(id)) app.viewer.zoomToFit();
    if (ui.contextRequested(id)) app.openPhotoMenu(ui.primaryPointer());
    if (ui.dismissed(id)) app.closeViewer();

    ui.open(.{ .id = id, .gestures = .{ .pan = .both, .zoom = true, .long_press = true, .double_tap = true, .custom = true }, .focusable = true, .cursor = .grab, .clip = .both, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(480) } } });
    defer ui.close();
    if (widgets.lasso(ui, id, &app.viewer.selection)) app.selectFacesInside(app.viewer.selection.points());
    ui.image(.{ .handle = app.viewer.texture, .natural_size = app.viewer.size }, .{ .floating = .{ .offset = app.viewer.offset, .clip = .target } });
}
```

<a id="drag-and-drop"></a>

### Drag and drop · *shipped*

A card that declares `.gestures.drag` is arbitrated with every other
gesture: once the pointer passes the drag threshold, the card takes it
on the axes no element around it pans on, so in a list that scrolls
vertically a sideways swipe drags the card and a vertical one scrolls
the list, while the mouse, which scrolls lists with its wheel, drags on
both. `ui.dragging(id)` reports the pointer and how far it has moved,
and you draw what follows it, a floating element with `.capture = false`
so the hit test sees what lies beneath. `ui.startDrag(id, payload)`
gives the drag a payload of your own type, kept in the state table under
the card while the drag lasts, even if the card leaves its list
meanwhile; called on a card still pressed, after a long press say, it
lifts the card itself. A target asks `ui.dropped(id, Payload)` in the
frame of the release, and `ui.draggedOver(id, Payload)` while a drag is
over it: any element with a hit region, the list and the card under the
pointer alike, receives it, and a payload of another type is `null`,
never reinterpreted. Files dropped from the OS are `dataDropped`, not
this.

`src/ui/board.zig`

```zig
const CardRef = struct { column: u8, index: u16 };

fn board(app: *App, ui: *Ui) void {
    ui.open(.{ .layout = .{ .child_gap = 16, .sizing = .grow_both } });
    defer ui.close();
    for (app.columns, 0..) |*column, column_index| {
        const column_id: zui.Id = .indexed("column", column_index);
        if (ui.dropped(column_id, CardRef)) |moved| app.moveCard(moved, column_index);
        const highlight = ui.draggedOver(column_id, CardRef) != null;
        ui.open(.{ .id = column_id, .scroll = .{}, .decoration = .{ .background = if (highlight) theme.drop_target else theme.column }, .layout = .{ .direction = .top_to_bottom, .child_gap = 8, .sizing = .{ .width = .fixed(280), .height = .grow } } });
        defer ui.close();
        for (column.cards(), 0..) |card, index| {
            const card_id: zui.Id = .indexed("card", card.key);
            ui.open(.{ .id = card_id, .gestures = .{ .drag = true }, .cursor = .grab, .decoration = .{ .background = theme.card }, .layout = theme.card_layout });
            defer ui.close();
            if (ui.dragging(card_id)) |drag| {
                ui.startDrag(card_id, CardRef{ .column = @intCast(column_index), .index = @intCast(index) });
                ui.open(.{ .floating = .{ .offset = drag.translation, .z = 10, .capture = false }, .decoration = .{ .background = theme.card_lifted }, .layout = theme.card_layout });
                cardContent(ui, card);
                ui.close();
            }
            cardContent(ui, card);
        }
    }
}
```

<a id="floating"></a>

### Floating elements in paint layers · *shipped*

A floating element takes no space in its parent's flow. It attaches to
its parent, the viewport, or any element in the frame, declared before
or after it, by matching an anchor point on itself to a point on the
target, plus an offset. It paints by its `z` in the
[stacking context](#stacking-contexts) around it, escaping the clips in
between, or with `.clip = .target` cut off where its target's children
are, so a badge on a row scrolls out of sight with the row. It takes the
pointer from whatever it covers, unless `.capture = false` lets the
pointer through, as a tooltip should. Tooltips, popups, menus and
dialogs are all built this way.

`src/ui/tooltips.zig`

```zig
fn tooltipFor(ui: *Ui, target: zui.Id, content: []const u8) void {
    if (!ui.hovered(target)) return;
    ui.open(.{
        .floating = .{
            .attach_to = .{ .element = target },
            .anchor = .top_center,
            .attach_point = .bottom_center,
            .offset = .{ 0, 6 },
            .z = 50,
            .capture = false,
        },
        .layout = .{ .padding = .symmetric(8, 4) },
        .decoration = .{ .background = .rgb(0x0f0f14), .corner_radius = .all(4) },
    });
    ui.text(content, .{ .size = 12, .color = .white });
    ui.close();
}

fn contextMenu(app: *App, ui: *Ui) void {
    const menu = app.context_menu orelse return;
    ui.open(.{
        .id = .of("context_menu"),
        .floating = .{ .attach_to = .root, .offset = menu.position, .z = 120 },
        .layout = .{ .direction = .top_to_bottom, .padding = .all(4) },
        .decoration = .{ .background = .rgb(0x262634), .corner_radius = .all(6) },
    });
    defer ui.close();
    if (toolButton(ui, .of("menu_rename"), "Rename", true)) app.beginRename(menu.photo);
    if (toolButton(ui, .of("menu_reveal"), "Show in folder", true)) app.reveal(menu.photo);
}

// after declaring the import button:
tooltipFor(ui, .of("import"), "Import photos (Ctrl+I)");

// Declared before the photo card it marks, and cut off where the grid scrolls it away:
fn unsavedBadge(ui: *Ui, index: usize) void {
    ui.box(.{
        .layout = .{ .sizing = .{ .width = .fixed(10), .height = .fixed(10) } },
        .decoration = .{ .background = .rgb(0xffc65c), .corner_radius = .all(5) },
        .floating = .{
            .attach_to = .{ .element = .indexed("photo", index) },
            .anchor = .center,
            .attach_point = .top_right,
            .clip = .target,
        },
    });
}
```

<a id="stacking-contexts"></a>

### Stacking contexts · *shipped*

Every floating element starts a stacking context, as the root does, and
so does any element declaring `.isolate = true`. A context paints its
own content in declaration order and the floating elements inside it by
their `z`: a negative one beneath its content, 0 in place, a positive
one above, so a part floating at `z = 1` inside a dialog paints and
takes the pointer above the dialog with no layer arithmetic. A context's
commands stay together. `.stack = .frame` puts a floating element in the
root's context instead, wherever it is declared, so a dialog or a
tooltip declared inside an isolated card still paints above the card's
siblings.

`src/ui/photo_card.zig`

```zig
fn confirmDialog(app: *App, ui: *Ui) void {
    if (!app.confirming_delete) return;
    ui.open(.{
        .id = .of("confirm_delete"),
        .floating = .{ .attach_to = .root, .anchor = .center, .attach_point = .center, .z = 100, .stack = .frame },
        .layout = .{ .direction = .top_to_bottom, .padding = .all(16), .child_gap = 8 },
        .decoration = .{ .background = .rgb(0x262634), .corner_radius = .all(8) },
    });
    defer ui.close();
    ui.text("Delete this photo?", .{ .color = .white });
    // Floats over the dialog at z = 1 of the dialog's own context.
    ui.box(.{
        .layout = .{ .sizing = .{ .width = .fixed(8), .height = .fixed(8) } },
        .decoration = .{ .background = .rgb(0xe5484d), .corner_radius = .all(4) },
        .floating = .{ .attach_point = .top_right, .z = 1 },
    });
}

fn photoCard(app: *App, ui: *Ui, photo: *const Photo) void {
    // Whatever floats in the card stays with the card's commands.
    ui.open(.{ .id = .indexed("photo", photo.index), .isolate = true, .layout = .{ .direction = .top_to_bottom } });
    defer ui.close();
    cardContent(ui, photo);
    if (ui.clicked(.indexed("photo.delete", photo.index))) app.confirming_delete = true;
    confirmDialog(app, ui);
}
```

<a id="state"></a>

### Per-element state across frames · *shipped*

`ui.state(id, T)` returns a zeroed `*T` keyed by id and type that
persists while the element keeps being declared. It is evicted a couple
of frames after the element stops being declared. A slot holds at most
64 bytes, and a larger type is a compile error that tells you to store
an index instead. When the table is full you get scratch memory and a
diagnostic. Nothing is corrupted.

`src/ui/album_header.zig`

```zig
const HeaderState = struct {
    expanded: bool,
    hover_started_at: zui.Instant,
};

fn albumHeader(app: *App, ui: *Ui, album: *const Album) void {
    const id: zui.Id = .of("album_header");
    const header = ui.state(id, HeaderState);
    if (ui.clicked(id)) header.expanded = !header.expanded;

    ui.open(.{ .id = id, .interactive = true, .layout = .{ .direction = .top_to_bottom, .padding = .all(12) } });
    defer ui.close();
    ui.text(album.name, .{ .size = 20 });
    if (header.expanded) ui.text(album.description, .{ .size = 13, .color = .rgb(0x9a9aae) });
    _ = app;
}

fn wasEverOpened(ui: *Ui) bool {
    const header = ui.stateIfPresent(.of("album_header"), HeaderState) orelse return false;
    return header.expanded;
}
```

<a id="environment"></a>

### The environment · *shipped*

The host reports the user's settings as events, and `ui.environment()`
holds the current values: theme, contrast, reduced motion and
transparency, text scale, locale, reading direction, HDR headroom,
power, window focus, the user's accent color (`null` where the system
has none), and whether the system material (Mica on Windows, a
compositor's blur on Wayland or X11) shows behind the window. It also
holds how the user works, where the system says: the double click, the
drag threshold, the caret's blink, key repeat, the wheel's lines, the
scroll bars, the UI font, the clock and the first weekday. Gestures
follow them, a focused field's caret blinks by them, waking an idle
application only when it flips, and a held stepper button repeats by
them. Windows gives all of these; GNOME's settings give all but the
double click's distance and the wheel's lines; a browser gives the clock
and the first weekday, and a terminal none. The settings the hosts will
report with stages 21, 24 and 33 stay at defaults that change nothing
until then: safe-area insets and the on-screen keyboard's area, how the
user points, and the device, its mode, its fold and its monitors. An
application that knows one appends it itself, as
`.{ .environment = .{ .drag_threshold = 4 } }`, and the gestures follow
it. The native Windows host reads them from the system, the accent from
`DwmGetColorizationColor`, and the native Linux host reads the theme,
contrast, reduced motion, accent and text scale from the XDG desktop
portal and power from UPower and power-profiles-daemon, over D-Bus, the
locale and its reading direction from `LC_ALL`, `LC_MESSAGES` or `LANG`
once at the start, and shows the material where the compositor offers
`ext_background_effect_v1` or KWin's blur, on X11 through
`_KDE_NET_WM_BLUR_BEHIND_REGION` on a 32-bit window; where no portal
answers, they stay at their defaults. The web host reads the theme,
contrast, reduced motion and transparency from the page's media queries,
the locale from `navigator.language`, the direction from the document's,
the text scale from the root's font size over the browser's default, the
window's focus, power from the battery where the browser gives it, and
the accent from the CSS `AccentColor`. `zui_design.Preferences.from`
takes the environment's accent as the design's accent unless the
application's choices name one.

`src/ui/palette.zig`

```zig
const Palette = struct { window: ?zui.Color, panel: zui.Color, text: zui.Color, accent: zui.Color };

fn paletteFor(ui: *const Ui) Palette {
    const environment = ui.environment();
    const dark = environment.theme == .dark;
    const high_contrast = environment.contrast == .high;
    return .{
        .window = if (environment.system_material) null else if (dark) .rgb(0x15161b) else .rgb(0xf4f4f7),
        .panel = if (dark) .rgba(0x20202880) else .rgba(0xffffffcc),
        .text = if (high_contrast) (if (dark) .white else .black) else if (dark) .rgb(0xe0e0ea) else .rgb(0x23232b),
        .accent = environment.accent orelse .rgb(0x5b8cff),
    };
}

fn shouldAnimate(ui: *const Ui) bool {
    const environment = ui.environment();
    return !environment.reduced_motion and environment.power != .saver and environment.window_focused;
}
```

<a id="locale"></a>

### Message catalogs: `zui_locale` · *shipped*

`zui_locale` holds an application's messages in catalogs, one ZON file
per language, and checks them at comptime: a key missing from a
language, an extra one, or a placeholder whose name or type differs from
the base language's is a compile error naming the language, the key and
what differs. Placeholders are typed (`text`, `int`, `number`,
`percent`, `date`, `time` and `datetime`), so a call's arguments are
checked where it is written, and a plural message names the `int` that
chooses its form. Selecting a locale resolves its fallback chain
(`fr-CA`, `fr`, then the base) once, so a message without placeholders
is one index; one with them is written into its key's own buffer, sized
at comptime for the longest result in any language. A catalog for one of
`runtime.locales` is loaded between frames from bytes the application
read: one that fails the check is refused whole and reported in
`messages.diagnostics()`, and a key it lacks falls back alone. The root
takes its `mirrored` from the language shown.

Plurals, numbers and dates are CLDR's, generated into a table for each
locale of its modern coverage, of which only the declared ones are
compiled. A plural message takes the form its language's cardinal or
ordinal rules give its `int`, and one lacking a form they choose, or
having one they never choose, is a compile error naming the count that
needs it. `number`, `percent`, `date`, `time` and `dateTime` write a
value in the locale's digits, symbols and patterns, as `1 234 567,89`
and `7 mars 2026` in French, into a buffer whose size comptime knows,
and `dateNames` gives a date picker the locale's month and weekday names
and its first weekday.

With `pseudo = true` the catalog also declares `en-XA` and `ar-XB`, made
at comptime from the base, to show where a layout fails before any
translation exists. `en-XA` accents each letter, lengthens each message
by 40% of its codepoints with `~` and brackets it, so `Save` reads
`[Šåvé~~]`; text cut short loses its closing bracket, and a
placeholder's result is written as the base's inside the brackets.
`ar-XB` has the same text and reads right to left, so the layout
mirrors. Both take the base's plurals, numbers and dates, and `capacity`
counts the lengthening.

`src/ui/messages.zig`

```zig
const std = @import("std");
const zui_locale = @import("zui_locale");

pub const Messages = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{
        .en = @import("locales/en.zon"),
        .fr = @import("locales/fr.zon"),
        .@"fr-CA" = @import("locales/fr-CA.zon"),
        .ar = @import("locales/ar.zon"),
    },
    .pseudo = true,
    .runtime = .{ .locales = .{.de} },
});

pub fn declareInbox(ui: *Ui, messages: *Messages, inbox: *const Inbox) void {
    messages.follow(ui.environment());
    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .mirrored = messages.mirrored() } });
    defer ui.close();
    ui.text(messages.text(.window_title, .{}), title_style);
    ui.text(messages.text(.unread_messages, .{ .count = inbox.unread }), body_style);
    ui.text(messages.text(.last_sync, .{ .when = inbox.synced }), caption_style);
}

pub fn installTranslation(messages: *Messages, downloaded: []const u8) void {
    messages.load(.de, downloaded) catch |err| std.log.warn("German catalog refused: {t}", .{err});
}

pub fn stressLayout(messages: *Messages, right_to_left: bool) void {
    if (right_to_left) messages.choose(.@"ar-XB") else messages.choose(.@"en-XA");
}

pub fn declareStorageRow(ui: *Ui, messages: *const Messages, share: f64, checked: zui_locale.DateTime) void {
    var share_text: [Messages.number_capacity]u8 = undefined;
    var checked_text: [Messages.date_capacity]u8 = undefined;
    ui.text(messages.percent(share, 1, &share_text), cell_style);
    ui.text(messages.dateTime(checked, .medium, &checked_text), cell_style);
}
```

<a id="drops"></a>

### Dropped files and lifecycle events · *shipped*

Files, links and text dropped onto the window arrive with their drop
position as items, each a path, a link or text, and the host's
`drag_over` events follow them while they are dragged over it. Lifecycle
events cover suspend, resume, background, foreground, a termination
request (Ctrl+C, a closing console, the session ending) and low memory.
The native Windows host reports all of them, and dropped files, without
`drag_over`; the native Linux host reports drops, SIGINT, SIGTERM and
SIGHUP as termination requests, the system sleeping and waking as
suspend and resume, and its windows hidden and seen again as background
and foreground; the terminal host reports Ctrl+C as the key and then a
termination request, and puts the terminal back on SIGTERM, SIGHUP,
SIGINT, SIGQUIT and, with `pub const panic = zui_terminal.panic;`, a
panic; the web host reports dropped links and text, and the page hidden
as background, drawing nothing until it is shown again, as foreground.

`src/ui/system.zig`

```zig
fn handleSystemEvents(app: *App, ui: *Ui) void {
    for (ui.dataDropped()) |drop| {
        const onto_album = app.albumAt(drop.position);
        var items = drop.iterator();
        while (items.next()) |item| switch (item.kind) {
            .path => app.queueImport(item.bytes, onto_album),
            .uri => app.queueDownload(item.bytes, onto_album),
            .grant, .text => {},
        };
    }

    const lifecycle = ui.lifecycle();
    if (lifecycle.contains(.low_memory)) app.thumbnail_cache.shrinkTo(64);
    if (lifecycle.contains(.@"suspend")) app.pauseBackgroundIndexing();
    if (lifecycle.contains(.@"resume")) app.resumeBackgroundIndexing();
    if (lifecycle.contains(.terminate_requested)) app.saveSession();
}
```

<a id="host-requests"></a>

### Requests to the host: cursor and text input · *shipped*

A frame asks the host for things the renderer doesn't handle. The
pointer shape comes from the hot element's `cursor`. The text-input
session comes from `requestTextInput`, which a focused editable calls
each frame with the element it draws as its caret, its text, its
selection, its revision and what it is for, so the host can place the
IME window and an on-screen keyboard can offer the right keys and
predict from the text around the caret; a `password` or `pin` field
sends none of its text. The host's preedit arrives as `ui.composition()`
and its own edits as `ui.textEdits()`, beside `typedText()`. The host
reads the requests with `frame.requests()`. The web host places a hidden
text field over the caret, so the browser's IME composes there and its
committed text reaches the record.

`src/ui/search.zig`

```zig
fn searchField(app: *App, ui: *Ui) void {
    const field: zui.Id = .of("search");
    ui.requestTextInput(.{
        .editable = field,
        .caret = field.child("caret"),
        .text = app.search.slice(),
        .selection = .{ app.search_caret, app.search_caret },
        .revision = app.search_revision,
        .purpose = .search,
        .enter = .search,
    });

    ui.open(.{ .id = field, .focusable = true, .cursor = .text, .layout = .{ .padding = .symmetric(8, 4), .sizing = .{ .width = .fixed(220) } } });
    defer ui.close();
    ui.text(app.search.slice(), .{ .size = 13 });
    if (ui.focused(field)) ui.box(.{ .id = field.child("caret"), .layout = .{ .sizing = .{ .width = .fixed(2), .height = .fixed(16) } }, .decoration = .{ .background = .white } });
}

// in the loop:
const frame = ui.endFrame();
const requests = frame.requests();
host.zuiApply(.main, requests);
```

<a id="semantics"></a>

### Semantics and accessibility actions · *shipped*

With `features.semantics`, an element's `semantics` says what it is to
an assistive technology: a role, a label, a value (text, or a position
in a range), a state (checked, expanded, selected), and the actions it
takes beyond those its flags and gestures already report.
`frame.semantics()` lists every element that declares it, in tree order,
each with its id, its laid-out bounds and the index of the node around
it, its labels copied into the frame. A host bridges the list to the
platform's accessibility API and reports what the screen reader asks as
`action` events; each one is answered by the query of the input it
stands in for, so `invoke` is a `clicked`, `adjust` an `adjusted`,
`scroll` a `manipulation` and a scroll, `show_menu` a `contextRequested`
and `dismiss` a `dismissed`. Every `zui_widgets` control declares its
own. Without the feature, `semantics` is ignored and none of it is
compiled. A host that declares `zuiSemantics` is handed the list with
each frame, on the UI thread, and copies what fits into room it took
when the window opened. the native Windows host bridges it to UI
Automation, so Narrator reads each control's name, role, bounds and
state, hears it change, and acts on it through the control's own
pattern: Toggle on a checkbox, Expand and Collapse on a dropdown or
disclosure, SetValue on a slider, Select on an option, and Invoke on a
button, each arriving as the `action` event that answers it. A scroll
container scrolls by a notch, a page or to a place in its content, as
`SemanticScroll` says where its view lies; a dialog closes as a
`dismiss`; an element's context menu is a `show_menu`; and a heading
tells its `level`. A text field's text reads through its Value pattern
and is typed with the keyboard.

`src/ui/toolbar.zig`

```zig
fn saveButton(app: *App, ui: *Ui) void {
    const save: zui.Id = .of("save");
    ui.open(.{
        .id = save,
        .focusable = true,
        .disabled = !app.dirty,
        .semantics = .{ .role = .button, .label = "Save" },
    });
    defer ui.close();
    ui.text("Save", .{ .size = 13 });
    if (ui.clicked(save)) app.save(); // a click, Enter, or an invoke action
}

fn zoomSlider(app: *App, ui: *Ui) void {
    const zoom: zui.Id = .of("zoom");
    if (ui.adjusted(zoom)) |steps| app.zoom_percent +|= 10 * steps; // arrows, or adjust actions
    ui.box(.{
        .id = zoom,
        .focusable = true,
        .semantics = .{
            .role = .slider,
            .label = "Zoom",
            .value = .{ .range = .{ .value = @floatFromInt(app.zoom_percent), .min = 10, .max = 400, .step = 10 } },
            .actions = .initOne(.adjust),
        },
    });
}

// a host's accessibility bridge, which zui_app calls after endFrame:
pub fn zuiSemantics(host: *MyHost, window: zui.WindowId, nodes: []const zui.SemanticNode) zui.SemanticsDropped {
    return host.bridge(window).copy(nodes); // keep what fits: the nodes go when the call returns
}
// and when the screen reader asks, in the next record:
builder.append(.{ .action = .{ .target = node_id, .action = .invoke } });
```

<a id="title-bar"></a>

### A custom title bar · *shipped*

With `features.chrome_regions`, a window opened with
`.title_bar = .custom` leaves its title bar to you, and
`ui.environment().custom_title_bar` says whether it did. Mark each part
you draw with `chrome`: a `.title_bar`, which the OS drags, maximizes on
a double click and opens the window menu on; `.minimize_button`,
`.maximize_button` and `.close_button`, which the host works when a
press and its release land on them, as the system's own (hovering
maximize shows snap layouts); and `.resize_*` edges and grips.
`frame.chromeRegions()` lists them in tree order, and every interactive
element inside a title bar, a search field or a tab, stays yours as a
`.client` region. `zui_app` hands the list to the host's
`zuiChromeRegions` each frame. The pointer still reaches the caption
buttons, so they show hover and press, but the host ends a press it
works as `pointer_cancel`, so `clicked` comes only from the keyboard and
Narrator: act on it through the host's `minimize`, `toggleMaximized` and
`close`, and each button works once. `ui.environment().window_state`
picks the restore glyph. The native Windows host does all of it, keeping
the system's border, rounded corners and shadow; there `zuiMenus.setBar`
is `error.Unavailable`, so draw your menus in the title bar. The Wayland
host asks the compositor for client-side decorations and hands presses
on the title bar and the edges to it; it draws no border, so declare the
`.resize_*` grips you want resized from. A compositor that insists on
drawing its own title bar, as Hyprland does, gets it, and
`custom_title_bar` is false. On X11 the host asks the window manager for
no decorations through `_MOTIF_WM_HINTS` and hands presses to it through
`_NET_WM_MOVERESIZE`; `custom_title_bar` is true only where the window
manager supports that and frames the window with nothing of its own.

`src/ui/title_bar.zig`

```zig
fn titleBar(app: *App, ui: *Ui) void {
    if (!ui.environment().custom_title_bar) return; // the system draws one
    ui.open(.{ .id = .of("title bar"), .chrome = .title_bar, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) }, .child_alignment = .{ .y = .center } } });
    defer ui.close();
    ui.text("Notes", .{ .size = 12 });
    _ = app.widgets.textField(ui, .of("search"), &app.search, .{ .label = "Search" }); // stays the application's
    const maximized = ui.environment().window_state == .maximized;
    if (captionButton(ui, .of("maximize"), .maximize_button, if (maximized) "Restore" else "Maximize")) app.host.toggleMaximized();
    if (captionButton(ui, .of("close"), .close_button, "Close")) app.host.close();
}

fn captionButton(ui: *Ui, id: zui.Id, kind: zui.ChromeKind, label: []const u8) bool {
    ui.box(.{ .id = id, .chrome = kind, .focusable = true, .semantics = .{ .role = .button, .label = label }, .layout = .{ .sizing = .{ .width = .fixed(46), .height = .grow } } });
    return ui.clicked(id); // the keyboard's or Narrator's; a pointer's is the host's
}

// opening the window:
try zui_app.run(App, init, .{ .title = "Notes", .material = .window, .title_bar = .custom });
```

<a id="loop"></a>

## 03. The frame loop, timing and diagnostics

How a frame starts and ends, how an idle app sleeps, and how limits and
mistakes are reported.

<a id="loop-by-hand"></a>

### The loop by hand · *shipped*

The host fills a `RecordBuilder` with the time, viewport, scale and
events. `beginFrame` applies the record and swaps in the sources. You
declare, `endFrame` lays out and always returns a frame, the renderer
draws it, and the host applies its requests. `release` hands the frame
back, which lets a render thread hold one while the next is declared.
Finally `nextFrame` tells the host whether to draw immediately, at the
next display frame, at a time, or only on the next event.
[zui_app](#zui-app) runs all of this for you.

`src/loop.zig`

```zig
pub fn runLoop(app: *App, ui: *Ui, host: *Host, renderer: *Renderer) !void {
    comptime zui.checkHostAndRenderer(Host, Renderer);

    var events: [256]zui.Event = undefined;
    var text: [1024]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);

    while (host.zuiPoll(.main, &builder)) {
        const record = builder.recordWith(Ui.Deliveries);
        ui.beginFrame(&record, &app.sources);

        declareShell(app, ui);
        renameDialog(app, ui);
        shortcuts(app, ui);

        const frame = ui.endFrame();
        try renderer.zuiSubmit(host.zuiSurface(.main), frame);
        host.zuiApply(.main, frame.requests());
        ui.release(frame);

        runLoader(app, ui, host.zuiWaker());
        host.zuiWait(ui.nextFrame(&app.sources));
    }
}
```

Without sources, the record is `builder.record()`, and `beginFrame` and
`nextFrame` drop the sources argument. A host that can't block uses
`tryBeginFrame`.

<a id="timing"></a>

### Timing, animation and idling at 0% CPU · *shipped*

Each record carries two instants: `ui.now()`, when it was polled, and
`ui.expectedOnScreen()`, when the host's frame clock expects its frame
on screen, or `now` from a host that keeps none. Timers read `now`;
`ui.dt()`, tweens and springs read the instant on screen, so motion is
even however late input was polled. Both are in the record, so they
replay identically. An app animates by asking for frames. `requestFrame`
asks for the next display frame, which a host without a frame clock
gives at once, and `requestFrameAt` schedules a wake-up. When nothing
asks, `nextFrame` returns `.on_event` and the host sleeps until input
arrives or a source publishes. When the platform asks for the window
again, as after it was uncovered, a host appends a `.redraw` event, and
the frame for it is declared and drawn like any other; zui's Linux host
appends it, on Wayland for a configure and on X11 for an `Expose` or a
new size, the terminal host on a resize, which also keeps a 60 Hz frame
clock with each frame inside synchronized output, and the web host for a
resize of the canvas, a page shown again and a restored WebGL context,
whose frame clock is the page's animation frames, and its other hosts do
not yet.

`src/ui/import_progress.zig`

```zig
const Fade = struct { opacity: f32 };

fn importToast(app: *App, ui: *Ui) void {
    const fade = ui.state(.of("import_toast"), Fade);
    const target: f32 = if (app.importing) 1 else 0;
    if (fade.opacity != target) {
        const step = ui.dt() * 4;
        fade.opacity = if (target > fade.opacity) @min(target, fade.opacity + step) else @max(target, fade.opacity - step);
        ui.requestFrame();
    }
    if (fade.opacity == 0) return;

    const alpha: u8 = @intFromFloat(fade.opacity * 255);
    ui.open(.{
        .floating = .{ .attach_to = .root, .anchor = .bottom_right, .attach_point = .bottom_right, .offset = .{ -16, -16 }, .z = 80 },
        .layout = .{ .padding = .all(10) },
        .decoration = .{ .background = .{ .r = 0x26, .g = 0x26, .b = 0x34, .a = alpha }, .corner_radius = .all(6) },
    });
    ui.text("Importing…", .{ .size = 13, .color = .{ .r = 255, .g = 255, .b = 255, .a = alpha } });
    ui.close();
}

fn blinkCaret(ui: *Ui, app: *App) bool {
    ui.requestFrameAt(app.next_caret_blink);
    return app.caret_visible;
}
```

<a id="zui-motion"></a>

### `zui.motion`: tweens and springs · *shipped*

`zui.motion.tween(ui, id, T, target, options)` eases a value toward
`target` over `duration` seconds with an `Easing` (`linear`, or cubic
`ease_in`, `ease_out` and `ease_in_out`) and returns this frame's value.
`zui.motion.spring` follows `target` with a critically damped spring
instead, keeping its velocity when the target moves, which suits a value
chasing a drag. The value is an `f32`, a `[N]f32`, a `zui.Color` (mixed
per sRGB channel, as `Color.mix` and CSS transitions do), a
`zui.ExtendedColor`, or a struct of them; anything else is a compile
error. Each keeps its state in `ui.state`, so the first target it sees
is where it starts, and a target that changes mid-flight starts again
from the current value. While it moves it asks for the next frame, a
`delay` asks for the instant it starts, and at rest it asks for nothing,
so the app still idles. Under the environment's `reduced_motion` it
lands on the target in the frame the target changes. When the state
table is full it reports `.state_slots` and returns the target. They
live in the core, so a widget reaches them through `zui` alone;
`zui_motion` re-exports them under its own name.

A design declares how each kind of change moves in `Design.motion`, and
`zui_design.resolve` copies it into `tokens.motion`: a `TweenOptions`
for `state`, `press`, `check`, `popover_enter`, `popover_exit`,
`dialog_enter`, `dialog_exit`, `toast_exit` and `disclosure`, a
`SpringOptions` for `toggle`, `toast_enter`, `drawer` and `reorder`, and
`press_scale`. `zui_design.default` presses a control to 0.97 over 0.08
s, eases out a change of state over 0.12 s and springs a drawer at 20
radians a second.

`src/ui/import_progress.zig`

```zig
fn importToast(app: *App, ui: *Ui) void {
    const motion = app.tokens.motion;
    // Every tween is called each frame, even while hidden, so none forgets where it was.
    const opacity = zui.motion.tween(ui, .of("import_toast"), f32, if (app.importing) 1 else 0, motion.toast_exit);
    const slide = zui.motion.spring(ui, .of("import_toast slide"), f32, if (app.importing) 0 else 24, motion.toast_enter);
    const background = zui.motion.tween(ui, .of("import_toast color"), zui.Color, if (app.import_failed) .rgb(0x8a2030) else .rgb(0x262634), motion.state);
    if (opacity == 0) return;

    const alpha: u8 = @intFromFloat(opacity * 255);
    ui.open(.{
        .floating = .{ .attach_to = .root, .anchor = .bottom_right, .attach_point = .bottom_right, .offset = .{ -16, -16 + slide }, .z = 80 },
        .layout = .{ .padding = .all(10) },
        .decoration = .{ .background = background, .corner_radius = .all(6) },
    });
    ui.text("Importing…", .{ .size = 13, .color = .{ .r = 255, .g = 255, .b = 255, .a = alpha } });
    ui.close();
}
```

<a id="exit-animations"></a>

### Exit animations · *shipped*

An element declared with `.exit = .{ .seconds = 0.25 }` keeps drawing
for a quarter of a second after the frame it was last declared in, so a
toast or a closed dialog leaves without the app declaring it any longer.
Its ghost is the commands its subtree emitted in that frame, inside the
clip and transforms around it, drawn at the end of its layer; it takes
no space, so what was below it moves up at once, and it is never hit.
`fade` is `.linear` by default, or a cubic `.ease_in`, `.ease_out` or
`.ease_in_out`, which multiply the alpha of every color it draws;
`.none` holds it unchanged, then drops it, asking only for a frame at
that instant. A fade asks for the next frame while it lasts and for
nothing after. The ghost is dropped when its element is declared again,
and every ghost at once under `reduced_motion`. It needs an id, and
`limits.exit_ghost_commands` set to the commands to keep, with up to
`max_text_bytes` of their text; at 0, the default, `exit` is ignored and
costs nothing, so a widget can declare it for every context. A ghost
that does not fit is not drawn, and the frame reports
`.exit_ghost_commands`.

`src/ui/saved_toast.zig`

```zig
pub const Ui = zui.Context(.{ .limits = .{ .exit_ghost_commands = 64 }, .Text = Text });

fn savedToast(app: *App, ui: *Ui) void {
    if (!app.just_saved) return;
    ui.open(.{
        .id = .of("saved_toast"),
        .floating = .{ .attach_to = .root, .anchor = .bottom_right, .attach_point = .bottom_right, .offset = .{ -16, -16 }, .z = 80 },
        .layout = .{ .padding = .all(10) },
        .decoration = .{ .background = .rgb(0x262634), .corner_radius = .all(6) },
        .exit = .{ .seconds = 0.3, .fade = .ease_out },
    });
    defer ui.close();
    ui.text("Saved", .{ .size = 13, .color = .white });
}
```

<a id="zui-color"></a>

### `zui_color`: color spaces and palettes · *shipped*

`zui_color` builds palettes from a few colors, at comptime, so a theme's
shades are constants. `Oklab`, `Oklch` and `Hsl` convert to and from
`zui.Color` (`fromColor`, `toColor`), and `Oklab` and `Oklch` to and
from a linear `zui.ExtendedColor` as well, each with a straight `alpha`.
OKLab is where equal distances look equally different, so
`zui_color.mix(from, to, amount)` mixes in it and its middle is neither
muddy nor too dark; `mixOklch` keeps the chroma and takes the shorter
way around the hue circle. `ramp(steps, from, to)` gives evenly spaced
colors from one to the other, both ends included.
`shiftLightness(color, change)` and `withLightness(color, lightness)`
move a color's OKLCH lightness for a hovered or pressed shade, and
`lightnessScale(steps, color, darkest, lightest)` gives a tonal scale of
its hue. A color sRGB cannot show is brought in by reducing its chroma,
keeping its lightness and hue, rather than by clipping each channel;
`Oklch.toLinearInGamut` does it in linear light, `isInGamut` says
whether linear sRGB needs it, `colorOfLinear` encodes linear sRGB as a
`zui.Color`, and `linear_of_byte` decodes a channel's byte. `zui_design`
takes its color math from these. `Hsl` follows CSS's `hsl()`. A ramp or
scale of fewer than two steps is a compile error.

`src/theme/palette.zig`

```zig
const zui_color = @import("zui_color");

pub const accent: zui.Color = .rgb(0x3366ff);
pub const accent_hovered = zui_color.shiftLightness(accent, 0.06);
pub const accent_pressed = zui_color.shiftLightness(accent, -0.08);
pub const surfaces = zui_color.ramp(5, .rgb(0x15151c), .rgb(0x3a3a48));
pub const accent_tones = zui_color.lightnessScale(10, accent, 0.25, 0.97);
pub const warning: zui.Color = (zui_color.Oklch{ .lightness = 0.8, .chroma = 0.16, .hue_degrees = 85 }).toColor();
pub const focus_ring = zui_color.mix(accent, .white, 0.35);
```

<a id="diagnostics"></a>

### Limits that fail softly: diagnostics · *shipped*

Every limit fails the same way. zui keeps and draws what fits, and
records in `frame.diagnostics` which limit was exceeded, how much the
frame needed, and the first element dropped. Duplicate ids, unbalanced
trees and publishes refused by full sources are reported here too. Apps
that would rather stop call `check()`.

`src/loop.zig`

```zig
const log = std.log.scoped(.darkroom);

fn reportDiagnostics(frame: *const Ui.Frame) void {
    const diagnostics = frame.diagnostics;
    if (diagnostics.ok()) return;

    var exceeded = diagnostics.exceeded.iterator();
    while (exceeded.next()) |limit| {
        log.warn("limits.{t} was too small: this frame needed {d}", .{ limit, diagnostics.needed.get(limit) });
    }
    if (diagnostics.duplicate_ids > 0) log.warn("{d} duplicate ids", .{diagnostics.duplicate_ids});
    if (diagnostics.refused_publishes > 0) log.warn("source `{s}` is full", .{diagnostics.first_refusing_source});
}

fn strictFrame(ui: *Ui) !*const Ui.Frame {
    const frame = ui.endFrame();
    try frame.diagnostics.check();
    return frame;
}
```

<a id="queries"></a>

### Frame queries · *shipped*

Layout results from the previous frame are available while you declare:
an element's rectangle, the pointer in an element's local coordinates,
the viewport, and the primary pointer. This is how a canvas maps clicks
to cells or a widget sizes a popup.

`src/ui/viewer.zig`

```zig
fn cropOverlay(app: *App, ui: *Ui) void {
    const image_rect = ui.rectOf(.of("full_image")) orelse return;
    if (ui.pointerLocal(.of("full_image"))) |local| {
        app.crop.hover = .{ local[0] / image_rect.width, local[1] / image_rect.height };
    }

    const viewport = ui.viewport();
    app.columns = @max(2, @as(usize, @intFromFloat(viewport[0] / 220)));
}
```

After `endFrame`, the frame has its own `rectOf`, `commands()` and
`elementCount()`, and `inspect(index)` reports everything it kept of one
element, in declaration order from the root at 0: its id and debug name,
parent, laid-out rectangle, flags, layout, decoration, effects, floating
and its text, image or custom content. That is enough to build your own
inspector or a debug overlay.

`src/debug/outline.zig`

```zig
fn outlineHovered(frame: *const Ui.Frame, pointer: [2]f32) ?zui.Rect {
    var hovered: ?zui.Rect = null;
    for (0..frame.elementCount()) |index| {
        const element = frame.inspect(@intCast(index));
        if (element.content != .none and element.rect.contains(pointer)) hovered = element.rect;
    }
    return hovered;
}
```

<a id="sweeps"></a>

### Safety sweeps · *shipped*

`frame.sweep()` checks what every laid-out frame must keep: sizes and
positions finite and not negative, child lists that agree with their
parents, free space and overflow shared as the sizing rules say,
children starting inside their parent's content box, and commands in
nondecreasing layers with balanced clips. It returns the first invariant
broken, as a `zui.SweepFailure` naming the invariant and the element or
command, or null. With `features.safety_sweeps`, on by default in Debug
and ReleaseSafe, `endFrame` sweeps every frame and panics on a failure,
naming the frame and the element, so a layout bug stops where it happens
instead of drawing wrong.

`src/tests/layout_test.zig`

```zig
test "the album grid keeps every layout invariant at any width" {
    var ui = try Ui.init(std.testing.allocator, std.testing.io, &fonts);
    defer ui.deinit(std.testing.allocator);
    for ([_]f32{ 1, 320, 800, 2560 }) |width| {
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ width, 900 } } });
        albumGrid(&ui, &app);
        const frame = ui.endFrame();
        defer ui.release(frame);
        try std.testing.expectEqual(null, frame.sweep());
    }
}
```

<a id="compile-errors"></a>

### Features and compile errors · *shipped*

`Config.features` turns capabilities on or off. A feature that is off
generates no code and no memory, and calling its API fails to compile
with a message naming the field to set. The same discipline runs through
every contract. Each message below is pinned by a compile-error test.

`src/main.zig`

```zig
const zui_tracy = @import("zui_tracy");

pub const Ui = zui.Context(.{
    .Text = Fonts,
    .features = .{
        .gestures = false,
        .safety_sweeps = false,
        .Tracer = zui_tracy.Tracer,
    },
});
```

Some of the messages you'll see:

```text
error: zui: manipulation() needs Config.features.gestures = true
error: zui: wrapChildren() needs Config.features.flex_wrap = true
error: zui: limits.state_slots must be a power of two, got 1000
error: zui: text_unknown_declaration.Text declares unknown `zui_threadsafe`
error: zui: state type state_type_too_large.History is 80 bytes, but a state slot holds at most 64; store an index into your own storage instead
error: zui: host_and_renderer_share_no_surface.Host and host_and_renderer_share_no_surface.Renderer share no surface kind: the host gives .x11, the renderer draws into .win32, .wayland
error: zui: sources_unknown_declaration.AppSources.quotes declares unknown `zuiPendng`
error: zui_async: Stream capacity must be a power of two, got 100
error: zui_widgets: slider needs a pointer to an integer or float, got *bool
error: no field named 'volum' in struct 'zui_reflect.FieldOptionsOf(reflect_misspelled_option.Settings)'
```

<a id="async"></a>

## 04. Sources and `zui_async`

Getting data from other threads into an immediate-mode UI without locks
in declaration. Producers publish from any thread, `beginFrame` swaps
each source once, declaration reads a stable view, and a loader starts
work for what the UI asked for. Every source is checked under
ThreadSanitizer by `expectSourceConforms`.

<a id="sources"></a>

### Declaring sources · *shipped*

`Config.Sources` is a struct whose fields are sources. Each is named by
field in `ui.source(.field)`, and that field name also appears in
diagnostics when a source fills up. `framesSinceRead` tells a loader
whether anyone is still watching. It counts frames rather than time, so
a sleeping UI never looks abandoned.

`src/sources.zig`

```zig
const zui_async = @import("zui_async");

pub const AppSources = struct {
    battery: zui_async.Latest(f32) = .{},
    import_log: zui_async.Stream(ImportEvent, .{ .capacity = 256, .producers = .many }) = .{},
    library_scan: LibraryScan = .{},
    thumbnails: Thumbnails = .{},
    theme_files: zui_async.Stream(zui.FileChange, .{ .capacity = 32 }) = .{},
};

pub const LibraryScan = zui_async.Task(ScanError!*const Library, .{ .Progress = f32 });
pub const Thumbnails = zui_async.KeyedLoads(u64, DecodeError!Texture, .{
    .capacity = 256,
    .owns_resources = true,
    .unread_frames_before_release = 120,
});
```

<a id="latest"></a>

### `Latest`: the newest value only · *shipped*

A triple buffer for state where only the newest value matters, such as
battery level, sync state or a download rate. A publish never waits.
`publish` returns whether the host needs waking, so a hundred publishes
between frames cost one wake.

`src/power_monitor.zig`

```zig
fn powerMonitor(sources: *AppSources, waker: zui.Waker, io: std.Io) void {
    while (true) {
        const level = readBatteryLevel() catch continue;
        waker.wakeIf(sources.battery.publish(level));
        sleepSeconds(io, 30) catch return;
    }
}

fn batteryIndicator(ui: *Ui) void {
    const battery = ui.source(.battery);
    const level = battery.get() orelse return;
    var buffer: [8]u8 = undefined;
    ui.text(std.fmt.bufPrint(&buffer, "{d:.0}%", .{level * 100}) catch "", .{
        .size = 12,
        .color = if (level < 0.15) .rgb(0xff6b6b) else .rgb(0x9a9aae),
    });
    if (battery.changed()) ui.requestFrame();
}
```

<a id="stream"></a>

### `Stream`: every item, in order · *shipped*

A bounded ring for messages and log lines. Each frame sees the items
published since the last swap, read in place. When it's full, `publish`
refuses with `error.Full` rather than waiting, the item stays with its
producer, and the refusal shows up in diagnostics.

`src/importer.zig`

```zig
fn importWorker(sources: *AppSources, waker: zui.Waker, paths: []const []const u8) void {
    for (paths) |path| {
        const event: ImportEvent = if (importOne(path)) |photo| .{ .imported = photo.id } else |err| .{ .failed = .{ .path = path, .reason = err } };
        waker.wakeIf(sources.import_log.publish(event) catch .already_pending);
    }
}

fn importLog(app: *App, ui: *Ui) void {
    var events = ui.source(.import_log).items();
    while (events.next()) |event| switch (event.*) {
        .imported => |photo_id| app.recent_imports.append(photo_id),
        .failed => |failure| app.import_errors.append(failure),
    };
}
```

<a id="task"></a>

### `Task`: one piece of work with a status · *shipped*

One run at a time, with optional progress. The UI switches on a `Status`
union: `idle`, `running` (carrying the progress value), `ready`,
`failed` and `canceled`. `failed` exists only when the result can fail
with something other than `Canceled`, so an infallible task has no prong
to handle. `publishing` adapts a plain function into a producer for
`Io.Group.async`.

`src/library.zig`

```zig
fn scanLibrary(io: std.Io, root: []const u8) ScanError!*const Library {
    return Library.scan(io, root);
}

fn startScanIfNeeded(app: *App, io: std.Io) void {
    if (!app.wants_rescan) return;
    if (app.sources.library_scan.begin(app.waker)) |run| {
        app.work.async(io, LibraryScan.publishing(scanLibrary), .{ run, .{ io, app.library_root } });
        app.wants_rescan = false;
    } else |_| {}
}

fn libraryStatus(app: *App, ui: *Ui) void {
    switch (ui.source(.library_scan).status()) {
        .idle => {},
        .running => |fraction| progressBar(ui, fraction, "Scanning library…"),
        .ready => |library| app.library = library,
        .failed => |err| errorBanner(ui, "Couldn't scan the library", @errorName(err)),
        .canceled => {},
    }
}
```

<a id="keyed-loads"></a>

### `KeyedLoads` and the loader · *shipped*

This source handles many loads driven by what the UI asks for.
Declaration calls `get(key)`, which records demand and returns a status,
and starts nothing. After `endFrame`, the loader takes the wanted keys
from `toStart` and starts their work. Keys that stop being read are
abandoned, and with `owns_resources` their results come back through
`toRelease` to free. Scroll a grid of 10,000 photos and only the visible
thumbnails load. The UI thread never waits.

`src/thumbnails.zig`

```zig
fn thumbnail(app: *App, ui: *Ui, photo: *const Photo) void {
    const element: zui.Element = .{ .layout = .{ .sizing = .{ .width = .fixed(200), .height = .fixed(150) } } };
    switch (ui.source(.thumbnails).get(photo.id)) {
        .ready => |texture| ui.image(.{ .handle = texture }, element),
        .failed => ui.box(.{ .layout = element.layout, .decoration = .{ .background = .rgb(0x3a2020) } }),
        .idle, .running, .canceled => ui.box(.{ .layout = element.layout, .decoration = .{ .background = .rgb(0x23232d) } }),
    }
    _ = app;
}

fn decodeThumbnail(load: Thumbnails.Load, io: std.Io, library: *const Library) void {
    if (load.abandoned()) return load.finish(error.Canceled);
    load.finish(library.decodeThumbnail(io, load.key, .{ 200, 150 }));
}

pub fn runLoader(app: *App, ui: *const Ui, io: std.Io) void {
    var to_start = app.sources.thumbnails.toStart(app.waker);
    while (to_start.next()) |load| app.work.async(io, decodeThumbnail, .{ load, io, app.library });

    var to_release = app.sources.thumbnails.toRelease();
    while (to_release.next()) |released| if (released) |texture| texture.unload() else |_| {};

    if (ui.framesSinceRead(.library_scan) > 600) app.sources.library_scan.abandon();
}
```

The tour loads its thumbnail grid this way, and idles at about 0.2% of a
core on the native host.

<a id="file-watch"></a>

### Watching files · *shipped*

File watching is a host service. A host that offers it declares
`zuiFileWatch`, and you point it at any source that takes
`zui.FileChange`. the native hosts'`zig build theme` restyles its window
a few milliseconds after the theme file is saved.

`src/theme.zig`

```zig
pub fn init(app: *App, start: zui_app.Start(App)) !void {
    if (@hasDecl(App.Host, "zuiFileWatch")) {
        try App.Host.zuiFileWatch.watch(start.host, "themes", .of(&app.sources.theme_files));
    }
}

fn reloadThemeOnSave(app: *App, ui: *Ui) void {
    var changes = ui.source(.theme_files).items();
    while (changes.next()) |change| switch (change.kind) {
        .modified, .added, .renamed_to => if (std.mem.endsWith(u8, change.path.slice(), ".theme")) app.reloadTheme(change.path.slice()),
        .rescan => app.reloadTheme(app.theme_path),
        else => {},
    };
}
```

<a id="services"></a>

### Host services · *shipped*

Services are what the system does for an application: the clipboard,
notifications, file dialogs, opening a URL, menus. Each is an optional
host declaration with a checked shape. They are work, so declaration
only asks, with `ui.call`, and `zui_app` carries the call out once the
frame has ended. Set `limits.max_service_calls` to the most one frame
makes; at 0, the default, `call` is compiled out. Each call has a
request of its own, and its answer is published into the source you
name, or dropped for `null`; a service the host refuses or lacks answers
`.failed`. A replay sees what the user chose without opening a dialog.
Code that runs between frames, as `zuiLoader`, calls a service itself
through `zui_app.ServicesOf(Host)`, whose `has_*` guards are known at
compile time. the native Windows host reads and writes the clipboard,
opens URLs, refusing paths and `file:` URLs, shows notifications as
toasts, shows the shell's file dialogs, answering the paths chosen, and
shows Windows' own context menus and menu bars, answering the item
chosen. The native Linux host reads and writes the clipboard through the
compositor's selection, shows notifications through the desktop's
notification daemon, shows the desktop portal's file dialogs and hands
URLs to the portal; Wayland has no native menus, so it declares none.
The web host reads and writes the clipboard through the page's
`navigator.clipboard`, a read answered once the page has it, and opens
URLs in a new tab, refusing what `zui.isOpenableUrl` refuses. the native
hosts'`zig build services` calls every one of them from a button and
shows each answer beside it. The tour does the same for Berthline's
*Copy IMO*, *Copy summary*, *Export shift report* and Manifests'
*Import*: a page asks while it declares, the tour's `zuiLoader` calls
the service, and the answer reaches the page through the tour's sources;
on a host without the service, a toast says so.

`src/app.zig`

```zig
const AppSources = struct { replies: zui_async.Stream(zui.ServiceReply(16 * 1024), .{ .capacity = 8 }) = .{} };
pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .limits = .{ .max_service_calls = 4 }, .Sources = AppSources }));
const rename: zui.MenuItemId = @enumFromInt(1);
const reveal: zui.MenuItemId = @enumFromInt(2);

pub fn zuiDeclare(app: *App, ui: *Ui) void {
    if (app.widgets.button(ui, .of("copy"), "Copy link", .{})) _ = ui.call(.{ .write_clipboard = app.link }, null);
    if (app.widgets.button(ui, .of("visit"), "Visit", .{})) _ = ui.call(.{ .open_url = app.link }, null);
    if (ui.chordPressed(.{ .key = .v, .modifiers = .{ .control = true } })) app.paste = ui.call(.read_clipboard, .replies);
    if (ui.contextRequested(.of("photo"))) if (ui.primaryPointer()) |pointer| {
        const items = [_]zui.MenuItem{ .{ .id = rename, .label = "Rename", .shortcut = .{ .key = .f2 } }, .separator, .{ .id = reveal, .label = "Show in folder" } };
        app.photo_menu = ui.call(.{ .show_popup_menu = .{ .items = &items, .position = pointer.position } }, .replies);
    };
    var replies = ui.source(.replies).items();
    while (replies.next()) |reply| {
        if (reply.request == app.paste and reply.kind == .clipboard_text) app.insert(reply.text());
        if (reply.request == app.photo_menu and reply.kind == .menu_item_chosen and reply.menu_item == rename) app.beginRename();
    }
}
```

<a id="modules"></a>

## 05. Widgets, the inspector and `zui_app`

Optional modules built only on the public API. Each one is a separate
import.

<a id="widgets"></a>

### `zui_widgets` · *shipped*

Button, checkbox, slider (for any integer or float, with step snapping
and keyboard control), single-line text field with caret and IME
support, dropdown (from a list of labels or straight from an enum),
disclosure, labeled row and labels. Each takes the context and an id and
returns what changed this frame.

`src/ui/settings.zig`

```zig
const zui_widgets = @import("zui_widgets");

pub var tokens: zui.design.Tokens(Ui, void) = .{};
pub const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &tokens } };

pub const Settings = struct {
    grid_columns: u8 = 5,
    thumbnail_quality: Quality = .balanced,
    show_hidden: bool = false,
    export_scale: f32 = 1,
    library_name: zui_widgets.EditableText,
    library_name_buffer: [64]u8 = undefined,

    pub const Quality = enum { fast, balanced, sharp };
};

fn settingsPanel(app: *App, ui: *Ui) void {
    const settings = &app.settings;
    ui.open(.{ .id = .of("settings"), .layout = .{ .direction = .top_to_bottom, .padding = .all(16), .child_gap = 10, .sizing = .{ .width = .fixed(420) } } });
    defer ui.close();

    widgets.labeledRow(ui, "Library name");
    const name = widgets.textField(ui, .of("library_name"), &settings.library_name, .{ .placeholder = "My photos" });
    ui.close();
    if (name.submitted) app.renameLibrary(settings.library_name.slice());

    widgets.labeledRow(ui, "Columns");
    if (widgets.slider(ui, .of("columns"), &settings.grid_columns, .{ .min = 2, .max = 10 })) app.columns = settings.grid_columns;
    ui.close();

    widgets.labeledRow(ui, "Thumbnails");
    if (widgets.dropdownEnum(ui, .of("quality"), &settings.thumbnail_quality, .{})) app.invalidateThumbnails();
    ui.close();

    _ = widgets.checkbox(ui, .of("show_hidden"), "Show hidden files", &settings.show_hidden, .{});

    if (widgets.disclosure(ui, .of("export_section"), "Export", &app.export_open)) {}
    if (app.export_open) {
        widgets.labeledRow(ui, "Scale");
        _ = widgets.slider(ui, .of("export_scale"), &settings.export_scale, .{ .min = 0.25, .max = 4, .step = 0.25 });
        ui.close();
    }

    if (widgets.button(ui, .of("save_settings"), "Save", .{ .disabled = !app.settings_dirty })) app.saveSettings();
}
```

`labeledRow` opens a row that you close yourself after declaring the
control. That's flexible, but it's an easy thing to forget, and an
unbalanced tree is caught only at the end of the frame.

<a id="widget-containers"></a>

### Containers and navigation · *shipped*

Cards at the raised elevation, which can act as buttons; dividers with
an inset or a label; scroll areas whose scrollbar is thin at rest,
widens under the pointer and fades when scrolling stops, or stays where
the user's system keeps scroll bars shown; group boxes of settings rows;
tabs over an enum, underlined or in a pill groove; a sidebar's
navigation list with section headings, counts and shortcuts, its rows a
density's `xs` spacing tier apart; and breadcrumbs that return the crumb
chosen, past four folding the middle ones into a menu. The arrow keys
move the selection of tabs and the list, and a focused scroll area
scrolls with the arrows, Page Up and Down, Home and End.

`src/ui/library.zig`

```zig
const places = [_]zui_widgets.NavigationItem{
    .{ .label = "Library", .heading = true },
    .{ .label = "All photos", .count = "2,481", .shortcut = "Ctrl+1" },
    .{ .label = "Favorites", .shortcut = "Ctrl+2" },
};

const Tab = enum { photos, albums, settings };

fn library(app: *App, ui: *Ui) void {
    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 16 } });
    defer ui.close();
    _ = widgets.navigationList(ui, .of("places"), &places, &app.place, .{ .label = "Places" });
    widgets.divider(ui, .{ .axis = .vertical });

    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 12 } });
    defer ui.close();
    if (widgets.breadcrumbs(ui, .of("path"), app.path(), .{ .label = "Location" })) |depth| app.goUp(depth);
    _ = widgets.tabs(ui, .of("tabs"), &app.tab, .{});

    const albums = widgets.scrollArea(ui, .of("albums"), .{ .child_gap = 12 });
    defer albums.end(ui);
    for (app.albums, 0..) |album, index| {
        if (widgets.card(ui, .indexed("album", index), .{ .interactive = true, .label = album.name })) app.openAlbum(index);
        widgets.cardTitle(ui, album.name);
        widgets.cardBody(ui, album.summary);
        ui.close();
    }
}
```

A card closes with `ui.close()`; a scroll area and a group box close
with `end` on what they return, which draws the scrollbar or the
description after the content. A table of your own reuses the scrollbar
with `widgets.scrollbar(ui, table_id, rows_id, .y, .{})`, and
`.{ .shown = .always }` keeps it shown while the content does not fit,
whatever the setting.

<a id="widget-inputs"></a>

### Inputs · *shipped*

Radio groups and segmented controls over an enum, a number stepper over
any integer or float, a search field with its shortcut and a clear
button, filter chips and closable tags, and switches beside the
checkbox, the slider, the text field and the dropdown. The arrow keys
move a radio group's or a segmented control's choice and the focus with
it; a number stepper steps with Up and Down, repeats while a button is
held, takes typed digits and scrubs when its value is dragged sideways;
Escape clears a search field and a second Escape leaves it. A text field
shows its label above it, its help or its error below it, an icon at its
start and a unit at its end; while focused it holds the host's
text-input session, so it applies the input method's and the on-screen
keyboard's edits and draws the text being composed, underlined, at the
caret, and its `purpose` chooses the keyboard, a `password` keeping its
text from the input method; a dragged slider shows its value in a bubble
and may tick each step; the dropdown checks its selected option. Tabs,
segmented controls, radio groups and enum dropdowns label each of the
enum's tags from its identifier, or from `.labels`, a
`zui_widgets.TagLabels(Enum)` with a field for every tag, so a
translation of each comes from a catalog and a tag left without one is a
compile error.

`src/ui/booking.zig`

```zig
const Room = enum { cabin, lodge, treehouse };

fn booking(app: *App, ui: *Ui) void {
    if (ui.chordPressed(.{ .key = .k, .modifiers = .{ .control = true } })) ui.requestFocus(.of("search"));
    if (widgets.searchField(ui, .of("search"), &app.query, .{ .shortcut = "Ctrl K" }).changed) app.refilter();
    if (widgets.chip(ui, .of("sea_view"), "Sea view", .{ .selected = &app.sea_view }).toggled) app.refilter();
    _ = widgets.segmented(ui, .of("listing"), &app.listing, .{
        .label = app.messages.text(.show_as, .{}),
        .labels = .{ .grid = app.messages.text(.listing_grid, .{}), .list = app.messages.text(.listing_list, .{}) },
    });
    _ = widgets.radioGroup(ui, .of("room"), &app.room, .{ .label = "Room", .direction = .left_to_right });
    _ = widgets.slider(ui, .of("budget"), &app.budget, .{ .min = 40, .max = 240, .step = 20, .ticks = true });

    const stay = widgets.groupBox(ui, .of("stay"), "Stay", .{});
    widgets.labeledRow(ui, "Nights");
    _ = widgets.numberStepper(ui, .of("nights"), &app.nights, .{ .min = 1, .max = 30, .unit = "nights", .label = "Nights" });
    ui.close();
    widgets.labeledRowWith(ui, "Breakfast", .{ .description = "Served from 7 to 10.", .divider_above = true });
    _ = widgets.toggle(ui, .of("breakfast"), "", &app.breakfast, .{ .label = "Breakfast" });
    ui.close();
    stay.end(ui);

    _ = widgets.textField(ui, .of("email"), &app.email, .{
        .label = "Email",
        .show_label = true,
        .help = "We send the receipt here.",
        .error_message = if (app.emailValid()) "" else "Enter a whole address.",
        .purpose = .email,
    });
}
```

The captain portal's *Request a berth* page is a form like it: her
arrival, her tugs in a number stepper, her services, and a contact that
says what is wrong until it is a whole address.

<a id="widget-actions"></a>

### Buttons, links, labels and icons · *shipped*

A button takes a size, `small`, `medium` or `large`, which sets its
height and its label's type, and a leading icon; a pressed button
shrinks through the design's press motion. An icon button is a square of
its size, its accessible label required. A link returns true when
followed and leaves opening the address to the host's `open_url`
service. `labelWith` draws text in any type role and tone, and a
disclosure's chevron turns as it opens. Icons come from the design's
icon font through the skin's `zuiIcon`; under a design without one, a
widget's own chevrons fall back to text, and any other icon is not drawn
and is counted in `Diagnostics.missing_icons`.

`src/ui/toolbar.zig`

```zig
fn toolbar(app: *App, ui: *Ui) void {
    widgets.labelWith(ui, "Your booking", .{ .role = .title });
    widgets.labelWith(ui, "Saved 2 minutes ago", .{ .role = .caption, .tone = .muted });
    if (widgets.iconButton(ui, .of("close"), .close, .{ .label = "Close", .size = .small })) app.closePanel();
    if (widgets.button(ui, .of("book"), "Book", .{ .size = .large, .leading_icon = .check })) app.book();
    if (widgets.link(ui, .of("policy"), "Cancellation policy", policy_url)) app.services.open_url(policy_url) catch {};
}
```

<a id="widget-overlays"></a>

### Overlays · *shipped*

Tooltips, menus, context menus, popovers, dialogs and toasts. A tooltip
shows after half a second of hover, at once on keyboard focus, and an
icon button shows its label as one. A menu opens from its anchor or, as
a context menu, at the pointer on a right click, a long press or the
menu key; its items take shortcuts, icons, checks and the danger colors,
the arrows, Home and End move through them, and a letter jumps to the
next that starts with it. A popover opens on its side of its anchor and
flips to stay inside the window, and can be pinned beside a page that
still takes the pointer. A dialog stands over a scrim, keeps Tab inside
it and gives focus back to what opened it. An overlay opened inside
another, such as a dropdown's list in a popover, floats above it, and a
click on the one beneath closes the list first. Toasts wait in a queue
in storage you own, show for five seconds unless hovered, and offer an
action such as Undo. Each enters and leaves through the design's motion,
at once under reduced motion, and a timer asks an idle application only
for a frame at its deadline.

`src/ui/board.zig`

```zig
fn board(app: *App, ui: *Ui) void {
    _ = widgets.button(ui, .of("more"), "More", .{ .variant = .tertiary });
    widgets.tooltip(ui, .of("more"), "Actions for this board", .{});
    if (widgets.menu(ui, .of("more.menu"), .of("more"), &app.more_open, .{ .label = "Board" })) |more| {
        if (more.item(ui, "Copy link", .{ .shortcut = "Ctrl+L" })) app.copyLink();
        if (more.item(ui, "Follow", .{ .checked = app.following })) app.following = !app.following;
        more.separator(ui);
        if (more.item(ui, "Delete board", .{ .danger = true })) app.confirming_delete = true;
        more.end(ui);
    }

    _ = widgets.button(ui, .of("filters"), "Filters", .{ .variant = .secondary });
    if (widgets.popover(ui, .of("filters.panel"), .of("filters"), &app.filters_open, .{ .label = "Filters" })) |filters| {
        _ = widgets.checkbox(ui, .of("unread"), "Unread only", &app.unread_only, .{});
        _ = widgets.dropdownEnum(ui, .of("sort"), &app.sort, .{ .label = "Sort by" });
        filters.end(ui);
    }

    if (widgets.dialog(ui, .of("delete"), &app.confirming_delete, .{ .title = "Delete the board?", .description = "Its 40 cards go too.", .initial_focus = .of("delete.cancel") })) |confirm| {
        confirm.actions(ui);
        if (widgets.button(ui, .of("delete.cancel"), "Cancel", .{ .variant = .secondary })) app.confirming_delete = false;
        if (widgets.button(ui, .of("delete.confirm"), "Delete", .{ .variant = .danger })) {
            app.deleteBoard();
            app.confirming_delete = false;
            _ = app.notices.push(.{ .message = "Board deleted", .action = "Undo", .tag = app.board_id });
        }
        ui.close();
        confirm.end(ui);
    }
    if (widgets.toasts(ui, .of("notices"), &app.notices)) |board_id| app.restoreBoard(board_id);
}
```

The tour's Handbook has a menu, a context menu on each procedure and a
popover; its Schedule asks *Clear to approach* in a dialog and answers
with a toast whose Undo withdraws the clearance.

<a id="widget-feedback"></a>

### Feedback and media · *shipped*

Banners, badges, readouts, spinners, skeletons, progress bars and empty
states tell the user how things stand; avatars and async images show who
and what. A banner spans the page in its tone's container with an icon,
a title, one action and a close button, and is announced as it appears.
A badge is a label or a count in a pill, past 99 shown as "99+", or a
dot over a corner. A readout is a live value that never moves what is
beside it: in a slot as wide as the widest text its format can make, in
tabular figures, at the slot's end with its unit after it, showing a
fixed overflow text for a value too wide, and changing at most four
times a second. A spinner turns, a skeleton shimmers where content will
be, and an indeterminate progress bar slides; under reduced motion each
holds still and asks for no frame. An avatar without its picture shows
the initials of a name on the container of the category the name falls
in, one of eight hues of `Tokens.categories`, so a name has the same
colors wherever it is drawn, each meeting its text's contrast in every
scheme. An async image takes any status with a `ready` image, such as a
source's, shimmers while it loads, fades in, and shows a broken image
once it fails.

`src/ui/inbox.zig`

```zig
fn inbox(app: *App, ui: *Ui) void {
    if (app.offline) {
        const shown = widgets.banner(ui, .of("offline"), .{ .tone = .warning, .title = "You are offline", .message = "Replies are kept here and sent when you reconnect.", .action = "Retry", .dismissible = true });
        if (shown.acted) app.reconnect();
        if (shown.dismissed) app.offline = false;
    }
    widgets.badgeCount(ui, .of("unread"), app.unread, .{ .tone = .accent, .label = "Unread" });
    widgets.readout(ui, .of("download_rate"), .{ .widest = "9999.9", .unit = "KB/s", .overflow = "9999+", .label = "Download rate" }, "{d:.1}", .{app.download_kilobytes_per_second});
    if (app.syncing) widgets.spinner(ui, .of("syncing"), .{ .size = .small, .label = "Syncing" });
    widgets.progressBar(ui, .of("upload"), app.upload_fraction, .{ .label = "Uploading" });

    for (app.threads, 0..) |thread, index| {
        widgets.avatar(ui, .indexed("sender", index), .{ .name = thread.sender, .image = app.portraits.get(thread.sender), .presence = thread.presence });
        widgets.asyncImage(ui, .indexed("preview", index), ui.source(.previews).get(index), .{ .aspect = 4.0 / 3.0, .label = thread.subject });
    }
    widgets.avatarStack(ui, .of("people"), app.participants, .{ .label = "In this thread" });
    if (app.threads.len == 0) {
        if (widgets.emptyState(ui, .of("no_mail"), .{ .icon = .search, .title = "No messages", .message = "Mail you receive shows up here.", .action = "Compose" })) app.compose();
    }
}
```

The tour's title bar counts the berth requests waiting in a badge and
puts the user's initials in an avatar, a vessel's page puts her operator
in one, and the Dashboard warns of the forecast wind in a banner;
Inspections shows a gate photo decoding with its progress, and a
vessel's Papers load behind skeletons. The tour's status bar ends in
three readouts, the loop's state, the last frame's time and the frames
of the last second, which open its performance panel.

<a id="widget-data"></a>

### Tables, trees and split panes · *shipped*

`zui_widgets_data` holds the components of data-heavy tools, drawn
through any `zui_widgets.Widgets` and styled by its skin. A table
declares only the rows in view, so a million rows cost what a hundred
do: its header stays put as they scroll, a click on a column's title
sorts by it, its handles resize the columns, and numeric cells sit at
their trailing edge. A click selects a row, Ctrl-click adds one to the
selection or takes it away, Shift-click selects the rows from the last
one clicked, and a double click activates a row as Enter does. Rows are
a slice or anything with `count()` and `row(index)`, made as they are
asked for. A tree opens and closes its rows by their chevrons or the
arrow keys, and marks the branch the keyboard is in. A split pane's
divider drags, or moves by 16 with the arrows, each pane kept to its
least size. Selections and expanded nodes are `KeySet`s over storage you
own, which refuse a key past their capacity. A table that asks for
`alternate_rows` draws every second row on `surface_alternate`, and a
toolbar and a status bar stand on `surface_chrome`, the window's chrome.

`src/ui/library.zig`

```zig
const photo_columns = [_]zui_widgets_data.Column(Photo){
    .{ .title = "Name", .text = Photo.fileName },
    .{ .title = "Taken", .text = Photo.takenOn, .width = 120 },
    .{ .title = "Size", .text = Photo.formattedSize, .width = 88, .numeric = true },
};

fn library(app: *App, ui: *Ui) void {
    const data = zui_widgets_data.of(app.widgets);
    const panes = data.splitPane(ui, .of("library"), &app.sidebar_width, .{ .least_pane_size = 200, .label = "Sidebar width" });
    const albums = data.tree(ui, .of("albums"), Album, app.albums, .{
        .expanded = &app.open_albums,
        .selection = &app.chosen_album,
        .label = Album.name,
        .children = Album.subalbums,
        .key = Album.id,
        .accessible_label = "Albums",
    });
    if (albums.selection_changed) app.showChosenAlbum();
    panes.second(ui);
    const photos = data.table(ui, .of("photos"), Photo, app.photos(), .{
        .columns = &photo_columns,
        .sort = &app.photo_sort,
        .selection = &app.chosen_photos,
        .widths = &app.column_widths,
        .key = Photo.id,
        .alternate_rows = true,
        .label = "Photos",
    });
    if (photos.sorted) app.sortPhotos();
    if (photos.activated) |index| app.openViewer(index);
    panes.end(ui);
}
```

The tour's Manifests page shows them, with a million containers in its
table.

<a id="widget-data-tools"></a>

### Toolbars, status bars, the command palette and property grids · *shipped*

A toolbar holds tertiary buttons in groups; as the window narrows, the
items it has no room for move into a More menu at its end. A status bar
sets short captions along the bottom. A command palette opens over
everything at the topmost elevation, lists the commands whose name holds
what is typed, the match in the accent, under group headings with their
shortcuts, and returns the one chosen with Enter or a click; focus goes
back to where it was. A property grid edits any struct in rows of a name
and an editor, reads its `zui_inspector` for labels, ranges and hidden
fields, and marks each value changed from its default with a dot;
`zui_reflect.inspector` draws its rows the same way.

`src/ui/darkroom.zig`

```zig
fn darkroom(app: *App, ui: *Ui) void {
    const data = zui_widgets_data.of(app.widgets);
    if (ui.chordPressed(.{ .key = .k, .modifiers = .{ .control = true } })) app.palette_open = true;

    var bar = data.toolbar(ui, .of("darkroom.toolbar"), .{ .label = "Editing" });
    if (bar.item(ui, .of("darkroom.undo"), "Undo", .{ .disabled = !app.canUndo() })) app.undo();
    bar.separator(ui);
    if (bar.item(ui, .of("darkroom.crop"), "Crop", .{})) app.startCrop();
    if (bar.item(ui, .of("darkroom.export"), "Export", .{})) app.exportPhoto();
    bar.end(ui);

    if (data.propertyGrid(ui, .of("darkroom.develop"), &app.develop)) app.redevelop();

    var count_text: [32]u8 = undefined;
    data.statusBar(ui, .of("darkroom.status"), .{ .label = "Status" });
    data.statusText(ui, std.fmt.bufPrint(&count_text, "{d} photos", .{app.photos.len}) catch "");
    data.statusText(ui, if (app.saved) "Saved" else "Edited");
    ui.close();

    if (data.commandPalette(ui, .of("darkroom.palette"), &app.palette_open, &darkroom_commands, .{ .query = &app.palette_query })) |index| app.runCommand(index);
}
```

The tour's Manifests page puts six of them together: a million
containers in a table beside a tree of holds under a toolbar, the
selected container's papers in a property grid, and a status bar; the
shell's command palette opens on Ctrl+K, and *Settings › Port rules* is
a property grid over the port's rules.

<a id="widget-pickers"></a>

### Pickers · *shipped*

Pickers choose a color, a date, a time or a file. A color picker sets
lightness up and chroma across a field in OKLCh at the chosen hue, with
sRGB's edge drawn as a line, under a strip of hues and one of opacity
over a checkerboard, a row of swatches, and fields for the color in hex
and in OKLCh; a grey keeps the hue it had. A calendar shows a month in
weeks under the weekdays' names, today ringed, and chooses a day by a
click or the keyboard, or a range by two, banding the days between; it
takes its month and weekday names and its first weekday from you, in
English when you give none. A date picker holds the date as ISO 8601
writes it in a field, with the calendar in a popover. A time picker
edits hours and minutes in two segments, by the arrows or typed digits,
and lists the day's times at its step, declaring only those in view. A
drop zone takes the files dropped on it, of the types it accepts, and a
dragged value of the type you name, drawn in the accent while one is
over it and in the danger color when it refuses a drop.

`src/ui/voyage.zig`

```zig
const livery_colors = [_]zui.Color{ .rgb(0x1d3f6e), .rgb(0xc8102e), .rgb(0xf2b700) };

fn voyage(app: *App, ui: *Ui) void {
    const data = zui_widgets_data.of(app.widgets);
    if (data.calendar(ui, .of("voyage.dates"), &app.last_chosen, .{ .range = &app.dates, .today = app.today, .earliest = app.today })) app.replan();
    _ = data.datePicker(ui, .of("voyage.sails"), &app.sails_on, .{ .earliest = app.today, .label = "Sails on" });
    _ = data.timePicker(ui, .of("voyage.departs"), &app.departs_at, .{ .step_minutes = 15, .label = "Departs at" });
    _ = data.colorPicker(ui, .of("voyage.livery"), &app.hull_color, .{ .alpha = false, .swatches = &livery_colors });
    if (data.dropZone(ui, .of("voyage.papers"), ManifestCard, .{ .accept = &.{ "image/*", ".pdf" } })) |drop| switch (drop) {
        .files => |files| {
            var paths = files.paths();
            while (paths.next()) |path| app.attachPaper(path);
        },
        .payload => |card| app.attachManifest(card),
        .browse => app.chooseFiles(),
    };
}
```

The tour's captain portal uses all five: *Request a berth* takes her
arrival in a date picker and a time picker and her dangerous goods
manifest in a drop zone, and *Voyage plan* shows her passage in a
calendar and her line on the Harbour map in a color picker; Manifests
takes a .csv dropped on its drop zone.

<a id="widget-views"></a>

### Views: code, sparklines, charts, timelines, node graphs and minimaps · *shipped*

`zui_widgets_views` holds views that show data rather than edit it,
drawn through your `zui_widgets.Widgets`. A code view shows lines in the
code type with their numbers in a gutter, declaring only the lines in
view, so a log of a million lines costs what one of a hundred does; it
highlights lines, tints the current one, tags each line's level, and
follows the tail as lines arrive until you scroll up, when a "Jump to
latest" chip brings it back. A sparkline draws a run of values as a line
over its shaded area with a dot at the last. A chart draws up to six
series as bars or lines over a grid at round values, in the accent and
then the categorical palette, with a tooltip of each series' value at
the point under the pointer or the keyboard; a seventh series fails to
compile. A timeline scrubs a playhead along a track of ranges and
markers, Ctrl and the arrows jumping between markers. A node graph joins
the ports of its nodes with curved edges on a canvas you pan and zoom,
and drags its nodes; a minimap shows the whole of any content with the
part in view, which you drag.

`src/ui/bridge.zig`

```zig
const ports = [_][]const u8{ "Lisbon", "Antwerp", "Rotterdam" };
const cargo = [_]zui_widgets_views.Series{
    .{ .name = "Containers", .values = &.{ 420, 610, 880 } },
    .{ .name = "Bulk", .values = &.{ 210, 340, 260 } },
};

fn bridge(app: *App, ui: *Ui) void {
    const views = zui_widgets_views.of(app.widgets);
    views.codeView(ui, .of("bridge.log"), app.engine_log, .{ .follow_tail = &app.following, .level = EngineLog.levelOf, .label = "Engine log" });
    views.sparkline(ui, .of("bridge.speed"), app.speed_history[0..], .{ .label = "Speed" });
    _ = views.chart(ui, .of("bridge.cargo"), &cargo, .{ .x_labels = &ports, .label = "Cargo by port" });
    if (views.timeline(ui, .of("bridge.sonar"), &app.playhead, .{ .duration = 360, .markers = app.echoes, .ranges = app.selections })) app.seek();
    const routing = views.nodeGraph(ui, .of("bridge.routing"), .{ .nodes = &app.nodes, .edges = &app.edges }, &app.routing_view, .{ .label = "Routing" });
    if (routing.selection_changed) app.inspect(app.routing_view.selected);
    var shown = app.routing_view.visible();
    if (views.minimap(ui, .of("bridge.map"), .{ .size = app.routing_size, .items = app.nodeRects() }, &shown, .{})) app.routing_view.show(shown);
}
```

The tour uses all six: a vessel's *Ship link* tab follows her engine
room's log in a code view beside a fuel chart, the Dashboard's cards
draw sparklines, the Schedule's Timeline a timeline per berth, Cargo
flow the terminal as a node graph, and the Harbour map a minimap.

<a id="widget-theme"></a>

### Theming widgets · *shipped*

A widget set is styled by a skin: any struct that declares
`zuiStyle(part, state, environment)` and returns a
`zui_widgets.Style(Ui)` for each element a widget draws, so a theme pack
restyles every widget without forking it. The skin reads the
environment, so it follows dark mode, contrast and text size, and the
style's `focus_ring` is drawn while a control has focus. A mistake in a
skin fails to compile with a message naming it.
`zui_widgets.DesignSkin(Ui)` is zui's own skin: every part drawn in the
roles, tiers and shapes of the default design, from `zui.design.Tokens`
you resolve again when a preference changes, so the widgets follow the
theme, contrast, density, text size and color adjustment. Its focus ring
is drawn 2 units outside the control, so it shows on an accent-filled
button or a checked box as well as on the page. A button takes a
variant, `primary`, `secondary`, `tonal`, `tertiary` or `danger`.

`src/ui/settings.zig`

```zig
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));

pub const Settings = struct {
    tokens: zui.design.Tokens(Ui, void) = .{},
    preferences: ?zui_design.Preferences = null,

    const compact: zui_design.Choices = choices: {
        var choices: zui_design.Choices = .{};
        zui_design.choose(&choices, zui_design.default.factors, .density, .compact);
        break :choices choices;
    };

    /// Called before each frame; resolves only when a preference changed.
    pub fn widgets(self: *Settings, ui: *const Ui) Widgets {
        const preferences: zui_design.Preferences = .from(ui.environment(), compact);
        if (self.preferences == null or !std.meta.eql(self.preferences.?, preferences)) {
            self.preferences = preferences;
            _ = zui_design.resolve(zui_design.default, preferences, &self.tokens);
        }
        return .{ .skin = .{ .tokens = &self.tokens } };
    }
};

if (settings.widgets(ui).button(ui, .of("delete"), "Delete album", .{ .variant = .danger })) deleteAlbum();
```

Or bring your own look:

`src/ui/flat_skin.zig`

```zig
const FlatSkin = struct {
    accent: zui.Color = .rgb(0x2f6fed),

    pub fn zuiStyle(skin: *const FlatSkin, part: zui_widgets.Part, state: zui.WidgetState, environment: *const zui.Environment) zui_widgets.Style(Ui) {
        const dark = environment.theme == .dark;
        const ink: zui.Color = if (state == .disabled) .rgb(0x808080) else if (dark) .rgb(0xf0f0f0) else .rgb(0x202020);
        const scale = environment.text_scale;
        const base: zui_widgets.Style(Ui) = .{
            .text = .{ .size = 15 * scale, .color = ink },
            .focus_ring = .{ .color = skin.accent, .widths = .all(2) },
            .size = .{ 16, 28 * scale },
            .padding = .symmetric(10, 0),
            .gap = 6,
        };
        return switch (part) {
            .button, .dropdown => style: {
                var control = base;
                control.background = if (state == .pressed) skin.accent else if (dark) .rgb(0x303030) else .rgb(0xe6e6e6);
                break :style control;
            },
            .slider_filled, .checkbox_box_checked => style: {
                var filled = base;
                filled.background = skin.accent;
                break :style filled;
            },
            else => base,
        };
    }
};

pub const widgets: zui_widgets.Widgets(Ui, FlatSkin) = .{ .skin = .{} };
```

<a id="appearance"></a>

### Looks in roles: the appearance contract · *shipped*

A component of your own declares its look in roles, not colors: each
part names a `zui.design.ColorRole` for its surface, its text or icon
and its outline, a `ShapeRole`, padding and gap in `Space` tiers, a
`TypeRole` and a hit `Target`. Text and icons name the part they are
drawn `.on`, so every pair the component can draw is known before it is
drawn, and a part that forgets fails to compile with a message naming
it. `zuiDistinguish` lists the parts, or one part in two states, that
must not look alike. A raw color is allowed only as
`.unchecked(color, reason)`, and the appearance lists each one with its
reason. `tokens.look(Component, part, state)` answers a part's
decoration, padding, gap, text style and least size from a
`zui.design.Tokens`, checking the contract the first time it reads a
component. `zui_design` resolves the tokens from a `Design`'s seeds and
the user's preferences (below), or they can be filled by hand.

`src/ui/album_chip.zig`

```zig
const AlbumChip = struct {
    pub const Part = enum { container, container_selected, name, remove };

    pub const zuiAppearance = zui.design.Appearance(Part, .{
        .container = .{ .surface = .secondary_container, .shape = .chip, .padding = .{ .x = .s, .y = .xs }, .gap = .xs },
        .container_selected = .{ .surface = .accent_container, .shape = .chip, .padding = .{ .x = .s, .y = .xs }, .gap = .xs, .cue = "a check mark before its name" },
        .name = .{ .text = .on_secondary_container, .type = .label, .on = .container },
        .remove = .{ .icon = .on_secondary_container, .on = .container, .target = .touch },
    });

    pub const zuiDistinguish = .{
        .{ .container, .container_selected },
    };
};

pub fn albumChip(ui: *Ui, tokens: *const zui.design.Tokens(Ui, void), album: Album, index: usize, selected: bool) void {
    const id: zui.Id = .indexed("album_chip", index);
    const container = tokens.look(AlbumChip, if (selected) .container_selected else .container, ui.widgetState(id));
    ui.open(.{ .id = id, .interactive = true, .decoration = container.decoration, .layout = .{ .padding = container.padding, .child_gap = container.gap } });
    defer ui.close();
    ui.text(album.name, tokens.look(AlbumChip, .name, .idle).text);
}
```

An application adds roles of its own as an enum that says which role
each pairs with, and names them in a part with `.extra`:

`src/ui/frame_counter.zig`

```zig
const DarkroomRoles = enum {
    film_strip,
    on_film_strip,

    pub const zuiPairs = .{ .film_strip = .on_film_strip, .on_film_strip = .film_strip };
};

const FrameCounter = struct {
    pub const Part = enum { strip, count };

    pub const zuiAppearance = zui.design.AppearanceWith(Part, DarkroomRoles, .{
        .strip = .{ .surface = .extra(.film_strip), .shape = .indicator },
        .count = .{ .text = .extra(.on_film_strip), .type = .numeric, .on = .strip },
    });
};

pub var tokens: zui.design.Tokens(Ui, DarkroomRoles) = .{};
```

<a id="design-tokens"></a>

### `zui_design`: tokens from seeds and preferences · *shipped*

`zui_design` makes the `zui.design.Tokens` that `look` reads, from a
`Design` and the user's `Preferences`. Every color is placed by rules
from the design's page in light or in dark, `Design.bases`, an OKLCH
color whose lightness is read too: the surfaces, their text and
outlines, and the containers lie at offsets from the page, the neutral
ones on its hue and chroma, and the fills lie on their seeds' tonal
ramps. A page at L 0.70 or above takes light's rules and a darker one
dark's, the contrast dial moves the page toward white or black, and a
design that gives no page has zui's, L 0.979 and 0.185 on its neutral. A
hovered, focused or pressed fill moves toward the role drawn on it, and
a disabled one greys and fades. Spacing comes from the spacing step, one
of five, which moves the small tiers further than the large so grouping
survives a compact layout; corners come from the design's shape table,
every role moved with the control's corner radius; target floors stay at
24 units, 44 for a coarse pointer, and the focus ring at 2 wide and 2
out from the part it rings, at every spacing; and a part that draws text
pads by half of the user's text scale past 1, so large text has room,
and a control grows to hold its line of text with that room around it.
Each type role is a step of the design's scale, sized by its font's
x-height when the design is given the face's metrics
(`.faces.regular = .of(text.fontMetrics(body).?)`), so two faces look
one size, and each has an italic for emphasis in `italic_text_styles`,
set in the design's `italic` or `strong_italic` font and sized by that
face, or the role's upright style where the design gives no italic; its
line height sits on the 4-unit grid, its tracking tightens as it grows,
and at twice the text size body text doubles while display grows by √2.
Your own roles take the colors of the roles their pairs name. `resolve`
allocates nothing, and runs at comptime as well as at run time, so a
design's dark high-contrast tokens can be a constant. Every pair of a
role on its partner is held to APCA's lightness contrast and WCAG 2's
ratio at once: Lc 75 and 4.5:1 for text, Lc 45 and 3:1 for outlines and
the focus ring, and up to Lc 90 and 7:1, and Lc 60 and 4.5:1, at high
contrast, in every state's layer. A design whose own seeds or pages miss
a target fails to compile with a message naming the pair, the scheme and
the lightness that would pass, as does a light page below L 0.70 or a
dark one at or above it; a color that arrives at run time, such as the
user's accent, keeps its own lightness and is moved until it passes, and
`resolve` returns each repair. Under simulated protanopia, deuteranopia,
tritanopia and achromatopsia, the danger, warning and success fills stay
at least 0.15 apart in lightness, so they can be told apart without
their hue; a user who turned on a color adjustment
(`Preferences.color_adjustment`: `red_green_protan`, `red_green_deutan`,
`blue_yellow` or `monochrome`; `off` by default) gets status hues moved
off the axis they confuse, or the fills held further apart. Pairs your
components list in `zuiDistinguish` are checked against your design with
`zui_design.checkDistinguished`, and one that would look alike without
color fails to compile unless a part names its `.cue`.

Each preference the system reports, the theme, contrast, text size,
reduced motion, transparency and accent, follows the system while its
field of `zui_design.Choices` is null and is the user's once set:
`choices.theme = .dark` fixes the theme, and `choices.theme = null`
follows the system's again from the next `Preferences.from`, whatever
the system says by then. Contrast is a dial, `Preferences.contrast` from
0, normal contrast, to 1, high contrast: between them every target and
every rule lies in proportion, so at 0.5 body text needs Lc 82.5 and
5.75:1, and no value asks less than normal's. Following the system it is
1 where the system asks for high contrast and 0 where it does not;
`choices.contrast = 0.5` stays 0.5 whatever the system says. A design is
proved at both ends when it is resolved at comptime; a value between is
repaired at run time, each repair giving the contrast it was solved at,
and `zui_appearance` draws the setting as a slider with "System" beside
it.

Transparency is a dial too, `Preferences.transparency` from 0, every
surface opaque, to 1, all the design's `materials` allow; it is 0 where
the system asks for reduced transparency, and contrast wins over it, so
at a contrast of 1 every surface is opaque. A design gives its chrome
and its overlays a material, opaque, translucent or blurred:
`.materials = .{ .chrome = .{ .translucent = .{ .alpha = 0.9 } }, .overlay = .{ .blurred = .{ .alpha = 0.85, .radius = 24 } } }`.
Text on them is solved to meet its target over black and over white,
whatever lies beneath, and an alpha too clear for that is raised, as
`Repairs` says. `DesignSkin` declares the blur for menus, popovers,
dialogs and bars, and a renderer that does not blur draws the tint
alone. Of the shipped designs, Fluent is translucent.

Core's motion and the widgets read reduced motion from the environment,
so an application that fixes it also sends it there, as a
`zui.EnvironmentChange` in its next record.

A user chooses the page as they choose the accent:
`choices.page = .rgb(0xf7f1e3)` draws every page on that warm paper. Its
lightness decides light's rules or dark's, whatever the theme, so
`Preferences.from` makes `theme` the side it made, and its hue and
chroma tint every surface. A page near the middle of lightness, on which
no text would pass, moves away from its text, keeping its side, until
text passes, and the move is returned in `Repairs` as a `.page` repair,
never a compile error. Choosing a theme, or the system's, through
`zui_design.choose` writes `page` null, and the design's page returns;
`zui_appearance` draws the setting as swatches and a picker, "Design's
own" first.

An accent alone is a whole design. Leave out `Seeds.neutral` and the
neutral is the accent's hue at a twentieth of its chroma, as the default
design's is, and the pages follow from it. In such a design each role's
chroma falls off toward white and black by what its lightness can carry
in sRGB, and the depths of its page, from sunken to overlay, stand equal
steps apart in contrast, as a page the user chose does, so the ladder
looks the same in light, in dark and on a page between. Every status
color's chroma follows the design's accent, held between 0.10 and 0.16,
so a quiet design's warnings are quiet and still read as warnings; a
chosen accent leaves them as they are. A design that gives its neutral
or its pages keeps the rules' offsets and shares.

`src/harbor.zig`

```zig
pub const harbor: zui.design.Design = .{
    .name = "app.harbor",
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 } },
};
```

`src/appearance.zig`

```zig
pub const darkroom: zui.design.Design = .{
    .name = "appearance.darkroom",
    .seeds = .{ .accent = .{ .lightness = 0.6, .chroma = 0.15, .hue = 35 }, .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 35 } },
    // A dim page for the darkroom: its surfaces step up from L 0.30, its text stays light.
    .bases = .{ .dark_page = .{ .lightness = 0.30, .chroma = 0.012, .hue = 35 } },
    .factors = .{ .corner_shape = .continuous },
};

pub const Appearance = struct {
    choices: zui_design.Choices = .{},
    preferences: ?zui_design.Preferences = null,
    tokens: zui.design.Tokens(Ui, DarkroomRoles) = .{},

    /// Called before each frame is declared; resolves only when a preference changed.
    pub fn follow(self: *Appearance, ui: *const Ui) void {
        const preferences: zui_design.Preferences = .from(ui.environment(), self.choices);
        if (self.preferences) |current| if (std.meta.eql(current, preferences)) return;
        self.preferences = preferences;
        const repairs = zui_design.resolve(darkroom, preferences, &self.tokens);
        for (repairs.slice()) |repair| log.info("{t} on {t} repaired in {s} at contrast {d}", .{ repair.foreground, repair.background, repair.scheme.name(), repair.contrast });
    }

    /// Settings' contrast slider: null is its "System" checkbox, 0 to 1 the user's.
    pub fn turnContrast(self: *Appearance, contrast: ?f32) void {
        self.choices.contrast = contrast;
    }

    /// Settings' theme menu: null is its "System" item. Either returns the design's page.
    pub fn chooseTheme(self: *Appearance, theme: ?zui.Environment.Theme) void {
        zui_design.choose(&self.choices, darkroom.factors, .theme, theme);
    }

    /// Settings' page swatches: null is its "Design's own" button.
    pub fn choosePage(self: *Appearance, page: ?zui.Color) void {
        self.choices.page = page;
    }
};

pub const print_proof_tokens = proof: {
    var tokens: zui.design.Tokens(Ui, DarkroomRoles) = .{};
    _ = zui_design.resolve(darkroom, .{ .contrast = 1 }, &tokens);
    break :proof tokens;
};

comptime {
    zui_design.checkDistinguished(darkroom, .{AlbumChip});
}
```

<a id="design-pins"></a>

### Pins: a design's own color for a role · *shipped*

A design gives a role a color of its own with `Design.pins`, in light,
in dark or in both, naming the role as its tag is, a built-in role's or
one of your own roles', so a design that knows no application can pin a
built-in one. A pinned color never moves: the role drawn with it is
solved against it, a pinned surface's text and a pinned fill's
background, and its hovered, focused and pressed layers derive from it.
A pin whose partner had to move, or a pair both of whose roles are
pinned, fails to compile with the pair, the scheme and the lightness
that would pass. A pin marked `.unchecked`, with its reason, is drawn as
given in every state, outside every check and not held apart from the
other status fills, and `zui_design.uncheckedPins(design)` lists it with
its reason, as an appearance's `unchecked_colors` lists a part's. A pin
that names no role, or a role pinned twice, fails to compile; resolved
at run time, as the review's workbench does with the pins its design
file gives, it is passed over and named in `Repairs.passed_over_pins`.

`src/appearance.zig`

```zig
pub const darkroom_pinned: zui.design.Design = pinned: {
    var design = darkroom;
    design.pins = &.{
        // The darkroom's safelight red for raised panels; their text is solved against it.
        .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a1714) } },
        // The studio's logo, exactly as the brand book prints it.
        .{ .role = "brand", .light = .{ .unchecked = .{ .color = .rgb(0xd62f1f), .reason = "the studio's logo" } }, .dark = .{ .unchecked = .{ .color = .rgb(0xd62f1f), .reason = "the studio's logo" } } },
    };
    break :pinned design;
};

pub fn logUncheckedPins() void {
    var unchecked = zui_design.uncheckedPins(darkroom_pinned);
    while (unchecked.next()) |pin| log.info("{s} in {t} is drawn as given: {s}", .{ pin.role, pin.theme, pin.unchecked.reason });
}
```

<a id="design-factors"></a>

### Factors: the look one setting at a time · *shipped*

A design's look is its presets, `Design.factors`: spacing in five steps,
`compact`, `snug`, `comfortable`, `airy` and `roomy`; text size in five
steps of 1.125 about the design's body size; the face; the corner shape;
the control's corner radius, which every other role keeps its distance
from; border width; and the accent. A user changes them one at a time
with `zui_design.choose`, over the presets of the design in use, while
the needs, the theme, contrast, text scale, pointer and the rest, stay
theirs: no density or design changes a text scale of 1.5. A density and
a design are names for sets of factors. `densityOf` answers `compact`,
`comfortable` or `roomy` when the spacing and the text size are one's,
`designIndexOf` the design among those you offer whose presets the
factors equal, the one last chosen where two are equal, and each answers
null, "Custom", when they match none. `zui_design.settings` describes
every factor and need as data, its kind, its group and what it follows
of the system, and a field of `Factors` or of the needs without a
description fails to compile, naming the field.

`src/appearance.zig`

```zig
pub fn chooseDensity(app: *App, density: zui.design.Density) void {
    zui_design.choose(&app.choices, app.design().factors, .density, density);
}

pub fn chooseCorners(app: *App, radius: zui.design.CornerSize) void {
    zui_design.choose(&app.choices, app.design().factors, .corner_radius, radius);
}

pub fn designLabel(app: *const App) []const u8 {
    const factors = app.choices.factors orelse app.design().factors;
    const index = zui_design.designIndexOf(factors, &offered_designs, app.last_chosen) orelse return "Custom";
    return design_labels[index];
}
```

<a id="design-border-width"></a>

### Border width: outlines from none · *shipped*

`Factors.border_width` is `none`, `thin`, `medium` or `thick`, 0, 1, 1.5
and 2. `Tokens.outline_width` is the factor's: a muted edge, an
elevation's rim and a divider follow it down to none, and an outline of
width 0 draws no border. Every other outline shows a state, a checkbox's
edge or a selected radio's ring, and is drawn at
`Tokens.state_outline_width`, never below 1; the focus ring is the wider
of 2 and that width and 1 more, so it never reads as a border. At a
contrast of c no outline is narrower than c, so none is narrower than 1
at high contrast. The widgets' own widths, a checkbox's 1.5 or a slider
thumb's 2, are multiples of the tokens, so at `thin` every command is
what it was. The review sees each component at `none`, `thin` and
`thick`.

`src/sidebar.zig`

```zig
pub fn chooseBorderWidth(app: *App, width: zui.design.BorderWidth) void {
    zui_design.choose(&app.choices, app.design().factors, .border_width, width);
}

pub fn openSidebar(ui: *Ui, tokens: *const Tokens) void {
    const colors = tokens.colors.get(.idle);
    ui.open(.{ .id = .of("sidebar"), .decoration = .{
        .background = colors.get(.surface_chrome),
        .border = .{ .color = colors.get(.outline_muted), .widths = .{ .right = tokens.outline_width } },
    } });
}
```

<a id="design-appearance-settings"></a>

### Appearance settings: `zui_appearance` · *shipped*

`zui_appearance` draws any setting `zui_design.settings` describes as
the control its kind deserves: a segmented control for a choice among
few, a dropdown for one among many, a slider with a stop at each step, a
slider for a range, swatches with a color picker in a popover, and a
switch. A setting the system also reports offers "System" first, with
what the system says, and a name read from others, the density or the
design, reads "Custom" while the factors match none. Offer one setting
in a toolbar, a row on a page of your own, or a panel of those you list,
laid out in zui's order and groups with a reset. You keep one `State`:
each frame `follow` resolves the tokens when a choice or the environment
changed and hands back the reduced motion to pass on to the environment.
A row without the room for its control, as in a window 360 units wide or
at large text, puts the control under its label, then in a narrower
form: a dropdown whose label wraps for a choice, a color's buttons and
swatches in lines, a slider's "System" checkbox above it. Its words are
a struct of English you replace a field at a time, and a panel that
lists a setting twice, or none, fails to compile. The tour's Settings ›
Appearance and Accessibility are two such panels, in the tour's own
words.

`src/settings_page.zig`

```zig
pub var appearance_state: zui_appearance.State(zui.design.Tokens(Ui, void)) = .{
    .designs = &.{ zui_design.default, harbour_design },
    .design_labels = &.{ "zui", "Harbour" },
};

pub fn declare(app: *App, ui: *Ui) void {
    if (appearance_state.follow(ui.environment()).pass_on) |change| app.next_events.append(.{ .environment = change });
    const appearance = zui_appearance.of(app.widgets);
    _ = appearance.setting(ui, .of("toolbar.theme"), .theme, &appearance_state);
    if (appearance.panel(ui, .of("settings.look"), zui_appearance.look, &appearance_state)) app.saveChoices(appearance_state.choices);
    if (appearance.panel(ui, .of("settings.reading"), &.{ .text_scale, .reduced_motion, .theme }, &appearance_state)) app.saveChoices(appearance_state.choices);
}
```

<a id="design-surface-kinds"></a>

### Surfaces by kind: chrome, alternate rows and `tokens.kind` · *shipped*

A surface is described by what it is for: a neutral depth, `sunken`,
`page`, `surface`, `raised` or `overlay`, or a tint, neutral, the
accent, a status or a category, at a strength, `faint`, `subtle`,
`strong` or `solid`. Every surface role is a name for one, and each
resolves to the color it had. Two roles join them: `surface_chrome`, a
window's title bar, rail, toolbar and status bar, at the page's depth, a
step from content on `surface`; and `surface_alternate`, a list's
alternate rows, half a step from `surface` toward its text. The tokens
hold every kind's color with its `regular`, `muted` and `accent` text,
each meeting its target, so a part of yours reads a kind no role names
as a plain value; and a role of your own declares a kind in `zuiKinds`
instead of a pair, and is colored as that kind, layered as a fill.

`src/ui/vessel_card.zig`

```zig
const HarbourRoles = enum {
    berth,
    on_berth,

    pub const zuiKinds = .{ .berth = zui.design.SurfaceKind{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } } };
    pub const zuiPairs = .{ .on_berth = .berth };
};

pub fn vesselCard(ui: *Ui, tokens: *const zui.design.Tokens(Ui, HarbourRoles), vessel: Vessel) void {
    const moored = tokens.kind(.{ .tinted = .{ .tint = .success, .strength = .faint } });
    var note = tokens.text_styles.get(.caption);
    note.color = moored.text.get(.muted);
    ui.open(.{ .decoration = .{ .background = moored.surface } });
    defer ui.close();
    ui.text(vessel.berth_note, note);
}
```

<a id="design-default"></a>

### `zui_design.default`: zui's own design · *shipped*

`zui_design.default` is zui's own design, for an app that wants to look
good before it has a design of its own: one blue accent on cool
neutrals, Atkinson Hyperlegible's x-height at 16 on a 1.2 scale,
controls with 8-unit corners and containers and popups with 16, pills
for chips and indicators, all with continuous corners. It is designed
for dark too, not inverted: in dark, height is a lighter surface and a
lit rim, accent-colored text is lighter and softer, and the containers
are deep tints. Its roles include an overlay surface for menus and
dialogs, accent-colored text for links, a pale container with its own
text for each status, a selection fill, and the shadow and rim of four
elevation levels, from a card's to a command palette's. The tokens also
carry a control's height and icon size at three sizes for the density,
none below 44 for a touch pointer. It resolves in every scheme with
nothing repaired, and so does each of its eight accent presets. Its
fonts are yours to fill from your `FontId`s.

Your own drawing takes its colors from the same tokens, each role by
what it is for: a panel in `surface` with an `outline_muted` border, its
text in `on_surface`, a status as a `success_container` pill with
`on_success_container` text. It then meets its contrast targets in every
scheme, contrast and color vision, as the widgets do; zui's tour and
test card draw every color this way.

`src/appearance.zig`

```zig
pub const app_design: zui.design.Design = design: {
    var with_fonts = zui_design.default;
    with_fonts.type.fonts = .{
        .regular = @intFromEnum(FontId.body),
        .strong = @intFromEnum(FontId.body_bold),
        .monospace = @intFromEnum(FontId.mono),
        .italic = @intFromEnum(FontId.body_italic),
        .strong_italic = @intFromEnum(FontId.body_bold_italic),
    };
    break :design with_fonts;
};

pub fn cardLift(tokens: *const zui.design.Tokens(Ui, void)) zui.Effects {
    return .{ .shadow = tokens.elevations.get(.raised).shadow };
}

pub fn statusPill(ui: *Ui, tokens: *const zui.design.Tokens(Ui, void), content: []const u8) void {
    const colors = tokens.colors.get(.idle);
    ui.open(.{ .layout = .{ .padding = .symmetric(8, 2) }, .decoration = .{ .background = colors.get(.success_container), .corner_radius = .all(9) } });
    ui.text(content, .{ .size = 13, .color = colors.get(.on_success_container) });
    ui.close();
}

pub fn emphasized(ui: *Ui, tokens: *const zui.design.Tokens(Ui, void), content: []const u8) void {
    ui.text(content, tokens.italic_text_styles.get(.body));
}
```

<a id="icons"></a>

### `zui_icons`: icons drawn as text · *shipped*

`zui_icons` names 51 icons of Tabler Icons, which `zui_fonts` bundles as
`tabler_icons`, a 12 KB subset under the MIT licence: the chevrons,
check, close, search, alert and status glyphs, sort arrows, broken image
and spinner arc that zui's components draw, and the ones an app reaches
for first, such as `plus`, `settings`, `trash`, `user`, `folder`, `eye`
and `star`. An icon is text: `zui_icons.utf8(.trash)` in the icon font,
at the tokens' icon size for the control. Name the font in your design
with `zui_icons.tabler`, and `tokens.icon(.success)` gives the font and
codepoint of each icon a component draws, or null when the design has no
icon font, so nothing is drawn. A design resolved at comptime with the
font and not the icons, or the icons and not the font, fails to compile
with a message naming it.

`src/appearance.zig`

```zig
pub const app_design: zui.design.Design = design: {
    var with_icons = zui_design.default;
    with_icons.icons = zui_icons.tabler;
    with_icons.type.fonts.icons = @intFromEnum(FontId.icons);
    break :design with_icons;
};

pub fn loadFonts(text: *zui_truetype.Text) !void {
    _ = try text.addFont(zui_fonts.atkinson_hyperlegible_regular);
    _ = try text.addFont(zui_fonts.tabler_icons);
}

pub fn deleteButton(ui: *Ui, tokens: *const zui.design.Tokens(Ui, void)) void {
    ui.open(.{ .id = .of("delete"), .focusable = true });
    defer ui.close();
    ui.text(zui_icons.utf8(.trash), .{ .font = .icons, .size = tokens.icon_sizes.get(.medium) });
}

pub fn albumSynced(ui: *Ui, tokens: *const zui.design.Tokens(Ui, void)) void {
    const success = tokens.icon(.success) orelse return;
    ui.text(success.utf8(), .{ .font = @enumFromInt(success.font), .size = tokens.icon_sizes.get(.small), .color = tokens.colors.get(.idle).get(.success) });
}
```

<a id="design-languages"></a>

### `zui_themes`: Fluent, libadwaita and Breeze · *shipped*

`zui_themes` holds the design languages of the desktops zui runs on,
each a plain `zui.design.Design` you resolve in place of
`zui_design.default`: `zui_themes.fluent` for Windows 11,
`zui_themes.libadwaita` for GNOME and `zui_themes.breeze` for KDE
Plasma. Each takes its language's accent, neutral and status hues, its
type ramp's ratio and body size, its corner radii as shape roles, its
spacing and its motion from the language's own documentation and
stylesheets, and keeps the default's tones, so every one meets the same
contrast targets in light, dark and high contrast at every density. The
user's accent, which the hosts report, replaces the language's at run
time. The fonts stay yours: none of Segoe UI, Adwaita Sans or Noto Sans
is bundled, so text is sized to the language's x-height in your own
font.

`src/appearance.zig`

```zig
pub const app_design: zui.design.Design = design: {
    var language = switch (builtin.os.tag) {
        .windows => zui_themes.fluent,
        else => zui_themes.libadwaita,
    };
    language.type.fonts = .{
        .regular = @intFromEnum(FontId.body),
        .strong = @intFromEnum(FontId.body_bold),
        .monospace = @intFromEnum(FontId.mono),
    };
    break :design language;
};

pub fn resolveOnChange(self: *Appearance, environment: *const zui.Environment) void {
    const preferences: zui_design.Preferences = .from(environment, self.choices);
    if (self.preferences != null and std.meta.eql(preferences, self.preferences.?)) return;
    self.preferences = preferences;
    _ = zui_design.resolve(app_design, preferences, &self.tokens);
}
```

The tour offers each one: *Settings › Appearance › Design* lists zui's
default and every design `zui_themes` declares, and switching resolves
the tokens again for the next frame, so the running tour restyles at
once; `--design <name>` starts it in one. An application can list them
the same way, from the module's declarations:

`src/appearance.zig`

```zig
pub const designs: []const zui.design.Design = listed: {
    var listed: []const zui.design.Design = &.{zui_design.default};
    for (@typeInfo(zui_themes).@"struct".decls) |declaration| {
        const declared = @field(zui_themes, declaration.name);
        if (@TypeOf(declared) == zui.design.Design) listed = listed ++ .{declared};
    }
    break :listed listed;
};
```

<a id="designs-for-kinds"></a>

### `zui_themes`: designs for kinds of application · *shipped*

Beside the desktops' languages, `zui_themes` has fifteen designs made
from seeds, type and shape alone, each pushing a different part of the
vocabulary. For applications: `professional` (compact and neutral, a
restrained accent), `tooling` (compact, square corners, monospace for
data), `colourful` (high chroma, an accent in every role),
`for_children` (roomy, round, large targets, in Comic Neue), `nerdy`
(monospace throughout, terminal-like tones), `social` (round avatars and
chips, a bright accent), `angular` (every corner a 45 degree cut),
`boring` (grey on grey, no animation) and `hobby` (walnut and linen,
earth-toned categories). For websites: `fun` (a sunny orange, squashing
controls), `maximalist` (the most saturated accent, towering headings)
and `niche` (chartreuse on mauve, status hues off the traffic light).
For games: `futuristic` (electric cyan, crisp squircles), `dystopian`
(sulfur on concrete, in monospace, with heavy motion) and `alien` (acid
green on violet, organic corners, swaying motion). Each meets every
contrast target in light, dark and high contrast, under every color
vision and at every density, with nothing repaired. A design is data and
embeds no font, so it presets the face it sets its text in,
`factors.face`, and you give the fonts you have of each face once, as
`zui.design.Typefaces`; beside it in `zui_themes.profiles` is the kind
of software it is for, which a list of designs groups by.

`src/appearance.zig`

```zig
const typefaces: zui.design.Typefaces = .init(.{
    .application = .{ .fonts = .{ .regular = @intFromEnum(FontId.body), .strong = @intFromEnum(FontId.body_bold), .monospace = @intFromEnum(FontId.mono) } },
    .monospace = .{ .fonts = .{ .regular = @intFromEnum(FontId.mono), .strong = @intFromEnum(FontId.mono), .monospace = @intFromEnum(FontId.mono) } },
    .comic_neue = .{ .fonts = .{ .regular = @intFromEnum(FontId.comic_neue), .strong = @intFromEnum(FontId.comic_neue_bold), .monospace = @intFromEnum(FontId.mono) } },
});

pub fn designFor(comptime name: []const u8) zui.design.Design {
    var design: zui.design.Design = @field(zui_themes, name);
    design.type.typefaces = &typefaces;
    return design;
}
```

<a id="design-audit"></a>

### `zui_design.audit`: checks of a finished frame · *shipped*

`zui_design.audit` checks a frame after `endFrame`, so it sees what the
declarations cannot: custom drawing, colors declared `.unchecked`, and
text laid over a photo's tint. Each line of text is measured against
what is painted beneath its middle, blending translucent fills, and held
to Lc 75 and 4.5:1, or Lc 60 and 3:1 from the title size up; a border in
the focus color is measured against what is just outside and just inside
it; every enabled control is held to the 24-unit floor; a line that runs
past the side of a clip that does not scroll is reported as cut short;
and two controls whose visible areas overlap in one layer are reported.
`auditDistinguished` checks your components' `zuiDistinguish` pairs in
the tokens you resolved, with the user's accent and color adjustment.
Findings go into room you give, with a count of those that did not fit,
and each names the element `inspect` takes, its check and the value it
measured against its target.

`src/appearance.zig`

```zig
pub fn auditFrame(app: *App, frame: *const Ui.Frame) void {
    var room: [64]zui_design.Finding = undefined;
    var findings = zui_design.audit(frame, .fromTokensAt(&app.appearance.tokens, app.appearance.preferences.?.contrast), &room);
    zui_design.auditDistinguished(&app.appearance.tokens, .{AlbumChip}, &findings);
    for (findings.slice()) |finding| switch (finding.measured) {
        .text_contrast => |measured| log.warn("text at element {?d}: Lc {d:.0}, needs {d:.0}", .{ finding.element, measured.measured.lightness_contrast, measured.target.lightness_contrast }),
        .target_size => |measured| log.warn("target at element {?d}: {d:.0}x{d:.0}, needs {d:.0}", .{ finding.element, measured.size[0], measured.size[1], measured.floor }),
        else => log.warn("{t} at element {?d}", .{ finding.check(), finding.element }),
    };
    if (findings.dropped > 0) log.warn("{d} more findings", .{findings.dropped});
}
```

<a id="design-permutations"></a>

### `zui_design.Permutations`: every way a component is seen · *shipped*

`zui_design.Permutations(Component, level)` lists the ways a component
is seen: every theme, contrast, density, text scale, color adjustment,
reading direction, corner preference, border width, transparency and
widget state, and the content it declares in `zuiPreviews`. `glance` is
the defaults and the extremes together, about five; `sweep` moves one
axis at a time; `pairs` is a covering array made at comptime, so every
pair of two axes' values is seen at least once in under thirty; and
`full` is every combination, decoded by index. Each permutation's axes
become the `Preferences` to resolve, the environment changes to send and
the state to look up. Its `PermutationKey` prints as a short line and
parses back, and `zui_design.hashCommands` hashes the frame it draws the
same in every build mode and on every target, so a verdict kept by key
goes stale exactly when what the permutation draws changes.

`src/review.zig`

```zig
pub const AlbumChip = struct {
    pub const Content = struct { title: []const u8 };

    pub const zuiPreviews = .{
        .short = Content{ .title = "Dunes" },
        .long = Content{ .title = "Every photo from the long weekend on the coast" },
    };
};

pub fn reviewAlbumChip(app: *App, ui: *Ui) !void {
    const Pairs = zui_design.Permutations(AlbumChip, .pairs);
    for (0..Pairs.count) |index| {
        const permutation = Pairs.at(index);
        _ = zui_design.resolve(darkroom, permutation.axes.preferences(.{}), &app.review_tokens);
        var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
        for (permutation.axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };
        ui.beginFrame(&.{ .params = app.reviewParams(), .events = &events });
        declareAlbumChip(ui, &app.review_tokens, Pairs.preview(permutation), permutation.axes.state);
        const frame = ui.endFrame();
        defer ui.release(frame);
        try app.verdicts.record(Pairs.key(permutation), zui_design.hashCommands(frame.commands()));
    }
}
```

<a id="review"></a>

### `zui_review`: the appearance review · *shipped*

`zui_review` is an app that steps through every permutation of your
components, each on its own stage in its theme, contrast, density, text
scale and reading direction, with the audit's findings beside it. **Y**
accepts it, **N** flags it, **R** writes a remark about the part you
drag over; the arrows step, and `[` and `]` choose the axis that up and
down move along. Verdicts are kept in a ZON file by key and command
hash, so a permutation whose drawing changes is asked again. The report,
in Markdown and HTML, groups what needs work by component and by the
axes that bring it, with each permutation's image and the color roles to
change; `writeCheck` fails CI on a permutation stale, flagged or failing
the audit. Run it with `zig build review` from `hosts/native/` or
`hosts/web/`.

`src/review_main.zig`

```zig
const Review = zui_review.App(.{
    .Host = zui_host.Host,
    .Renderer = zui_gpu_renderer.Default,
    .Text = zui_truetype.Text,
    .renderer_name = "gpu",
    .components = zui_review.typesOf(.{ AlbumChip, ExposureSlider }),
    .design = darkroom,
});

pub fn main(init: std.process.Init) !void {
    try zui_app.run(Review, init, .{ .title = "darkroom review", .size = zui_review.window_size });
}

pub const AlbumChip = struct {
    pub const Content = struct { title: []const u8 };
    pub const zuiPreviews = .{ .short = Content{ .title = "Dunes" }, .long = Content{ .title = "Every photo from the long weekend on the coast" } };

    pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
        _ = widgets.chip(ui, .of("album"), content.title, .{});
    }
};
```

<a id="workbench"></a>

### The design workbench · *shipped*

The review's workbench shows one component's glance permutations in a
grid, each drawn by zui's CPU reference into an image, under a design
read from a ZON file that sets any part of your design over
`Config.design`. Save the file and every permutation is examined,
audited and drawn again; the next frame shows the new images with a
badge on each the audit finds fault with, naming its checks. A file that
is not a design keeps the last good one and shows its line and column.
On the native host a save is drawn within 16 ms in Debug. Run it with
`zig build review -- --workbench AlbumChip --design $PWD/darkroom.zon`;
your own target hands the file's bytes to `loadDesign` when
`designCheckDue` says so.

`darkroom.zon`

```zig
.{
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 32 } },
    .shapes = .{ .chip = .smooth },
    .spacing = .{ .steps = .{ .compact = .{ .space = .{ .s = 6 } } } },
}
```

`src/review_main.zig`

```zig
pub fn zuiLoader(app: *DarkroomReview, ui: *const Review.Ui, io: std.Io) void {
    app.review.zuiLoader(ui, io);
    if (!app.review.designCheckDue()) return;
    const bytes = std.Io.Dir.cwd().readFile(io, "darkroom.zon", app.design_bytes[0..zui_review.max_design_file_bytes]) catch return;
    app.design_bytes[bytes.len] = 0;
    if (app.review.loadDesign(app.design_bytes[0..bytes.len :0])) |problem| {
        std.log.err("darkroom.zon:{d}:{d}: expected {s}", .{ problem.line, problem.column, problem.expected });
    }
}
```

<a id="reflect"></a>

### `zui_reflect`: an editor from any struct · *shipped*

`inspector` walks a struct with `@typeInfo` and declares an editor per
field. A `bool` gets a checkbox, a number with min and max gets a
slider, other numbers get − and + buttons, an enum gets a dropdown,
`EditableText` gets a text field, a string is shown read-only, and a
nested struct gets a collapsible section. Options live beside the type
in `zui_inspector`, and a misspelled field name there fails to compile.

`src/debug_panel.zig`

```zig
const zui_reflect = @import("zui_reflect");

const RenderTuning = struct {
    exposure: f32 = 0,
    contrast: f32 = 1,
    tone_map: enum { linear, reinhard, aces } = .aces,
    show_clipping: bool = false,
    preview_size: u16 = 1024,
    cache: CacheTuning = .{},
    frames_rendered: u64 = 0,

    pub const zui_inspector: zui_reflect.Options(@This()) = .{ .fields = .{
        .exposure = .{ .min = -4, .max = 4, .step = 0.1 },
        .contrast = .{ .min = 0.5, .max = 2 },
        .preview_size = .{ .label = "Preview edge (px)", .step = 256 },
        .frames_rendered = .{ .hidden = true },
    } };
};

const CacheTuning = struct {
    max_thumbnails: u32 = 256,
    evict_after_frames: u32 = 120,
};

fn debugPanel(app: *App, ui: *Ui) void {
    if (zui_reflect.inspector(widgets, ui, .of("render_tuning"), &app.render_tuning)) {
        app.renderer_settings_changed = true;
    }
}
```

<a id="zui-debug"></a>

### `zui_debug`: the element tree and what's under the pointer · *shipped*

`zui_debug.Inspector(Ui)` is a panel over `Frame.inspect`, floating at
the right edge of the window. It opens with the frame's diagnostics:
each limit exceeded, named by its `limits` field with what the frame
needed, the first element past it, repeated ids, an unbalanced tree and
refused publishes. Then come the fallbacks in effect: each optional
command the renderer does not draw and what was drawn instead, colors
clamped for a renderer without `zui_extended_color`, and whatever you
hand `setRunReport`, such as `zui_app`'s `Report` of what the host and
renderer lack. Below them it lists the element tree, one row per
element, indented by depth, with its name (its id in a build without
`-Dzui-debug`), kind and size, and above it the element under the
pointer: its rectangle, flags, and each field of its layout, decoration,
effects, floating and text style that differs from the default.
`observe` copies what it shows out of a frame after `endFrame`, so the
frame is released as usual, and `declare` declares the panel in the next
frame. Its own rows never appear in the tree, and while the pointer is
over the panel, the element it showed stays. It sits in your
application's state, sized by `limits.max_elements`, and allocates
nothing. Make `zui_debug.ZoneTimer(Inner)` the context's tracer and hand
it a clock with `useClock(io)`, and the panel adds a *Performance*
section: each zone that ran, the steps of `beginFrame` and `endFrame`
indented under them, with its time in the last frame and its mean and
peak over the last 60, in milliseconds. The timer passes every zone on
to `Inner`, so `zui_tracy.Tracer` still sees them, or to nothing for
`void`; with any other tracer the inspector keeps no times. On
`zui_app`, the `zuiObserve` hook hands you each frame on the UI thread
before it is submitted; in a loop of your own, call `observe` after
`endFrame`.

`src/app.zig`

```zig
const zui_debug = @import("zui_debug");

const ZoneTimer = zui_debug.ZoneTimer(zui_tracy.Tracer);
const Ui = zui.Context(zui_app.contextConfig(zui_gpu_renderer.Default, .{ .Text = Fonts, .features = .{ .Tracer = ZoneTimer } }));

const App = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = zui_gpu_renderer.Default;
    pub const Text = Fonts;

    inspector: zui_debug.Inspector(Ui) = .{},
    inspecting: bool = false,

    pub fn init(app: *App, start: zui_app.Start(App)) !void {
        app.* = .{};
        ZoneTimer.useClock(start.io);
    }

    pub fn zuiDeclare(app: *App, ui: *Ui) void {
        if (ui.chordPressed(.{ .key = .f12 })) app.inspecting = !app.inspecting;
        declareDocuments(app, ui);
        if (app.inspecting) app.inspector.declare(ui);
    }

    pub fn zuiObserve(app: *App, ui: *const Ui, frame: *const Ui.Frame) void {
        if (app.inspecting) app.inspector.observe(frame, if (ui.primaryPointer()) |pointer| pointer.position else null);
    }
};
```

The panel's theme is a `zui_debug.PanelTheme(FontId, Color)`, and it
reloads from a ZON file while the application runs. Set the inspector's
`theme_file` to a directory and a file name within it, have the host's
file watch publish that directory's changes into a
`zui_async.Stream(zui.FileChange, ...)` among your sources, and keep a
`zui_async.Latest` of the theme beside it. `declareWithThemeFrom` takes
their field names: it notes a change to the file, or a `.rescan`, and
draws the panel in the theme the `Latest` last delivered. Between
frames, `loadTheme(io)` reads and parses the file when it changed and
hands you the theme to publish, with no allocation; a file that does not
parse, as one caught half written, is an error you can log, and the
panel keeps its theme until the file changes again. In the file each
color is a `0xrrggbbaa` and every field is optional. A replay restyles
from the delivered theme without reading a file.

`src/debug_theme.zig`

```zig
const DebugTheme = zui_debug.PanelTheme(u16, zui.Color);

const Sources = struct {
    debug_theme_files: zui_async.Stream(zui.FileChange, .{ .capacity = 32 }) = .{},
    debug_theme: zui_async.Latest(DebugTheme) = .{},
};

fn watchDebugTheme(app: *App, io: std.Io) !void {
    app.inspector.theme_file = .{ .directory = try std.Io.Dir.cwd().openDir(io, "themes", .{}), .name = "debug.zon" };
    try Host.zuiFileWatch.watch(app.host, "themes", .of(&app.sources.debug_theme_files));
}

fn declareInspector(app: *App, ui: *Ui) void {
    app.inspector.declareWithThemeFrom(ui, .{ .file_changes = .debug_theme_files, .theme = .debug_theme });
}

fn loadBetweenFrames(app: *App, io: std.Io, waker: zui.Waker) void {
    if (app.inspector.loadTheme(io)) |loaded| {
        if (loaded) |theme| waker.wakeIf(app.sources.debug_theme.publish(theme));
    } else |err| std.log.warn("themes/debug.zon did not load: {t}", .{err});
}
```

`themes/debug.zon`

```zig
.{ .width = 420, .background = 0x101820e8, .heading = 0xffcc66ff }
```

<a id="new-app"></a>

### `zig build new` and `add`: an app from tested parts · *shipped*

From a clone of zui, `zig build new -- ../my-app` writes an app with a
window, navigation, settings and tests. In the app, `zig build add`
lists tested parts, screens, background work and a component, and
`zig build add -- live power` adds one under your name. `zig build test`
checks every screen in light, dark, high contrast, large text and narrow
windows, and `zig build look` draws them all into PNGs without a window.
`zig build guides` lists the guides for the zui you build on, and the
app's `AGENTS.md` points coding agents at them.

`src/screens.zig`

```zig
pub const Screens = struct {
    home: @import("screens/home.zig").Screen = .{},
    power: @import("screens/power.zig").Screen = .{},
    settings: @import("screens/settings.zig").Screen = .{},
};
```

<a id="zui-app"></a>

### `zui_app`: the whole loop from one call · *shipped*

You name a host and a renderer and write `zuiDeclare`, and `zui_app.run`
does the rest. It opens the window, builds records, submits on a render
thread when the renderer allows it, paces frames, sleeps when idle, and
reports once what it's running with and each limit exceeded. The
optional hooks are `init`, `deinit`, `zuiLoader` after each frame,
`zuiObserve` with each frame before it is submitted, for an inspector,
and `zuiRecord` for your own zoom and synthetic events. `contextConfig`
derives the `Config` from the renderer's declarations.

`src/app.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const zui_host = @import("zui_host");

pub const App = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = zui_gpu_renderer.Default;
    pub const Text = Fonts;
    pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Fonts, .Sources = AppSources }));

    sources: AppSources = .{},
    waker: zui.Waker = undefined,
    work: std.Io.Group = .init,
    settings: Settings = .{},
    zoom: f32 = 1,

    pub fn init(app: *App, start: zui_app.Start(App)) !void {
        app.waker = start.waker;
        try App.Host.zuiFileWatch.watch(start.host, "themes", .of(&app.sources.theme_files));
    }

    pub fn zuiDeclare(app: *App, ui: *Ui) void {
        declareShell(app, ui);
        renameDialog(app, ui);
        shortcuts(app, ui);
        handleSystemEvents(app, ui);
    }

    pub fn zuiLoader(app: *App, ui: *const Ui, io: std.Io) void {
        runLoader(app, ui, io);
    }

    pub fn zuiRecord(app: *App, record: *zui.RecordBuilder) void {
        record.params.zoom = app.zoom;
    }
};

pub fn main(init: std.process.Init) !void {
    try zui_app.run(App, init, .{
        .title = "Darkroom",
        .size = .{ 1440, 900 },
        .material = .window,
        .notify = zui_app.logNotice,
    });
}
```

Some of the notices it logs: *"limits.max_elements is 4096, but a frame
needed 5210; what fit was drawn"*, and *"the full source `import_log`
refused 12 publishes; raise its capacity"*.

<a id="many-windows"></a>

### Many windows · *shipped*

Declare `zuiDeclare(app, ui, window)` and every window gets a context of
its own: each hook takes the window, `zuiSources(app, window)` gives
each window its sources, and data shared between windows is published
into each. `Start(App).windows` opens and closes windows between frames,
never in declaration, and on a host with one window `open` is a compile
error unless guarded by `has_many_windows`. Each turn declares only the
windows with input or a frame due, then waits once for all; the run ends
with the last window. A renderer that keeps a swapchain per window
declares `zuiAttachSurface` and `zuiDetachSurface`.

`src/app.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_async = @import("zui_async");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const zui_host = @import("zui_host");

const WindowSources = struct { selection: zui_async.Latest(PhotoId) = .{} };

pub const App = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = zui_gpu_renderer.Default;
    pub const Text = Fonts;
    pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Fonts, .Sources = WindowSources }));

    windows: zui_app.Windows(App) = undefined,
    waker: zui.Waker = undefined,
    main_sources: WindowSources = .{},
    loupe_sources: WindowSources = .{},
    loupe: ?zui.WindowId = null,
    wants_loupe: bool = false,
    selected: ?PhotoId = null,

    pub fn init(app: *App, start: zui_app.Start(App)) !void {
        app.* = .{ .windows = start.windows, .waker = start.waker };
    }

    pub fn zuiSources(app: *App, window: zui.WindowId) *WindowSources {
        return if (window == app.loupe) &app.loupe_sources else &app.main_sources;
    }

    pub fn zuiDeclare(app: *App, ui: *Ui, window: zui.WindowId) void {
        if (window == app.loupe) return declareLoupe(ui, ui.source(.selection).get());
        if (declareLibrary(ui)) |photo| app.selected = photo;
        if (app.loupe == null and openLoupeClicked(ui)) app.wants_loupe = true;
    }

    pub fn zuiLoader(app: *App, _: *const Ui, window: zui.WindowId, _: std.Io) void {
        if (window != .main) return;
        if (app.wants_loupe and zui_app.Windows(App).has_many_windows) {
            app.wants_loupe = false;
            app.loupe = app.windows.open(.{ .title = "Loupe", .size = .{ 640, 640 } }) catch null;
        }
        if (app.selected) |photo| app.waker.wakeIf(app.loupe_sources.selection.publish(photo));
    }

    pub fn zuiWindowClosed(app: *App, window: zui.WindowId) void {
        if (window == app.loupe) {
            app.loupe = null;
            app.loupe_sources = .{};
        }
    }
};
```

On the native Windows and Linux hosts, Wayland and X11 alike, up to four
windows open at once, and the GPU renderer draws each through its own
swapchain on one device: two windows animating at once each draw at the
rate one alone does, a 144 Hz display's on Windows, and two idle windows
use next to no CPU.

<a id="own-loop"></a>

### Your own loop: stepping a `Session` · *shipped*

When an editor, a game engine or an existing app already owns the loop
and the window, step a `zui_app.Session(App)` from its frame instead of
calling `run`. Each `step` polls the host, declares and submits only the
windows that are due, and returns when it next wants to run, or null
once the window has closed. It never blocks, so you get `zui_app`'s
render thread, host requests and notices without handing it your loop.
The host is a small one over the window you already have: it declares
the window half (`zuiPoll`, `zuiWaker`, `zuiSurface`, `zuiApply`) and
neither `zuiWait` nor `zuiRun`. Calling `run` with it, or `wait`, is a
compile error that tells you to step a `Session`.

`src/panel.zig`

```zig
const zui_app = @import("zui_app");

pub fn runPanel(editor: *Editor, gpa: std.mem.Allocator, io: std.Io) !void {
    var session: zui_app.Session(PanelApp) = undefined;
    try session.start(.{ .gpa = gpa, .io = io }, .{ .title = "Outline" });
    defer session.stop();

    while (editor.running()) {
        editor.beginFrame();
        if (try session.step()) |next| editor.redrawAt(next) else break;
        editor.endFrame();
    }
}
```

A host whose platform owns the loop, as AppKit's or a browser page's
does, declares `zuiRun` instead, and `run` hands it a `zui.Driver` to
call from the platform's callbacks.

zui starts no thread of its own: the render task runs through the `Io`
you gave the session, which decides where it runs. To keep your own work
off zui's threads, read `session.threads()` once frames have run. It is
a `zui_app.Threads`, the thread the UI task (your `step`) and the render
task last ran on, as the OS numbers them. `render` stays null while
frames are submitted on the UI thread.

`src/scheduling.zig`

```zig
const threads = session.threads();
if (threads.render) |render_thread| scheduler.keepOff(render_thread);
```

<a id="contracts"></a>

## 06. The backend contracts

zui draws nothing and opens no windows itself. Renderers and hosts are
plain types checked at compile time, with conformance suites each runs
in its package's CI job. Today there are the GPU renderer in
`renderers/gpu/`, the CPU renderer in `renderers/cpu/`, the terminal
renderer and host in `renderers/terminal/` (keys, the mouse's three
buttons and wheel, focus and bracketed paste), and, in `hosts/native/`,
the native Windows host (message loop on its own thread, per-monitor
DPI, Mica, IME, clipboard, opening URLs, dropped files, file watching),
and the native Linux host, which connects to Wayland where a compositor
answers and to X11 otherwise (`ZUI_HOST_BACKEND=x11` or `wayland` forces
one); on Wayland (many windows, fractional and buffer scale, pointer,
wheel, keys through the compositor's keymap with their repeats, typed
text, focus, cursor shapes or built-in cursor images, a title bar of its
own where the compositor draws none, clipboard, dropped files, file
watching through inotify, notifications, the portal's file dialogs and
opening URLs, the environment from the desktop portal and UPower over
D-Bus, and signals, sleep and waking as lifecycle events), and on X11
many windows with the same pointer, wheel, keys, repeats, focus, cursor,
scale from `Xft.dpi`, clipboard through `CLIPBOARD`, files dropped
through XDND, environment, services and watching, drawn by the GPU
renderer through Vulkan or EGL; and, in `hosts/web/`, the web host,
which runs an application in a dedicated Web Worker drawing on the
page's canvas through the WebGL renderer in `renderers/webgl/` (pointer,
wheel, keys, text through a hidden field the IME composes in, cursor,
the page's environment, visibility as lifecycle, a lost WebGL context,
the clipboard and opening URLs).

<a id="renderer"></a>

### Writing a renderer · *shipped*

A renderer declares `zuiSubmit`, the surface kinds it draws into, and
optionally the extra commands it supports and its payload types.
`RenderCommand` is generated from exactly those declarations, so an
exhaustive `switch` names only what this renderer draws. A terminal
renderer handles five variants. A renderer declaring `zui_render_thread`
is submitted from a thread of its own by zui_app.

`zui-d3d11/src/renderer.zig`

```zig
const zui = @import("zui");

pub const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.win32);
    pub const zui_render_thread = true;
    pub const ImageHandle = TextureId;

    device: Device,
    batch: QuadBatch,
    scissors: ScissorStack,

    pub fn init(self: *Renderer, setup: zui.RendererSetup) !void {
        const surface = setup.surface orelse return error.SurfaceRequired;
        self.device = try .create(surface.path.native_window.win32.hwnd, setup.preferences.power);
    }

    pub fn zuiSubmit(self: *Renderer, surface: zui.Surface, frame: anytype) !void {
        _ = surface;
        self.batch.begin(&self.device);
        for (frame.commands()) |command| switch (command.payload) {
            .rectangle => |rectangle| self.batch.roundedRect(command.bounds, rectangle.color, rectangle.corner_radius),
            .border => |border| self.batch.roundedOutline(command.bounds, border.color, border.widths, border.corner_radius),
            .text => |text| self.batch.glyphs(command.bounds, text.content, text.style),
            .image => |image| self.batch.roundedTexturedQuad(command.bounds, image.handle, image.tint, image.corner_radius),
            .clip_begin => |rect| self.batch.pushScissor(self.scissors.push(rect)),
            .clip_end => self.batch.pushScissor(self.scissors.pop()),
        };
        try self.batch.present();
    }
};

pub fn config(overrides: zui.Config) zui.Config {
    comptime zui.checkRenderer(Renderer);
    var result = overrides;
    result.ImageHandle = Renderer.ImageHandle;
    return result;
}
```

Declaring
`pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .backdrop_blur })`
adds `gradient`, `shadow` and `backdrop_blur` arms to that switch, for
the [effects](#effects) elements declare. A backdrop blur averages the
pixels as the target stores them, sampling only inside its bounds. A
gradient's `colorAt` gives its color at any point, in OKLab, for a
renderer that draws it in strips. A renderer with shaders of its own
sets `pub const MaterialHandle` and declares `.material`; its `material`
arm gets the handle, the fallback color and the corner radius, for the
[materials](#materials) elements declare.

<a id="host"></a>

### Writing a host · *shipped*

A host polls the OS into a `RecordBuilder` without blocking, gives a
waker that producers call from any thread, hands out a surface, and
applies a frame's requests. Then it says who turns the loop: `zuiWait`,
to sleep as `NextFrame` says while `zui_app.run` loops; `zuiRun`, when
the platform owns the loop and the host calls the `zui.Driver` it is
handed from its callbacks; or neither, for a window whose application
steps a `Session` itself. A library that reports input as state rather
than events uses `InputSampler` to turn snapshots into the event log.
`checkHostAndRenderer` fails to compile when a host and renderer share
no surface kind.

`zui-glfw/src/host.zig`

```zig
pub const Host = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.embedded);
    pub const zui_capabilities: zui.HostCapabilities = .{ .windows = .one };

    window: *glfw.Window,
    sampler: zui.InputSampler = .{},
    sampled: [128]zui.Event = undefined,
    clock: Clock,

    pub fn init(self: *Host, io: std.Io, window: zui.WindowOptions) !void {
        self.window = try glfw.createWindow(window.size, window.title);
        self.clock = .start(io);
    }

    pub fn deinit(self: *Host) void {
        self.window.destroy();
    }

    pub fn zuiPoll(self: *Host, window: zui.WindowId, record: *zui.RecordBuilder) bool {
        _ = window;
        glfw.pollEvents();
        if (self.window.shouldClose()) return false;

        const now = self.clock.now();
        record.begin(.{ .now = now, .viewport = self.window.logicalSize(), .scale = @splat(self.window.contentScale()) });
        const sample: zui.InputSampler.Sample = .{
            .pointer = self.window.cursorPosition(),
            .buttons = self.window.pressedButtons(),
            .wheel = self.window.takeScroll(),
            .keys_pressed = self.window.takeKeysPressed(),
            .modifiers = self.window.modifiers(),
            .text = self.window.takeTypedText(),
        };
        for (self.sampler.sample(now, sample, &self.sampled)) |event| record.append(event);
        return true;
    }

    pub fn zuiWaker(self: *Host) zui.Waker {
        return .{ .context = self, .wakeFn = postEmptyEvent };
    }

    pub fn zuiWait(self: *Host, next: zui.NextFrame) void {
        switch (next) {
            .immediately, .next_display_frame => {},
            .at => |instant| glfw.waitEventsTimeout(self.clock.secondsUntil(instant)),
            .on_event => glfw.waitEvents(),
        }
    }

    pub fn zuiSurface(self: *Host, _: zui.WindowId) zui.Surface {
        return .embedded(.{ .pixel_size = self.window.framebufferSize() });
    }

    pub fn zuiApply(self: *Host, _: zui.WindowId, requests: zui.HostRequests) void {
        self.window.setCursor(requests.cursor);
        if (requests.text_input) |area| self.window.setImePosition(area.caret);
    }

    fn postEmptyEvent(_: *anyopaque) void {
        glfw.postEmptyEvent();
    }
};
```

<a id="conformance"></a>

### Conformance suites · *shipped*

A backend proves its contract by running zui's suite in its package's CI
job, through a harness that does what only the backend knows how to do.
The renderer suite draws a reference scene, deep clips and out-of-bounds
commands, then reads the pixels back. The host suite checks event order,
sticky and cross-thread wakes, and waits. A host whose platform owns the
loop runs the pushed suite, which hands its `zuiRun` a scripted
`zui.Driver` and checks that each step is scheduled as the one before
asked and that a lost surface is reported and given back; a host its
application steps runs the stepped suite, which checks that a poll never
blocks. All three renderers pass. `findRendererViolation` and
`findHostViolation` return the first violation instead of failing.

`zui-d3d11/src/conformance.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const Renderer = @import("renderer.zig").Renderer;

const Harness = struct {
    pub const config = Renderer.config;
    renderer: Renderer,
    target: OffscreenTarget,

    pub fn beginDraw(self: *Harness) zui.Surface { return self.target.surface(); }
    pub fn pixel(self: *Harness, point: [2]u32) zui.Color { return self.target.readPixel(point); }
};

test "the D3D11 renderer passes zui's renderer suite" {
    var harness: Harness = undefined;
    harness.init();
    defer harness.deinit();
    try zui_testing.expectRendererConforms(Renderer, &harness, .{ .gpa = std.testing.allocator, .io = std.testing.io });
}
```

The harness method signatures above are simplified. The exact set of
declarations a harness needs is listed in the doc comments of
`expectRendererConforms` and `expectHostConforms`. `renderers/terminal/`
and `renderers/gpu/` each have a `src/conformance.zig` you can copy.

A harness may also hand the renderer suite a reference,
`zui_draw.ConformanceReference`, the CPU reference drawing the same
frames. Then each scene is drawn at scales of 1, 1.25, 1.5 and 2, text
included, and every pixel is compared with the reference's within
`zui_testing.reference_tolerances`: 1 level for a rectangle's interior,
4 for an edge or a border, 2 for a gradient, a glyph, an image or a
shadow. A violation names the kind of primitive, the scale, the pixel
and both colors. `zui_draw.CpuRenderer` passes this way; the GPU
renderers adopt it as they move onto `zui_draw`.

```zig
pub fn reference(harness: *Harness) *zui_draw.ConformanceReference {
    return &harness.cpu_reference; // try harness.cpu_reference.init(gpa, &fonts, zui_testing.largest_reference_target);
}
```

<a id="tooling"></a>

## 07. Testing, remote rendering and profiling

The strongest part of the developer experience today. UIs are tested by
id and independent of fonts, sessions record and replay, frames travel
over a socket, and every step of a frame shows up in Tracy.

<a id="driver"></a>

### Driver tests by element id · *shipped*

`FixedMetricsText` makes every character 8×16 at size 16, so layout
assertions hold on any machine. `Driver` runs frames of your declare
function and synthesizes input aimed at elements by id: `click`,
`clickAt`, `tap`, `hover`, `drag`, multi-finger `dragFingers` and
`pinch`, `pressKeys`, `typeText`, `focus`, and `frameDelivering` to
inject source deliveries.

`tests/rename.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");

const TestUi = zui.Context(.{ .Text = zui_testing.FixedMetricsText(u16) });

test "renaming a photo from the context menu" {
    var text: zui_testing.FixedMetricsText(u16) = .{};
    var ui: TestUi = try .init(std.testing.allocator, std.testing.io, &text);
    defer ui.deinit(std.testing.allocator);
    var driver: zui_testing.Driver(TestUi) = .{ .ui = &ui };

    var app: TestApp = try .withPhotos(std.testing.allocator, &.{ "IMG_0001.jpg", "IMG_0002.jpg" });
    defer app.deinit();

    _ = try driver.frame(&app, TestApp.declare, &.{});
    app.context_menu = .{ .photo = 1, .position = .{ 100, 100 } };
    _ = try driver.click(&app, TestApp.declare, .of("menu_rename"));
    _ = try driver.typeText(&app, TestApp.declare, "Harbour at dusk");
    const frame = try driver.pressKeys(&app, TestApp.declare, &.{.enter});

    try std.testing.expectEqualStrings("Harbour at dusk", app.photos[1].file_name);
    try std.testing.expect(frame.rectOf(.of("rename_dialog")) == null);
}

test "the column slider snaps to whole columns" {
    var text: zui_testing.FixedMetricsText(u16) = .{};
    var ui: TestUi = try .init(std.testing.allocator, std.testing.io, &text);
    defer ui.deinit(std.testing.allocator);
    var driver: zui_testing.Driver(TestUi) = .{ .ui = &ui };
    var app: TestApp = .{};

    _ = try driver.frame(&app, TestApp.declare, &.{});
    _ = try driver.drag(&app, TestApp.declare, .of("columns"), .{ 0, 0.5 }, .{ 1, 0.5 });
    try std.testing.expectEqual(@as(u8, 10), app.settings.grid_columns);
}
```

<a id="snapshots"></a>

### Golden snapshots and command checks · *shipped*

`expectSnapshot` renders a frame's commands to one line each, naming
only the elements in the id set you pass, so unrelated internal ids
never break the golden output. `checkCommands` asserts structural
invariants: bounds are valid, clips are balanced, and each stacking
context's commands stay together.

`tests/toolbar.zig`

```zig
test "the toolbar's layout" {
    var text: zui_testing.FixedMetricsText(u16) = .{};
    var ui: TestUi = try .init(std.testing.allocator, std.testing.io, &text);
    defer ui.deinit(std.testing.allocator);
    var driver: zui_testing.Driver(TestUi) = .{ .ui = &ui };
    var app: TestApp = .{ .album_name = "Iceland" };

    const frame = try driver.frame(&app, TestApp.declareToolbar, &.{});
    try zui_testing.checkCommands(frame);
    try zui_testing.expectSnapshot(frame.commands(), zui.ids(.{ "toolbar", "import" }),
        \\rectangle id=toolbar x=0 y=0 w=800 h=44 color=#202028
        \\border id=toolbar x=0 y=0 w=800 h=44 color=#2c2c38
        \\text x=12 y=14 w=60 h=15 size=15 color=#ffffff "Darkroom"
        \\text x=80 y=15 w=42 h=13 size=13 color=#9a9aae "Iceland"
        \\rectangle id=import x=693 y=6 w=95 h=32 color=#2c2c3c
        \\text x=705 y=15 w=52 h=13 size=13 color=#ffffff "Import…"
        \\
    );
}
```

The golden text above is illustrative. The format, one line per command
in paint order, matches what `snapshot` writes.

For a whole frame committed as a file, `writeFrameSnapshot` writes the
same lines, every length to 1/64 unit so the file is the same in every
optimize mode and on every OS, under a header of the viewport, the
placement, the fonts' fingerprint and the glyphs' coverage, which you
give as values. `expectSnapshotMatches` compares it with the approved
file, printing the first lines that differ and naming the region whose
rectangle holds each, as the test card's snapshots do.

`tests/settings.zig`

```zig
test "the settings screen is its approved snapshot" {
    var text: zui_truetype.Text = .{};
    var ui: Ui = try .init(std.testing.allocator, std.testing.io, &text);
    defer ui.deinit(std.testing.allocator);
    var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
    var app: App = .{};
    const frame = try driver.frame(&app, App.declareSettings, &.{});

    var written: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer written.deinit();
    try zui_testing.writeFrameSnapshot(&written.writer, frame, zui.ids(.{ "sidebar", "content" }), .{
        .placement = .of(text.placement),
        .fonts_fingerprint = text.zuiFingerprint(),
        .glyph_coverage = null,
    });
    const regions = [_]zui_testing.SnapshotRegion{
        .{ .name = "sidebar", .rect = frame.rectOf(.of("sidebar")).? },
        .{ .name = "content", .rect = frame.rectOf(.of("content")).? },
    };
    try zui_testing.expectSnapshotMatches(@embedFile("snapshots/settings.txt"), written.written(), &regions);
}
```

A terminal's cells are the image, so they are compared exactly too.
`zui_terminal.writeSnapshot` writes a `CellBuffer` as text a reviewer
reads: its glyphs a row a line, then each row's backgrounds and the
foregrounds of its glyphs as runs of columns. `readSnapshot` reads it
back, and `writeSnapshotDifferences` names each cell that looks
different, its column, row and region, with the glyph and colors
expected and drawn, as the test card's terminal snapshots do.

`tests/settings_cells.zig`

```zig
test "the settings screen draws its approved cells" {
    const gpa = std.testing.allocator;
    var text: zui_terminal.Text = .{};
    var ui: Ui = try .init(gpa, std.testing.io, &text);
    defer ui.deinit(gpa);
    var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
    var app: App = .{};
    const frame = try driver.frame(&app, App.declareSettings, &.{});

    var drawn: zui_terminal.CellBuffer = .{};
    defer drawn.deinit(gpa);
    try drawn.resize(gpa, 80, 24);
    drawn.fill(.{ .foreground = app.background, .background = app.background });
    zui_terminal.render(&drawn, zui_terminal.default_cell_size, frame.commands());

    var approved: zui_terminal.CellBuffer = .{};
    defer approved.deinit(gpa);
    try approved.resize(gpa, 80, 24);
    try zui_terminal.readSnapshot(&approved, @embedFile("snapshots/settings.terminal.txt"));
    const regions = [_]zui_terminal.SnapshotRegion{
        .{ .name = "sidebar", .rect = frame.rectOf(.of("sidebar")).? },
    };
    var report: std.Io.Writer.Allocating = .init(gpa);
    defer report.deinit();
    const differing = try zui_terminal.writeSnapshotDifferences(&report.writer, &approved, &drawn, zui_terminal.default_cell_size, &regions, 20);
    if (differing != 0) std.debug.print("{s}", .{report.written()});
    try std.testing.expectEqual(0, differing);
}
```

### Pixels the same on every machine: the CPU reference · *shipped*

`zui_draw.CpuRenderer` draws a frame on the processor into pixels of its
own, for an `offscreen` surface: no GPU, no window and no display. It
computes every pixel as the spec writes it, in the same order on every
machine, so its pixels are identical in every optimize mode and on
x86-64, 32-bit x86, ARM64 and WebAssembly, and a test compares them
exactly, as the test card's approved images are. It draws gradients,
shadows, transforms, every corner shape, and colors past SDR white into
a half-float target; its images are `zui_draw.reference.Image`s, texels
you hand it. `zui_draw.png` writes and reads its pixels as a PNG to
commit.

`tests/settings_pixels.zig`

```zig
test "the settings screen draws its approved pixels" {
    const gpa = std.testing.allocator;
    var text: zui_truetype.Text = .{};
    var ui: Ui = try .init(gpa, std.testing.io, &text); // zui_app.contextConfig(zui_draw.CpuRenderer, .{ .Text = zui_truetype.Text })
    defer ui.deinit(gpa);
    var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
    var app: App = .{};
    const frame = try driver.frame(&app, App.declareSettings, &.{});

    var renderer: zui_draw.CpuRenderer = try .init(gpa, &text, .{ .target_size_limit = .{ 800, 600 } });
    defer renderer.deinit(gpa);
    renderer.clear_color = app.background;
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 800, 600 } }), frame);
    const drawn = renderer.sdrTarget();

    const approved = try zui_draw.png.read(gpa, @embedFile("snapshots/settings.png"));
    defer approved.deinit(gpa);
    try std.testing.expectEqualSlices([4]u8, approved.texels, drawn.texels);
}
```

<a id="replay"></a>

### Record and replay · *shipped*

`ui.relayTo(listener)` hands a listener each record as it is applied,
together with what each source delivered. `Recording` keeps them, and
`driver.replay` runs them again with no loader. A recorded session of
the tour replays to identical commands without starting any work. This
makes a bug report a file you can step through.

`tests/replay.zig`

```zig
test "a recorded import session replays to the same frames" {
    const gpa = std.testing.allocator;
    var recording: zui_testing.Recording(TestUi) = try .init(gpa, .{ .records = 600 });
    defer recording.deinit(gpa);

    var text: zui_testing.FixedMetricsText(u16) = .{};
    var live_ui: TestUi = try .init(gpa, std.testing.io, &text);
    defer live_ui.deinit(gpa);
    live_ui.relayTo(recording.listener());
    var live: zui_testing.Driver(TestUi) = .{ .ui = &live_ui };
    var live_app: TestApp = .{};
    _ = try live.click(&live_app, TestApp.declare, .of("import"));
    const last_live = try live.typeText(&live_app, TestApp.declare, "~/Pictures/Iceland");
    const expected_count = last_live.commands().len;

    var replay_ui: TestUi = try .init(gpa, std.testing.io, &text);
    defer replay_ui.deinit(gpa);
    var replay: zui_testing.Driver(TestUi) = .{ .ui = &replay_ui };
    var replay_app: TestApp = .{};
    var last_replayed: *const TestUi.Frame = undefined;
    for (recording.records()) |*record| last_replayed = try replay.replay(&replay_app, TestApp.declare, record);

    try std.testing.expectEqual(expected_count, last_replayed.commands().len);
}
```

<a id="wire"></a>

### `zui_wire`: sessions as bytes · *shipped*

`zui_wire` writes records in and frames out as bytes, with each frame
encoded as the changes from the one before. The tour averages 240 bytes
a frame against 24 KB for full frames. The header carries a fingerprint
of the fonts, so a reader that measures with other fonts refuses the
stream instead of drawing misplaced text.

`src/session_recorder.zig`

```zig
const zui_wire = @import("zui_wire");

const SessionRecorder = struct {
    encoder: zui_wire.Encoder(Ui),
    file_writer: *std.Io.Writer,

    fn start(self: *SessionRecorder, gpa: std.mem.Allocator, fonts: *const Fonts) !void {
        self.encoder = try .init(gpa);
        try zui_wire.writeHeader(self.file_writer, zui_wire.fingerprintOf(fonts));
    }

    fn onRecord(self: *SessionRecorder, record: *const Ui.FrameRecord) void {
        self.encoder.writeRecord(self.file_writer, record) catch {};
    }

    fn onFrame(self: *SessionRecorder, frame: *const Ui.Frame) void {
        self.encoder.writeFrame(self.file_writer, frame) catch {};
    }
};

fn playBack(gpa: std.mem.Allocator, reader: *std.Io.Reader, renderer: *Renderer, surface: zui.Surface) !void {
    var decoder: zui_wire.Decoder(Ui) = try .init(gpa, .of(Ui));
    defer decoder.deinit(gpa);
    try zui_wire.readHeader(reader, zui_wire.fingerprintOf(renderer));
    while (try decoder.next(reader)) |message| switch (message) {
        .record => {},
        .frame => |frame| try renderer.zuiSubmit(surface, frame),
    };
}
```

<a id="remote"></a>

### Running in one process, drawing in another · *shipped*

`zui_wire.Host(Ui)` is a host whose surface is a socket, and
`zui_wire.Renderer(Ui)` writes frames into it. On the other end,
`zui_wire.Client(Ui)` joins any real host and renderer to the socket,
sending input one way and drawing frames that come back. the native
hosts'`zig build remote` runs the tour this way. The wire renderer
declares `Ui`'s commands, colors and payload types, so an application
with images, custom payloads or materials runs over the wire unchanged.
A frame carries its chrome regions, which the client hands to its own
host, so a remote window can draw its own title bar. The wire host
passes the host conformance suite.

`tools/remote_viewer.zig`

```zig
pub fn main(init: std.process.Init) !void {
    var host: NativeHost = undefined;
    try host.init(init.io, .{ .title = "Darkroom (remote)", .size = .{ 1440, 900 } });
    defer host.deinit();
    var renderer: Renderer = undefined;
    try renderer.init(.{ .gpa = init.gpa, .io = init.io, .surface = host.zuiSurface(.main) });
    defer renderer.deinit();

    const stream = try connectTo(init.io, "127.0.0.1:7420");
    var client: zui_wire.Client(Ui) = undefined;
    try client.init(init.gpa, init.io, stream, .{
        .waker = host.zuiWaker(),
        .fingerprint = zui_wire.fingerprintOf(&renderer),
    });
    defer client.deinit();

    while (try client.frame(&host, &renderer)) {}
}

// On the application side, zui_app runs it unchanged:
const RemoteApp = struct {
    pub const Host = zui_wire.Host(Ui);
    pub const Renderer = zui_wire.Renderer(Ui);
    // ...the same zuiDeclare as App
};
```

<a id="browser"></a>

### Running in a browser · *shipped*

The web host, `zui_web.Host` in `hosts/web/`, runs an application in a
browser, as the tour runs on the published page. The application is
built for `wasm32-freestanding` with shared memory and runs in a
dedicated Web Worker, drawing through `zui_webgl.Renderer` on the canvas
its page transferred: the GPU renderer on WebGL 2, with the shaders
every GPU backend draws with, its pixels the CPU reference's within the
renderer suite's tolerance. The host's loop is the worker's event loop:
`zuiRun` yields to it, and the worker takes each turn on an animation
frame, at a timer or on the page's input as the application's
`ui.nextFrame()` says, so the page sleeps between frames as a native
host does. The page sends the canvas's input, its size and
`devicePixelRatio`, its media queries, language, direction, focus and
visibility, and shows the cursor the frame asks for. Tasks take turns on
threads that are workers sharing the module's memory, which a browser
allows only on a cross-origin isolated page, so the published page
isolates itself with a service worker. Its tasks run only while a turn
waits for them, on an `Io` that steps to the worker's clock, so the host
also wakes when the earliest of their sleeps ends.

`src/darkroom_worker.zig`

```zig
// Built for wasm32-freestanding with shared memory, and run in the worker
// the page starts with `runOnHost(canvas, new URL("darkroom.wasm", location.href), show)`.
const Darkroom = struct {
    pub const Host = zui_web.Host;
    pub const Renderer = zui_webgl.Renderer;
    pub const Text = zui_truetype.Text;

    pub fn zuiDeclare(app: *Darkroom, ui: *Ui) void {
        app.declare(ui);
    }
};

pub const std_options = zui_web.worker.std_options;
pub const os = zui_web.worker.os;

export fn zuiWebRun() void {
    const setup = zui_web.worker.setup(.{ .task_threads = 4 }) catch |err| return zui_web.worker.fail(err);
    zui_app.runWith(Darkroom, setup, .{ .title = "darkroom" }) catch |err| zui_web.worker.fail(err);
}
```

A module of your own can also draw its frames in the same WebAssembly
instance, with no wire between: `zui_webgl.Renderer` draws into a `.web`
surface, the canvas the page lent the WebGL 2 backend's executor by its
id with `registerCanvas`, through the imports `webgl2Imports` gives the
module.

`src/sketchpad.zig`

```zig
const Ui = zui.Context(zui_app.contextConfig(zui_webgl.Renderer, .{ .Text = zui_truetype.Text }));
var renderer: zui_webgl.Renderer = .{};

export fn sketchpadInit() bool {
    const canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 1280, 800 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };
    renderer.init(.{ .gpa = std.heap.wasm_allocator, .io = .failing, .surface = canvas }, &text) catch return false;
    return true;
}

export fn sketchpadDraw() void {
    ui.beginFrame(&.{ .params = params }, &app.sources);
    app.declare(&ui);
    const frame = ui.endFrame();
    defer ui.release(frame);
    renderer.zuiSubmit(.{ .window = .main, .pixel_size = .{ 1280, 800 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } }, frame) catch {};
}

// On the page, before sketchpadInit:
//   registerCanvas(0, canvas);
//   const { instance } = await WebAssembly.instantiateStreaming(fetch("sketchpad.wasm"), webgl2Imports(() => instance.exports.memory));
```

<a id="tracy"></a>

### Profiling with Tracy · *shipped*

A tracer is a type with `zuiBegin` and `zuiEnd` that sees every step of
`beginFrame` and `endFrame` as a zone. `zui_tracy.Tracer` sends them to
Tracy. Without a tracer, zones are zero-sized and compile to nothing.
Behind it, CI counts instructions per benchmark under Callgrind and
fails on more than 2% growth over the parent commit.

`src/main.zig`

```zig
const zui_tracy = @import("zui_tracy");

pub const Ui = zui.Context(.{
    .Text = Fonts,
    .features = .{ .Tracer = zui_tracy.Tracer },
});

fn present(renderer: *Renderer, surface: zui.Surface, frame: *const Ui.Frame) !void {
    try renderer.zuiSubmit(surface, frame);
    zui_tracy.frameMark();
}
```

Build with `-Dzui-tracy=true` to link Tracy's client, then connect
profiler 0.14.1.

<a id="profile"></a>

### Profiling with `zui_profile` · *shipped*

`zui_profile` is zui's own profiler. Its tracer records zui's zones into
a ring for each thread, `zone(@src())` and `mark` record the
application's, and a writer copies the rings to a raw trace through the
application's `Io`. Recording takes no lock and makes no system call; a
ring the writer has not emptied drops records and counts them, and never
waits. Without `-Dzui-profile=true`, the tracer is `void` and every call
compiles to nothing.

`src/main.zig`

```zig
const zui_profile = @import("zui_profile");

pub const Ui = zui.Context(.{
    .Text = Fonts,
    .features = .{ .Tracer = zui_profile.Tracer },
});

pub fn main(init: std.process.Init) !void {
    try zui_profile.init(init.gpa, init.io, .{ .path = "harbor.trace" }, .{ .name = "harbor" });
    defer zui_profile.deinit();
    try run(init.gpa, zui_profile.Io(init.io));
}

fn decodeThumbnail(bytes: []const u8, into: *Image) !void {
    const zone = zui_profile.zone(@src());
    defer zone.end();
    try png.decode(bytes, into);
}
```

`zui_profile.Io(init.io)` records each of the `Io`'s operations, the
tasks it starts and every await, with the call stack it waited at, so a
frame that blocks on a read is in the trace however asynchronous the
code meant to be; on Linux the scheduler's switches join them. Build
with `-Dzui-profile=true`. An application on `zui_app` writes
`zui-profile.trace` with no code of its own, and `zui_profile.format`
reads a trace back.

On Linux, each zone's begin and end also read the hardware counters an
application asks for in `Config.counters`, by `rdpmc` where the kernel
allows it, so each zone has its instructions per cycle and its cache
misses; each thread's cycles are sampled with their call stacks, so code
no zone marks is in the trace too; and on Intel, loads that miss are
sampled with the address they read, which `region` names. The trace says
what the run could not have, and why.

`src/thumbnails.zig`

```zig
pub const profile: zui_profile.Config = .{
    .counters = .initMany(&.{ .instructions, .llc_misses }),
    .sampling = .{ .frequency_hz = 2000 },
};

fn fillCache(cache: *ThumbnailCache) void {
    zui_profile.region("thumbnail cache", cache.bytes());
}
```

After the run, `zui-profile report harbor.trace` writes `report.md`, for
a person, and `report.json`, for an agent, beside the trace. Both lead
with the findings, ranked by their time on the UI thread, each with its
source location, the frames it happened in and what fixing it would
save: a slow zone, a wait on the UI thread, loads that miss, a hot
function, reads in series, a limit near or past its value, records
dropped. Frame times, zones and functions, I/O and waits, cache
behavior, limits and the collector's own cost, which is subtracted,
follow. A machine that was not steady, or a capability the run lacked,
is said at the top of both.

`zui-profile query harbor.trace --explain-frame slowest` says what the
slowest frame did, in order, and `--top`, `--zone`, `--frames` and
`--compare` answer the rest, as text or, with `--json`, in the report's
shapes; `--compare` judges a change between two runs by
`bench-compare`'s statistics.

`zui-profile view harbor.trace` writes both reports and opens the viewer
on the run: the findings, each linking to its source and its frames; a
timeline of every thread, with zones nested as a flame chart, I/O, waits
and marks; a frame explained; the frame times against the display frame;
the zones and functions, sortable; and the limits' high-water marks. A
run ends by starting it itself when `zui-profile` is on the `PATH`.

<a id="gaps"></a>

## 08. Declared but not working yet

These names compile, but they don't do anything yet. This list is from
`ARCHITECTURE.md` §7 and the roadmap.

- **A host that runs its own loop**: `zuiRun` and the `zui.Driver` it is
  handed, with `suspendSurfaces` and `resumeSurfaces` for a surface the
  platform takes away, compile and pass `zui_app`'s tests against a
  scripted host, but no shipped host declares `zuiRun` yet; macOS, iOS
  and Android's are to come.

- **The drawing stage, `zui_draw`**: `SceneBuilder` builds any frame's
  commands into 64-byte primitives in batches, with clip, transform and
  texture tables, in memory fixed at `init`, and reports what it left
  out and what it lowered for the device in its own `Diagnostics`. The
  CPU reference executes its scenes on the processor (above), but no
  window's renderer draws through it yet, and no GPU backend executes
  its scenes yet.

  ```zig
  const zui_draw = @import("zui_draw");

  var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = try .init(gpa, .{});
  defer builder.deinit(gpa);

  const frame = ui.endFrame();
  builder.build(frame.commands(), frame.params, &text, .{ .corner_shapes = .initOne(.round) });
  const scene = builder.scene();
  try scene.diagnostics.check();
  for (scene.batches) |batch| myBackend.draw(scene, batch);
  ```

- **Paths, and curves from `zui_curves`**: `ui.path` and `ui.beginPath`
  draw lines, curves, fills, dashes and trails in an element, and
  `zui_curves` writes NURBS, Catmull-Rom and Hermite curves onto a
  path's builder. The CPU reference draws them as segments and bands;
  every GPU backend still gets each path as rectangles, and building
  them is slower than their budgets.

  ```zig
  const zui_curves = @import("zui_curves");
  const Ui = zui.Context(.{ .limits = .{ .max_path_points = 4096, .max_paths = 64 }, .commands = .initOne(.path) });

  ui.open(.{ .id = .of("route"), .layout = .{ .sizing = .grow_both } });
  ui.path(history, .{ .stroke = .{ .width = 1.5, .color = muted } });
  var route = ui.beginPath(.{ .stroke = .{ .width = 2, .color = accent, .cap = .round } });
  zui_curves.catmullRom(&route, waypoints);
  route.end();
  ui.close();
  ```

- **Content streams from elsewhere**: a producer in another process, and
  a stream the system composites as a layer of its own, are to come. A
  stream drawn in your own process [works now](#content-streams).

- **The GPU contract, `zui_gpu`**: a backend for each graphics API is
  checked by `zui.checkGpu`; `Gpu(.{ ... })` names a set of them and
  keeps the first that starts at run time, reporting why each earlier
  one failed; an image and a material are `zui_gpu`'s own handles, made
  without naming any backend's types. Besides the recording backend,
  which draws nothing, `zui_gpu_gl.OpenGl` draws on OpenGL 3.3 and
  `zui_gpu_gl.OpenGlEs` on OpenGL ES 3.0, into textures and into the
  Wayland or X11 window named as `StartOptions.surface`;
  `zui_gpu_direct3d.Direct3D12` draws on Direct3D 12 into textures and
  Win32 windows, and `zui_gpu_vulkan.Vulkan` on Vulkan 1.3 into textures
  and Wayland, X11 and Win32 windows; `zui_gpu_webgl.WebGl2` draws on
  WebGL 2 in a page, and `zui_gpu_renderer` draws through them; zui's
  own WebGPU and Metal backends are to come.

  ```zig
  const zui_gpu = @import("zui_gpu");
  const Ui = zui.Context(.{ .ImageHandle = zui_gpu.Image, .MaterialHandle = zui_gpu.Material, .commands = .initOne(.material) });

  var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{}) }) = .{};
  try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
  defer gpu.stop();

  const portrait = try gpu.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels });
  const glow: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
  ui.image(.{ .handle = portrait });
  ui.open(.{ .decoration = .{ .background = .rgb(0x10304a), .material = glow } });
  ```

- **A model for an application's actions, `zui_assist`**: a model from
  any provider is checked by `zui_assist.checkModel`, answers a
  `Conversation` in pieces through an `AnswerSink` into
  `zui_assist.Answers`, a source that relays and replays, and has each
  tool call checked against its tool's JSON Schema by `ToolCallChecker`.
  `RecordingModel` answers from a file of JSON lines, and
  `zui_assist.testing.expectModelConforms` runs the contract's suite on
  any model. Nothing runs a model yet: the actions, plans and grants
  that would are to come.

  ```zig
  const zui_assist = @import("zui_assist");

  const HarbourModel = struct {
      pub fn zuiTurn(self: *HarbourModel, io: std.Io, conversation: *const zui_assist.Conversation, answer: zui_assist.AnswerSink) zui_assist.TurnError!void {
          try self.client.start(io, conversation, answer);
      }
      pub fn zuiCancel(self: *HarbourModel, turn: zui_assist.TurnId) void {
          self.client.cancel(turn);
      }
  };

  test "the harbour's model answers from its recording" {
      var scratch: [4096]u8 = undefined;
      var model: zui_assist.RecordingModel = .init(@embedFile("plan-week.jsonl"), &scratch);
      try zui_assist.testing.expectModelConforms(zui_assist.RecordingModel, &model, .{ .io = std.testing.io });
  }
  ```

- **The journal of an agent's runs, `zui_assist.Journal`**: an
  application's `zuiJournal` names its domains, checked by
  `zui_assist.checkJournal`: plain data is taken by name, its schema
  written once, and anything else by its own `zuiSnapshot` and
  `zuiRestore`, rows by a `u64` key. A run's domains are taken before
  and after it, its steps recorded, and `takeBack` undoes it whole or
  takes back one domain or one row, in this session or from the run's
  bytes in another, asking before it overwrites what changed since, and
  journaling itself as the person's run. Nothing calls it yet: the
  runner of plans and actions, the storage that keeps runs for days and
  the history page are to come.

  ```zig
  const Vessel = struct { id: u64, berth: u8 = 0 };

  const VesselTable = struct {
      rows: struct { buffer: [256]Vessel = undefined, len: u16 = 0 } = .{},

      pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };
  };

  pub fn zuiJournal(app: *App) struct { vessels: *VesselTable } {
      return .{ .vessels = &app.vessels };
  }

  var journal: zui_assist.Journal(App, .{ .application_name = "Harbour" }) = try .init(gpa);
  _ = try journal.beginRun(.{ .agent_id = 3, .agent_name = "Claude Code", .what = "Berth the arrivals" });
  journal.touch(app, .vessels);
  app.berthArrivals();
  const run = journal.endRun(app, .done, now_ns);

  try journal.open(run);
  _ = try journal.takeBack(app, .{ .item = .{ .domain = .vessels, .key = harbour_light } }, .{});
  ```

- **The profiler's later parts**: `zui-profile record` and `run`, and
  the reports' startup and closing, are to come; `zui-profile` names
  addresses only from DWARF, and on Windows nothing is sampled yet.

- **Still to come**: Multi-line text editing, the inspector over the
  wire, and more hosts (Linux and web; macOS later).

<a id="dx"></a>

## 09. How the DX is coming along

### Working well

- The declaration API is small: four calls and struct literals cover
  most layouts, and `defer ui.close()` keeps helpers tidy.
- Mistakes surface at compile time with exact, actionable messages, down
  to a misspelled inspector option.
- No surprises at run time: no allocation after init, limits that draw
  what fits and say which number to raise, and zui_app reports each one
  once.
- Sources are a clean answer to async data in immediate mode. Reading
  records demand, the loader starts work, and nobody blocks.
- Testing is unusually strong: tests by id that don't depend on fonts,
  golden snapshots, record and replay, and conformance suites for
  backends.

### Rough edges

- Writing UI by hand in core is verbose. Nested
  `.layout = .{ .sizing = .{ .width = ... } }` literals pile up, and
  static styles are the main relief today.
- Interactive elements take three steps: declare, query by id, then pick
  colors from the state yourself. Widgets hide it, but there is nothing
  in between.
- `labeledRow` leaves you to close the row, an asymmetry that's easy to
  get wrong.
- Only the GPU and CPU renderers draw gradients, shadows and transforms
  so far; the terminal renderer shows a gradient as one flat color and
  no shadow, and draws an element as laid out. Only the GPU renderers
  blur a backdrop or draw a material; the others draw its tint or its
  fallback background.
- There are no samples yet. Start an app with `zig build new`; the tour,
  in `apps/tour/`, which every renderer and host runs, is the fullest
  reference.
