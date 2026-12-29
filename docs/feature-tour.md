AaronJClausen/zui · Zig 0.16

# zui Feature Tour

Everything a zui consumer can build with today, one feature at a time,
each shown in the code you would write. The examples follow one running
application: **Darkroom**, a photo library with albums, a thumbnail
grid, a viewer and a settings panel.

> **How to read the snippets.** Application names (`App`, `Photo`,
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

A limit that must be a power of two, such as `state_slots`, is checked
at compile time (see [compile errors](#compile-errors)).

<a id="elements"></a>

### Elements, layout and decoration · *shipped*

Each frame you declare a tree. `open` and `close` bracket a container,
`box` is a leaf, and `text` is a leaf with content. An element is a
struct literal: `layout` sets direction, sizing, padding, gap and
alignment, and `decoration` sets background, border and corner radius. A
border's `between_children` draws a divider between each two children,
centered in the gap; with no `widths` it draws the dividers alone. A
border's `offset` draws it that far outside the element, as a focus
ring, taking no space. `defer ui.close()` keeps the tree balanced.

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

Each axis takes one `Sizing` rule, with optional `min` and `max`. `grow`
starts from the content and adds a share of the free space, and
`grow_equal` shares the whole width, so columns come out equal whatever
they hold.

| Rule | Behaves like | Use it for |
|---|---|---|
| `.fit` | shrink-wrap | buttons, labels, the default |
| `.fixed(44)` | a fixed length | toolbars, icons, thumbnails |
| `.percent(0.3)` | a share of the parent | split panes |
| `.grow` | CSS `flex: auto` | spacers, a content area |
| `.grow_equal` | CSS `flex: 1` | equal columns |
| `.growWeighted(3)` | `flex-grow: 3` | uneven splits |
| `.fitBetween(180, 320)` | fit, clamped | a sidebar that respects its content |
| `.fitPreferring(240)` | CSS `flex-basis` | a control as wide as its widest state, narrowing when the room runs out |
| `.aspectRatio(16.0 / 9.0)` | CSS `aspect-ratio`, on the height | a video frame at whatever width it gets |
| `ui.shareWidth(.of("labels"), .shared)` | a CSS grid column | labels or controls in different rows, all as wide as the widest |
| `ui.keepAsWideAs(field_id)` | `min-width` of another element's width | a list at least as wide as the field it opens from |
| `ui.padWhenOverflowing(list_id, .y, 12)` | CSS `scrollbar-gutter`, only while it scrolls | content kept clear of a scrollbar |

`shareWidth` is a call after `open`, not a rule: it puts the element in
a track named by an id, and every member takes the widest one's width,
within its own `min` and `max`, in the frame it first appears. A member
narrows alone when its own row lacks the room. One that is fixed, a
percentage or growing keeps its width, as does any member given `.own`;
`.own_uncounted` also keeps it out of the widest. `keepAsWideAs` and
`padWhenOverflowing` are calls after `open` too, and are right in the
frame they are first made.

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

fn photoFacts(ui: *Ui, photo: *const Photo) void {
    const facts = [_][2][]const u8{ .{ "Camera", photo.camera }, .{ "Exposure", photo.exposure } };
    for (facts) |fact| {
        ui.open(.{ .layout = .{ .child_gap = 8 } });
        defer ui.close();
        ui.open(.{});
        ui.shareWidth(.of("photo.fact_names"), .shared);
        ui.text(fact[0], .{ .size = 13 });
        ui.close();
        ui.text(fact[1], .{ .size = 13 });
    }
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
your own code. Without the feature, `wrapChildren` fails to compile.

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
replaces the style's.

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
the bottom up as shadow, backdrop blur, background, gradient, then the
element's content. A `backdrop_blur` is frosted glass: it blurs what zui
drew beneath the element, within its rounded box, and lays its `tint`
over it. Its `radius` is the blur's standard deviation, up to 512
pixels, and a wide blur costs the GPU less than one with a radius of 4.
The effects are copied when the element is declared, so a pointer to a
local works. Up to `limits.max_effects` elements a frame keep their
effects, 256 by default; past it, an element is drawn without them and
the diagnostics name the limit. A renderer that declares `.gradient` and
`.shadow` in `zui_commands` gets those commands. For any other renderer,
a gradient is lowered to a rectangle in its middle color and a shadow to
nothing, and `frame.diagnostics.lowered` names what was lowered. A
renderer that does not declare `.backdrop_blur` draws the tint alone, so
pick a tint that reads well unblurred.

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
in and its neighbours stay put. A pointer hits a transformed element
where it is drawn, through nested transforms and the clips around them.
A renderer that declares `.transform` gets `transform_begin` and
`transform_end` around the element's commands, and
`Transform.affine(bounds)` maps the element as laid out to where it is
painted. For any other renderer, the element is drawn and hit as laid
out, and `frame.diagnostics.lowered` names `.transform`.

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
so a helper that returns an element names `Ui.Element`.
`zui_gpu_renderer.Default` and `zui_webgl.Renderer` take a
`zui_gpu.Material`: a pattern between two colors (`solid`, `sheen`,
`aurora`) moved by a phase the application turns, made by
`zui_gpu.Material.PatternMaterial`'s `material()`.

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
of any box, and draws such a part `round` whatever its shape: a circle
or a capsule, never a squircle. A renderer names the shapes it draws in
`zui_corner_shapes`, always with `.round`, and `zui_app.contextConfig`
carries them into `Config.corner_shapes`; only then do its commands
carry `corner_shape`, so a context whose renderer draws round corners
alone emits the same commands as before. A shape the renderer does not
draw is drawn round, and `frame.diagnostics.lowered_corner_shapes` names
it. `zui.cornerShapeOf(payload)` reads a command's shape either way.
`Tokens.look` gives each part its shape role's shape with its radius.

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

With `features.nested_corners` on, nested corners are concentric: a part
inside a rounded part keeps the same gap to it at the corner's 45° point
as along its sides. A radius changes across a gap g by g ×
`CornerShape.radiusPerGap()`: 1 for `round`, about 1.84 for `continuous`
and 2 − √2 for `chamfer`, and a focus ring follows its element by the
same factor. The corner size is a target the innermost parts take;
`Decoration.nested_corners = .{ .lead = .children }` makes a part
enclose them, each corner the radius of the decorated child laid against
its padding there plus the gap, looking through undecorated rows, and
its own `corner_radius` where no child leads, held clear of every child,
so text never crosses it; a square target stays square. `Tokens.look`
asks it of every padded `container` and `popup`, so a card, a menu, a
dropdown's list and the command palette enclose what they hold at every
corner size. A child that names its own radius keeps it, and its parent
nests around it. Inward, `.nested_corners = .{}` (`.lead = .parent`)
gives an element corners concentric with its nearest decorated
ancestor's, so a card of radius 16 with padding 6 gives its filling
`round` child 10; a corner the element does not reach, or below
`minimum`, takes `minimum`. A row or column without a decoration is
passed over. `frame.drawnCornerRadius(index)` reads the radius an
element was drawn with. With the feature off, declaring the field fails
to compile with "zui: Decoration.nested_corners needs
Config.features.nested_corners = true". With it on, `Ui.Decoration` is
the context's own type, as it is with materials, so a `zui.Decoration`
such as a look's is copied in field by field.

`src/ui/library.zig`

```zig
const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .features = .{ .nested_corners = true } }));

fn albumCard(ui: *Ui, album: *const Album) void {
    ui.open(.{ .id = .of(album.name), .decoration = .{ .background = .rgb(0x23232d), .corner_radius = .all(16) }, .layout = .{ .direction = .top_to_bottom, .padding = .all(6), .child_gap = 6 } });
    defer ui.close();
    ui.box(.{ .decoration = .{ .background = album.tint, .nested_corners = .{} }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(120) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0x2e2e3a), .nested_corners = .{ .minimum = 4 } }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(28) } } });
}

fn albumMenu(ui: *Ui, albums: []const Album) void {
    ui.open(.{ .id = .of("albums.menu"), .decoration = .{ .background = .rgb(0x23232d), .corner_radius = .all(16), .nested_corners = .{ .lead = .children } }, .layout = .{ .direction = .top_to_bottom, .padding = .all(4) } });
    defer ui.close();
    for (albums, 0..) |album, index| ui.box(.{ .id = .indexed("album", index), .decoration = .{ .background = album.tint, .corner_radius = .all(8) }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) } } }); // the menu's corners: 12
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
shows HDR; `surface.format` says which it chose. The host reports
`ui.environment().hdr_headroom`, the display's peak over SDR white (1 in
SDR), so a theme can tell how bright a highlight may go.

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
the element. With it, a frame also counts the ids you asked `clicked`,
`pressed`, `click`, `contextRequested`, `doubleTapped` or `manipulation`
about whose elements declare nothing that gives them a hit region, so
the query can only answer false:
`frame.diagnostics.silent_input_queries` is their number and
`frame.silentInputQueryIds()` lists them, and the inspector panel names
them.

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
line height, color, wrap mode, alignment and decoration; `.ellipsis`
keeps one line and, given less room than the text, cuts it at a
character boundary and ends it in "…". A decoration underlines or
strikes each wrapped line where its font says, in the text's color and
the font's thickness unless it names its own, and never changes how the
text measures; a terminal draws it as a cell attribute. An underline
leaves a gap around each letter that crosses it, such as a g or a j,
unless its `skips_ink` is false. Measurements go through two caches, one
per segment and one per whole string. With a thread-safe text contract,
a cold frame with many misses measures them in parallel.

`ui.paddedText` also takes padding, which holds the lines off the edges
of the text's own element, so an indented or nudged label needs no
element around it.

- `ui.text`
- `ui.paddedText`
- `Ui.TextStyle`
- `TextWrap`
- `zui.TextDecoration`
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
    ui.text(photo.path, .{ .size = 12, .wrap = .ellipsis, .color = .rgb(0x9a9aae) });

    var buffer: [64]u8 = undefined;
    const dimensions = std.fmt.bufPrint(&buffer, "{d} × {d}", .{ photo.width, photo.height }) catch "";
    ui.text(dimensions, .{ .size = 12, .alignment = .end });
    if (photo.is_rejected) ui.text("Rejected", .{ .size = 12, .decoration = .strike });
    if (photo.is_favorite) ui.text("Favorite", .{ .size = 12, .decoration = .{ .line = .underline, .color = .rgb(0xf5b942), .thickness = 2, .skips_ink = false } });
    ui.paddedText("Shot in RAW", .{ .size = 12 }, .{ .left = 12, .top = 4 });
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
`zuiSegment`, text breaks after spaces. With it, the type chooses the
break points, so CJK and Thai can wrap between characters. A misspelled
declaration such as `zui_threadsafe` is a compile error rather than
silently ignored.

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
in Atkinson Hyperlegible Regular as font 0. `zui_fonts` bundles Atkinson
Hyperlegible in regular, bold, italic and bold italic, Liberation Mono,
Comic Neue regular and bold, and a subset of Tabler Icons; only the ones
you reference are embedded. Each renderer declares how it places glyphs,
on the pixel grid or one per terminal cell, and the text lays out for
it; a renderer has no fonts of its own. Its fingerprint covers its fonts
and placement, so a remote renderer with other fonts refuses your
stream. The `zui` dependency re-exports it:
`zui.module("zui_truetype")`. Every face of a collection loads:
`Face.countIn(bytes)` says how many a `.ttc` holds and
`text.addFontInCollection(bytes, 1)` adds its second. Bytes that are not
a font are refused with `error.InvalidFont`, and a malformed glyph is
drawn blank, never read past the font's end.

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
`image` command.

`src/ui/viewer.zig`

```zig
const HistogramPayload = struct { photo_id: u64, channel: Channel };

pub const Ui = zui.Context(.{ .Text = Fonts, .ImageHandle = Texture, .CustomData = HistogramPayload, .FontId = Fonts.Face });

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
textures with Vulkan, OpenGL, OpenGL ES or Direct3D 12, on the `device`
that `make` returns.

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
        ui.stream(.{ .handle = app.minimap.handle, .natural_size = .{ 192, 192 }, .corner_radius = .all(12), .stands_for = .{ .darkest = .rgb(0x101820), .lightest = .rgb(0x405060) } }, .{ .id = .of("minimap"), .interactive = true });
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

In a test, a `Driver` needs no thread: its `streams` field takes a
`zui_testing.StreamDrawing` for each stream, naming the stream, its
producer and a function that fills one frame. After each frame that
places the stream, the driver calls that function once, with the
placement the layout gave it and the driver's clock, and submits what it
drew, so the renderer shows the frame the test has just declared. A ring
with no frame free leaves the stream as it was.

`tests/minimap.zig`

```zig
fn paintMinimapFrame(context: *anyopaque, frame: zui.StreamFrame, placement: zui.StreamPlacement, _: zui.Instant) [2]u32 {
    const game: *Game = @ptrCast(@alignCast(context));
    game.paintMinimap(frame.pixels.bytes, frame.pixels.stride, placement.pixel_size);
    return placement.pixel_size;
}

test "the minimap shows the player's room" {
    // ui, app and game are made as in the other tests; the stream as App.init makes it
    const drawings = [_]zui_testing.StreamDrawing{.{ .stream = app.minimap.handle.id, .producer = app.minimap.producer, .context = &game, .drawFn = paintMinimapFrame }};
    var driver: zui_testing.Driver(TestUi) = .{ .ui = &ui, .streams = &drawings };
    _ = try driver.frame(&app, App.zuiDeclare, &.{});
    try std.testing.expect(game.minimap_drawn);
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
while the element is hot. A held pointer keeps the cursor of what it
holds until the release, wherever it goes, and shows `grab`, the open
hand, closed.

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

Enter or Space on a focused element clicks it, so the button works from
the keyboard.

<a id="hit-size"></a>

### Hit sizes: targets larger than what they draw · *shipped*

`hit_size` sets the least width and height the pointer hits an element
across. Its hit region grows evenly about its box, cut by the clips
around it, and nothing it draws or the layout around it moves. A point
on a drawn box still goes to that element; where two grown regions
overlap, the nearer box takes the point. The audit's target check and
the accessible bounds read the grown region. The widgets give their
target floor this way, so under a coarse pointer a check box, a switch
and a link keep their look and are hit across 44.

`src/ui/palette.zig`

```zig
fn swatchRow(app: *App, ui: *Ui, tokens: *const Tokens) void {
    ui.open(.{ .layout = .{ .child_gap = 6 } });
    for (app.palette, 0..) |color, index| {
        const id: zui.Id = .indexed("swatch", index);
        if (ui.clicked(id)) app.chosen = index;
        ui.box(.{
            .id = id,
            .interactive = true,
            .cursor = .pointer,
            .hit_size = @splat(tokens.target_floors.get(.pointer)),
            .layout = .{ .sizing = .{ .width = .fixed(16), .height = .fixed(16) } },
            .decoration = .{ .background = color, .corner_radius = .all(4) },
        });
    }
    ui.close();
}
```

<a id="focus"></a>

### Focus, tab order and focus scopes · *shipped*

`focusable` puts an element in the tab order, which follows declaration
order. `focus_scope` keeps Tab cycling inside a subtree, as a dialog
needs. `requestFocus` moves focus programmatically.

The focus ring shows only for navigation without a pointer, as
`:focus-visible` does in browsers. `ui.focusVisible()` says whether it
is on, and `widgetState` answers `.focused` only while it is, so a
custom control asks for both `focused` and `focusVisible`, as the button
above does.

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
element, say whether the host, the application or an agent did it. A key
also says where it is, `physical`, by its USB HID usage, so a binding by
position holds on any layout. `lastPressDevice()` says what made the
last press, a key or a pointer of one kind, until the next.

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

An element declares what it accepts from pointers with `gestures`:
`pan`, `zoom`, `drag`, `long_press`, `double_tap` and `custom`.
Declaring any makes the element interactive, and without
`features.gestures` it is ignored, so widgets declare it for every
context. Once a pointer moves `drag_threshold` (8 units by default) from
where it pressed, it goes to the innermost element under the press that
accepts that motion. So a vertical swipe on a horizontal filmstrip
scrolls the page around it, and the button it started on loses the
press: no click. `ui.manipulation(id)` reports the translation, scale,
rotation and pivot that pans, pinches and Control with the wheel did to
an element this frame, and a flick coasts on after the finger lifts. A
press held still for `long_press_seconds` is `contextRequested`, as a
right click and the menu key are. `.double_tap` reports `doubleTapped`,
delaying only its own single tap until `double_click_seconds` passes.
`dismissed` is Escape in the element's focus scope, `adjusted` the steps
of the arrows, and `navigated` the last arrow, on the focused element.
With `.custom`, `ui.pointerEvents(id)` gives your own recognizer the
pointers pressed on it, and every other gesture waits until it calls
`ui.claim(pointer)` or `ui.decline(pointer)`. `zui_widgets`' `lasso` is
one.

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
on the axes no element around it pans on. So in a list that scrolls
vertically a sideways swipe drags the card and a vertical one scrolls
the list, while the mouse, which scrolls lists with its wheel, drags on
both. `ui.dragging(id)` reports the pointer and how far it has moved,
and you draw what follows it, a floating element with `.capture = false`
so the hit test sees what lies beneath. `ui.startDrag(id, payload)`
gives the drag a payload of your own type, kept in the state table under
the card; called on a card still pressed, after a long press say, it
lifts the card itself. A target asks `ui.dropped(id, Payload)` in the
frame of the release, and `ui.draggedOver(id, Payload)` while a drag is
over it. Any element with a hit region receives it, and a payload of
another type is `null`, never reinterpreted. Files dropped from the OS
are `dataDropped`, not this.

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

What opens beside something else names the sides it may take with
`.beside`, and the layout picks the first with room in the viewport,
flips its alignment or slides it to keep it whole, and does so in the
frame it opens, so it never jumps. `.at` puts it at a point instead, as
a context menu is at the pointer. `.short_by` and `.grows_from_target`
let it slide and grow in from the side it took.

`src/ui/tooltips.zig`

```zig
fn tooltipFor(ui: *Ui, target: zui.Id, content: []const u8) void {
    if (!ui.hovered(target)) return;
    ui.open(.{
        .floating = .{
            .attach_to = .{ .element = target },
            .beside = .{ .alignment = .center, .gap = 6, .margin = 8 },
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
        .floating = .{ .attach_to = .root, .beside = .{ .sides = .of(&.{ .below, .above }), .at = menu.position, .margin = 8 }, .z = 120 },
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
persists while the element keeps being declared. It is evicted 2 frames
after the element stops being declared
(`limits.state_frames_until_eviction`). A slot holds at most 64 bytes,
and a larger type is a compile error that tells you to store an index
instead. When the table is full you get scratch memory and a diagnostic.
Nothing is corrupted.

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
scroll bars, the UI font, the clock and the first weekday. Gestures and
`zui_widgets` follow them: a focused field's caret blinks by them,
waking an idle application only when it flips, and a held stepper button
repeats by them. A host reports what its system gives, and the rest
stays at defaults that change nothing. The READMEs of
[the native hosts](../hosts/native/README.md),
[the web host](../hosts/web/README.md) and
[the terminal](../renderers/terminal/README.md) list which. No shipped
host reports the safe-area insets, the on-screen keyboard's area, how
the user points, or the device, its mode, its fold and its monitors. An
application that knows one appends it itself, as
`.{ .environment = .{ .drag_threshold = 4 } }`, and the gestures follow
it. `zui_design.Preferences.from` carries the environment's accent as
`system_accent`. A widget that places or steers by arithmetic of its own
reads `ui.mirrored()`, the direction the element open now lays out in,
rather than the environment's `direction`, so it mirrors exactly where
its layout does.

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
    return !environment.dropsMotion(.slow) and environment.power != .saver and environment.window_focused;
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
(`fr-CA`, `fr`, then the base) once. A catalog for one of
`runtime.locales` is loaded between frames from bytes the application
read: one that fails the check is refused whole and reported in
`messages.diagnostics()`, and a key it lacks falls back alone.
`mirrored()` gives a layout's `mirrored` from the language shown.

Plurals, numbers and dates are CLDR's, and only the declared locales are
compiled. A plural message takes the form its language's cardinal or
ordinal rules give its `int`, and one lacking a form they choose, or
having one they never choose, is a compile error naming the form.
`number`, `percent`, `date`, `time` and `dateTime` write a value in the
locale's digits, symbols and patterns, as `1 234 567,89` and
`7 mars 2026` in French, and `dateNames` gives a date picker the
locale's month and weekday names and its first weekday.

With `pseudo = true` the catalog also declares `en-XA` and `ar-XB`, made
at comptime from the base, to show where a layout fails before any
translation exists. `en-XA` accents each letter, lengthens each message
by 40% of its codepoints with `~` and brackets it, so `Save` reads
`[Šåvé~~]`. `ar-XB` has the same text and reads right to left, so the
layout mirrors. Both take the base's plurals, numbers and dates.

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
position as items, each a path, a link, a lent file (`grant`) or text.
Hosts also send `drag_over` events in the record while data is dragged
over the window. Lifecycle events cover suspend, resume, background,
foreground, a termination request (Ctrl+C, a closing console, the
session ending) and low memory. Which of them a host reports differs:
see the READMEs of [the native hosts](../hosts/native/README.md),
[the web host](../hosts/web/README.md) and
[the terminal](../renderers/terminal/README.md).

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
pointer shape comes from the `cursor` of the element the pointer holds,
or else of the one it hovers. The text-input session comes from
`requestTextInput`, which a focused editable calls each frame with the
element it draws as its caret, its text, its selection, its revision and
what it is for, so the host can place the IME window and an on-screen
keyboard can offer the right keys and predict from the text around the
caret; a `password` or `pin` field sends none of its text. The host's
preedit arrives as `ui.composition()` and its own edits as
`ui.textEdits()`, beside `typedText()`. The host reads the requests with
`frame.requests()` and applies them as its platform allows; its README
says how.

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
stands in for: `invoke` is a `clicked`, `focus` moves focus as Tab does,
`adjust` an `adjusted`, `scroll` a `manipulation` and a scroll,
`show_menu` a `contextRequested` and `dismiss` a `dismissed`. The
`zui_widgets` controls declare their own. Without the feature,
`semantics` is ignored and none of it is compiled. A host that declares
`zuiSemantics` is handed the list with each frame, on the UI thread, and
copies what fits into room it took when the window opened. Only
[the native Windows host](../hosts/native/README.md) does so yet,
bridging it to UI Automation for Narrator.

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
press and its release land on them, as the system's own; and `.resize_*`
edges and grips. `frame.chromeRegions()` lists them in tree order, and
every interactive element inside a title bar, a search field or a tab,
stays yours as a `.client` region. `zui_app` hands the list to the
host's `zuiChromeRegions` each frame. The pointer still reaches the
caption buttons, so they show hover and press, but the host ends a press
it works as `pointer_cancel`, so `clicked` comes only from the keyboard
and Narrator: act on it through the host's `minimize`, `toggleMaximized`
and `close`, and each button works once. `ui.environment().window_state`
picks the restore glyph. What a host does where the system draws the
title bar itself, or has no custom one, is in
[the native hosts' README](../hosts/native/README.md), *A custom title
bar*.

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
declare, and `endFrame` lays out and returns a frame. The renderer draws
it, the host applies its requests, and `release` hands the frame back,
so a render thread can hold one while the next is declared. `nextFrame`
tells the host whether to draw at once, at the next display frame, at a
time, or on the next event. [zui_app](#zui-app) runs this loop for you.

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
`ui.expectedOnScreen()`, when the host's frame clock expects the frame
on screen, or `now` from a host that keeps no frame clock. Timers read
`now`. `ui.dt()`, tweens and springs read the on-screen instant, so
motion stays even however late input was polled. Both instants are in
the record, so a replay is identical. An app animates by asking for
frames. `requestFrame` asks for the next display frame, which a host
without a frame clock gives at once, and `requestFrameAt` schedules a
wake-up. When nothing asks, `nextFrame` returns `.on_event` and the host
sleeps until input arrives or a source publishes. When the platform asks
for the window again, as after it was uncovered, a host appends a
`.redraw` event, and that frame is declared and drawn like any other.
The native, terminal and web hosts append it; each host's `README.md`
says when.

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
`target` over `duration` seconds with an `Easing` and returns this
frame's value. `zui.motion.spring` follows `target` with a damped spring
and keeps its velocity when the target moves, which suits a value
chasing a drag; below a `damping_ratio` of 1 it swings past the target
and back, and `SpringOptions.settlingIn(seconds, damping_ratio, pace)`
makes one that rests in about `seconds`. `T` is an `f32`, a `[N]f32`, a
`zui.Color` (mixed per sRGB channel), a `zui.ExtendedColor`, or a struct
of them; anything else is a compile error. Each keeps its state in
`ui.state`: the first target it sees is where it starts, and a target
that changes mid-flight starts again from the current value. While it
moves it asks for the next frame, and at rest it asks for nothing, so
the app still idles. A `delay` asks for a frame at the instant the move
starts. Each names its `pace`, `instant`, `quick`, `standard` or `slow`,
and lands on the target in the frame the target changes when the user's
reduced motion drops that pace: `ui.environment().dropsMotion(pace)`,
where `some` drops `slow` motion, `most` `standard` too, and `all`, the
system's reduced motion, every motion. A loop of your own asks with
`.slow`. When the state table is full it reports `.state_slots` and
returns the target. `zui_motion` re-exports both.

A design declares how each kind of change moves in `Design.motion`: each
field of `zui.design.Motion` (`state`, `press`, `toggle`, `drawer`, and
others) is a `TweenOptions` or a `SpringOptions` naming its pace and
curve, except `press_scale`, the scale a pressed control draws at.
`zui_design.resolve` writes each time into `tokens.motion` from its pace
and the user's duration target, `Factors.motion_target` (`fastest` 0.1 s
to `slowest` 0.4 s, every motion between half and twice it), and each
curve and spring from `Factors.motion_style`: `none` lands every motion
at once, `smooth` eases as the design says, and `bouncy` overshoots and
swings back.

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
for that long after the frame it was last declared in, so a toast or a
closed dialog leaves without the app declaring it any longer. Its ghost
is the commands its subtree emitted in that frame, inside the clip and
transforms around it, drawn at its `z`. It takes no space, so what was
below it moves up at once, and it is never hit. `fade` is `.linear` by
default, or a cubic `.ease_in`, `.ease_out` or `.ease_in_out`, which
multiply the alpha of every color it draws; `.none` holds it unchanged,
then drops it. The ghost asks for frames while it fades, and for a frame
at its end with `.none`. It is dropped when its element is declared
again, and at once when the user's reduced motion drops its `pace`
(`standard` by default), every ghost under the system's. `exit` needs an
id and `limits.exit_ghost_commands` set to the commands to keep, with up
to `max_text_bytes` of their text. At 0, the default, `exit` is ignored
and costs nothing, so a widget can declare it for every context. A ghost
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

`zui_color` builds palettes from a few colors at comptime, so a theme's
shades are constants. `Oklab`, `Oklch` and `Hsl` convert to and from
`zui.Color`. `zui_color.mix(from, to, amount)` mixes in OKLab, where
equal distances look about equally different. `mixOklch` interpolates
chroma too and takes the shorter way around the hue circle.
`ramp(steps, from, to)` gives evenly spaced colors, both ends included.
`shiftLightness`, `withLightness` and
`lightnessScale(steps, color, darkest, lightest)` move a color's OKLCH
lightness, for a hovered or pressed shade or a tonal scale of its hue. A
color that sRGB cannot show is brought in by reducing its chroma,
keeping its lightness and hue, rather than by clipping each channel. A
`ramp` or `lightnessScale` of fewer than two steps is a compile error.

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

A frame that exceeds a limit keeps and draws what fits.
`frame.diagnostics` records which limits were exceeded, how much the
frame needed of each, and the id of the first element dropped. It also
reports duplicate ids, an unbalanced tree and publishes that full
sources refused. `check()` turns all of these but duplicate ids into an
error, for apps that would rather stop.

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
an element's rectangle (`rectOf`), the pointer in an element's local
coordinates (`pointerLocal`), the `viewport` and the `primaryPointer`.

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
`elementCount()`. `inspect(index)` returns the `ElementView` of one
element, numbered in declaration order from the root at 0. Use it to
build an inspector or a debug overlay.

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

`frame.sweep()` checks the invariants that every laid-out frame must
keep, listed by `zui.Invariant`. It returns the first one broken, as a
`zui.SweepFailure` naming the invariant and the element or command, or
null. With `features.safety_sweeps`, on by default in Debug and
ReleaseSafe, `endFrame` sweeps every frame and panics on a failure,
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
with a message naming the field to set. Contract and configuration
mistakes are compile errors too. A compile-error test pins each message
below; `compile_error_cases` in `core/build.zig` lists them all.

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

Examples:

```text
error: zui: manipulation() needs Config.features.gestures = true
error: zui: limits.state_slots must be a power of two, got 1000
error: zui_async: Stream capacity must be a power of two, got 100
```

<a id="async"></a>

## 04. Sources and `zui_async`

Getting data from other threads into an immediate-mode UI without locks
in declaration. Producers publish from any thread, `beginFrame` swaps
each source once, declaration reads a stable view, and a loader starts
work for what the UI asked for. Every source passes
`expectSourceConforms`, which also runs under ThreadSanitizer.

<a id="sources"></a>

### Declaring sources · *shipped*

`Config.Sources` is a struct whose fields are sources. A source is named
by its field, in `ui.source(.field)` and in diagnostics when it fills
up. `framesSinceRead` tells a loader whether anyone is still reading a
source. It counts frames, not time, so a sleeping UI never looks
abandoned.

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
battery level or sync state. One producer publishes at a time, and a
publish never waits. `publish` returns whether the host needs waking, so
only the first publish since a swap wakes it.

`src/power_monitor.zig`

```zig
fn powerMonitor(sources: *AppSources, waker: zui.Waker, io: std.Io) void {
    while (true) {
        if (readBatteryLevel()) |level| waker.wakeIf(sources.battery.publish(level)) else |_| {}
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
Declaration calls `get(key)`, which records demand, returns a status and
starts nothing. After `endFrame`, the loader takes the wanted keys from
`toStart` and starts their work. Keys that stop being read are
abandoned, and with `owns_resources` their results come back through
`toRelease` to free. Only the keys being read load, so a scrolled grid
loads only its visible thumbnails.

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

<a id="file-watch"></a>

### Watching files · *shipped*

File watching is a host service. A host that offers it declares
`zuiFileWatch`, and you point it at any source that takes
`zui.FileChange`. `zig build theme` in `hosts/native/` restyles its
window when the theme file is saved.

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
makes; at 0, the default, `call` is a compile error. Each call has a
request of its own, and its answer is published into the source you
name, or dropped for `null`; a service the host refuses or lacks answers
`.failed`. A replay sees what the user chose without opening a dialog.
Code that runs between frames, as `zuiLoader`, calls a service itself
through `zui_app.ServicesOf(Host)`, whose `has_*` guards are known at
compile time. Each host's `README.md` lists the services it offers, and
`zig build services` in `hosts/native/` calls every one of them from a
button and shows each answer beside it.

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

`button`, `checkbox`, `slider` (any integer or float, with step snapping
and keyboard control), `dropdown` (from a list of labels) and
`dropdownEnum` (from an enum) take the context and an id and return
`true` in the frame they are clicked or changed. `disclosure` returns
`true` when it toggles. `textField`, a single-line field with a caret
and input-method support, returns a `TextFieldResult` with `changed` and
`submitted`. `label`, `labelWith` and `divider` take no id and return
nothing. `labeledRow` also takes none; it opens a row that you close
with `ui.close()`.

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

<a id="widget-containers"></a>

### Containers and navigation · *shipped*

Cards, which can act as buttons; dividers with an inset or a label;
scroll areas whose scrollbar follows the environment's `scroll_bars`
setting; group boxes of settings rows; tabs over an enum, underlined or
in a pill groove; a navigation list with section headings, counts and
shortcuts; and breadcrumbs that return the crumb chosen and fold the
middle ones into a menu past four. The arrow keys move the selection of
tabs and of the list. A focused scroll area scrolls with the arrows,
Page Up and Down, Home and End.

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

The scrollbar lies over the content's edge and takes no space. Only its
thumb is drawn, and it fades 1.6 s after scrolling stops; the 24 units
at the edge take a mouse's clicks, holds and drags even then, so keep
small controls clear of them. Under a finger the thumb turns into a
handle with chevrons after two flicks. `.scrollbar` changes what the bar
does: a click that jumps instead of paging, when the handle appears, a
label with the place while the thumb is dragged, and ticks that can take
clicks.

`src/ui/photos.zig`

```zig
const years = [_]Widgets.ScrollTick{ .{ .at = 0.25, .name = "2025" }, .{ .at = 0.7, .name = "2026" } };

const photos = widgets.scrollArea(ui, .of("photos"), .{ .scrollbar = .{
    .strip_click = .jumps,
    .handle = .{ .after_flicks = 3 },
    .position_label = .{ .text = app.monthInView() },
    .ticks = &years,
    .ticks_clickable = true,
} });
declarePhotos(app, ui);
photos.end(ui);
```

<a id="widget-inputs"></a>

### Inputs · *shipped*

Radio groups and segmented controls over an enum, a `choice` that is a
segmented control for up to four options whose labels fit and a dropdown
otherwise (by the labels and the room, never the selection, so it holds
its form as the choice changes), a number stepper over any integer or
float, a search field with a clear button, filter chips and closable
tags, and switches. A switch declared with no content draws alone
against the end of its line, the right left to right and the left right
to left, so it ends a settings row; `ToggleOptions.alignment`, `.end` by
default, places it otherwise. The arrow keys move a radio group's or a
segmented control's choice and its focus. A number stepper steps with Up
and Down, repeats while a button is held, takes typed digits and scrubs
when dragged sideways. Escape clears a search field, and a second Escape
leaves it. A text field takes a label, help or error text, a leading
icon and a trailing unit; its `purpose` chooses the on-screen keyboard,
and `password` and `pin` keep the text from the input method, draw one
mask for each character, "•" unless the field's `mask` says otherwise,
and give assistive technology as many masks as the field has characters
and none of its text. A focused field with nothing in it keeps its
`placeholder`, with the caret drawn over its start, until something is
typed or composed. A dragged slider shows its value in a bubble, and
`ticks` marks each step. Tabs, segmented controls, radio groups and enum
dropdowns label each tag from its identifier, or from `.labels`, a
`zui_widgets.TagLabels(Enum)` with a field for every tag, so a catalog
can translate each and a tag left without a label is a compile error. A
`controlColumn` lines up the controls of labeled rows: each ends on one
edge, in a slot as wide as the column's widest control from the first
frame, so a stepper and a switch line up and a change of value moves
nothing. `controlColumnWith` takes the rows' width when you know it, so
a `choice` given the column's `room` also has its form from the first
frame. A dropdown given `.style = .window`, as in
`widgets.dropdownEnum(ui, .of("repeat"), &app.repeat, .{ .style = .window })`,
opens as one column sliding behind its field, the selected option in the
field and its neighbours fading above and below; the arrow keys and the
wheel, an option a notch, slide it over the design's motion to rest on
an option, a drag eases to the option nearest where it is let go, and
under reduced motion each lands at once. Enter or a click chooses, and
near the screen's top or bottom it opens as a list. Its `.treatment`,
`drum` by default, `fade` or `band`, is still an experiment; the column
alone is `slidingColumn`.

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
    _ = widgets.choice(ui, .of("sort"), &app.sort, .{ .label = "Sort by" });
    _ = widgets.slider(ui, .of("budget"), &app.budget, .{ .min = 40, .max = 240, .step = 20, .ticks = true });

    const stay = widgets.groupBox(ui, .of("stay"), "Stay", .{});
    const column = widgets.controlColumn(ui, .of("stay.controls"));
    column.row(ui, "Nights", .{});
    _ = widgets.numberStepper(ui, .of("nights"), &app.nights, .{ .min = 1, .max = 30, .unit = "nights", .label = "Nights" });
    column.endRow(ui);
    column.row(ui, "Breakfast", .{ .description = "Served from 7 to 10.", .divider_above = true });
    _ = widgets.toggle(ui, .of("breakfast"), "", &app.breakfast, .{ .label = "Breakfast" });
    column.endRow(ui);
    stay.end(ui);

    _ = widgets.textField(ui, .of("email"), &app.email, .{
        .label = "Email",
        .show_label = true,
        .help = "We send the receipt here.",
        .error_message = if (app.emailValid()) "" else "Enter a whole address.",
        .purpose = .email,
    });
    _ = widgets.textField(ui, .of("door_code"), &app.door_code, .{ .label = "Door code", .placeholder = "Four digits", .purpose = .pin, .mask = "*" });
}
```

<a id="widget-actions"></a>

### Buttons, links, labels and icons · *shipped*

A button takes a size, `small`, `medium` or `large`, which sets its
height and its label's type, and a leading icon; a pressed button
shrinks through the design's press motion. An icon button is a square of
its size; its label is required and is also its tooltip. A link wraps in
a narrow parent, underlined on each line, returns true when clicked and
leaves opening the address to the host's `open_url` service. `labelWith`
draws text in any type role and tone. Icons come from the design's icon
font through the skin's `zuiIcon`. Without one, a widget's own chevrons
fall back to text, and any other icon is not drawn and is counted in
`Diagnostics.missing_icons`.

`src/ui/toolbar.zig`

```zig
fn toolbar(app: *App, ui: *Ui) void {
    widgets.labelWith(ui, "Your booking", .{ .role = .title });
    widgets.labelWith(ui, "Saved 2 minutes ago", .{ .role = .caption, .tone = .muted });
    if (widgets.iconButton(ui, .of("close"), .close, .{ .label = "Close", .size = .small })) app.closePanel();
    if (widgets.button(ui, .of("book"), "Book", .{ .size = .large, .leading_icon = .check })) app.book();
    if (widgets.link(ui, .of("policy"), "Cancellation policy", policy_url)) _ = ui.call(.{ .open_url = policy_url }, null);
}
```

<a id="widget-overlays"></a>

### Overlays · *shipped*

Tooltips, menus, context menus, popovers, dialogs and toasts. A tooltip
shows after half a second of hover, and at once on keyboard focus; an
icon button shows its label as one. A menu opens from its anchor, and a
context menu at the pointer when the user asks for it. A menu's items
take shortcuts, icons, checks and the danger colors. A popover opens on
its side of its anchor and can be pinned so that a click outside does
not close it. A menu, a dropdown's list, a popover and a tooltip try
four sides of their opener in order: the side asked for, its opposite,
then the two across it, taking the first with room for them. On that
side, a panel lined up with its opener's start edge lines up with its
end edge where only that keeps it whole, and otherwise slides along the
window's side; where no side has room, it is clamped onto the window. A
context menu slides onto the window where neither way from the pointer
has room. Each grows from the side and corner it takes, a dropdown's
list from its opener's start corner, and settles at once under reduced
motion. A dialog stands over a scrim, keeps Tab inside it and gives
focus back to what opened it. One opened by touch in a window under 600
units wide is a sheet along the bottom. Toasts wait in a queue in
storage you own, show for five seconds unless hovered, and offer an
action such as Undo. A stack of them is one width, chosen by
`toastsWith(ui, id, queue, .{ .width = … })`, a
`zui_widgets.ToastStackWidth`: `.widest`, the default, gives every toast
the width of the widest one shown, and `.fixed` the greatest width a
toast may have in the window. Hovering a toast or the stack, or focusing
a toast's action, spreads the stack open so that each toast is read and
hit where it is drawn, and it closes again when the pointer leaves;
under reduced motion both happen at once.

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
    if (widgets.toastsWith(ui, .of("notices"), &app.notices, .{ .width = .fixed })) |board_id| app.restoreBoard(board_id);
}
```

<a id="widget-feedback"></a>

### Feedback and media · *shipped*

Banners, badges, readouts, spinners, skeletons, progress bars and empty
states tell the user how things stand; avatars and async images show who
and what. A banner spans the page in its tone's colors with an icon, a
title, one action and a close button, and is announced as it appears. A
badge is a label or a count in a pill, shown as "99+" past 99, or a dot
over a corner. A readout is a live value in a slot as wide as its
`widest` text, so it never moves what is beside it; it shows `overflow`
for a value too wide and changes at most once in `hold_seconds`, 0.25 by
default. A spinner and an indeterminate progress bar ask for every frame
unless motion is reduced. An avatar without its picture shows the
initials of a name on one of eight `Tokens.categories` colors, the same
wherever the name is drawn. A stack of toasts, which the overlays
describe, is one width: `toastsWith`'s `.width` chooses it. An async
image takes a `zui.Status(ImageHandle)` or a value whose `status()`
returns one, shimmers while it loads, fades in, and shows a broken image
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

<a id="widget-data"></a>

### Tables, trees and split panes · *shipped*

`zui_widgets_data` holds the components of data-heavy tools, drawn
through any `zui_widgets.Widgets`. A table declares only the rows in
view. Its header stays put as they scroll, a click on a column's title
sorts by it, its handles resize the columns, and numeric cells sit at
their trailing edge. Text longer than its column ends in an ellipsis. A
click selects a row, Ctrl-click (Command-click on macOS) adds one to the
selection or takes it away, Shift-click selects the rows from the last
one clicked, and a double click activates a row as Enter does. Rows are
a slice or a value with `count()` and `row(index)`. A tree opens and
closes its rows by their chevrons or the arrow keys. A split pane's
divider drags, or moves by 16 with the arrows, each pane kept to its
`least_pane_size`. Selections and expanded nodes are `KeySet`s over
storage you own, which refuse a key past their capacity. A table that
sets `alternate_rows` draws every second row on `surface_alternate`.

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

<a id="widget-data-tools"></a>

### Toolbars, status bars, the command palette and property grids · *shipped*

A toolbar holds tertiary buttons in groups; the items it has no room for
move into a More menu at its end. A status bar sets short captions along
the bottom. A command palette opens over a scrim, lists the commands
whose label holds what is typed, and returns the index of the one chosen
with Enter or a click. A property grid edits any struct in rows of a
name and an editor, reads its `zui_inspector` for labels, ranges and
hidden fields, and marks each value changed from its default with a dot;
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

<a id="widget-pickers"></a>

### Pickers · *shipped*

Pickers choose a color, a date, a time or a file. A color picker sets
lightness and chroma across a field in OKLCh at the chosen hue, under a
strip of hues and one of opacity, with a row of swatches and fields for
the color in hex and in OKLCh. A calendar shows a month under the
weekdays' names and chooses a day by a click or the keyboard, or a range
by two, a click between its ends moving the nearer one, drawn as one
band a row whose height, edges where it continues and borders
`range_band` sets; today is marked by a box inset in its day, over a
chosen day and a range too, as a fill inside a ring by default, or a
ring or a fill alone, with a tooltip on hover that `tooltip` turns off,
by `today_mark`; its previous and next buttons are chevron icons, each
turned the other way right to left; its heading's month and year are
buttons that open a grid of the twelve months and a grid of years in
pages, or typed digits, each choosing and returning to the days, and
Page Up and Down move a month, with Shift a year; `earliest` and
`latest` bound all of them. A row of buttons under its heading takes the
view back to today, the chosen day or a range's ends while one is out of
view, and keeps its height whichever show; `jump_buttons` off removes
it. Its month and weekday names, the words of its buttons and its first
weekday come from `DateNames`, in English by default. A date picker
holds a date as ISO 8601 text in a field, with the calendar in a
popover. A time picker edits hours and minutes in two segments, by the
arrows or typed digits, and lists the day's times at its step; with
`.clock = true` its popover shows a clock of the time chosen beside the
list. `.mode = .steps` adds a button either side of each segment that
steps it, and `.mode = .columns` draws a sliding column each for the
hours and the minutes, and on a 12-hour clock (`.hour_cycle = .h12`) one
for the half of the day, which the arrows, a click, the wheel and a drag
move and which come to rest with the chosen time in their middle. The
columns lie in a field of their own, whose surface they fade into and
whose corners theirs follow; a column of yours does the same in a part
named by `.bed`, as in `.bed = Widgets.ColumnBed.within(style)`. Every
mode takes typed digits and the arrows, and in a context with gestures
the wheel and a drag on its segments or columns. A clock draws an analog
face with a tick at each of the twelve hours over a band that stands for
the minute ticks, and its hands at the time, which move with the
design's motion, the short way round midnight, and land at once under
reduced motion, and beside it the phase of the day (morning, day,
twilight or night, by fixed hours) as an icon, a sunrise, a sun, a
sunset or a moon, with its name from `DayPhaseNames`; `data.clock` draws
one alone, and a context that does not draw transforms shows the four
ticks at the quarter hours and no hands. Given `daylight`, a clock's
phases follow the sun: `Daylight.at` works out the sunrise, the sunset
and the twilight of a place on a date, the one chosen in the date picker
beside it, on the clocks of a `TimeZone`, and the face warms the ticks
of the daylit hours and marks the sunrise and the sunset; without it the
phases keep their fixed hours. A `TimeZone` holds a zone's rules, which
`ui.call(.{ .read_time_zone = "Europe/Lisbon" }, .replies)` asks the
host for, or for the system's own zone given `""`; Linux and the web
answer, and Windows does not yet. `data.placeClocks` draws the clocks of
two places at one moment side by side, and names the weekday at the
second when it is another day there. A drop zone takes the files dropped
on it, of the types it accepts, and a dragged value of the type you
name.

`src/ui/voyage.zig`

```zig
const livery_colors = [_]zui.Color{ .rgb(0x1d3f6e), .rgb(0xc8102e), .rgb(0xf2b700) };

fn voyage(app: *App, ui: *Ui) void {
    const data = zui_widgets_data.of(app.widgets);
    if (data.calendar(ui, .of("voyage.dates"), &app.last_chosen, .{ .range = &app.dates, .today = app.today, .earliest = app.today })) app.replan();
    _ = data.datePicker(ui, .of("voyage.sails"), &app.sails_on, .{ .earliest = app.today, .label = "Sails on" });
    _ = data.timePicker(ui, .of("voyage.departs"), &app.departs_at, .{ .step_minutes = 15, .label = "Departs at", .clock = true });
    _ = data.timePicker(ui, .of("voyage.boards"), &app.boards_at, .{ .mode = .columns, .hour_cycle = .h12, .step_minutes = 5, .label = "Boards at" });
    data.clock(ui, .of("voyage.arrives"), app.arrives_at, .{ .label = "Arrives at" });
    const lisbon: zui_widgets_data.Place = .{ .latitude = 38.7223, .longitude = -9.1393 };
    data.clock(ui, .of("voyage.sails_at"), app.departs_at, .{ .label = "Sails at", .daylight = .at(lisbon, app.sails_on, &app.lisbon_zone) });
    const tokyo: zui_widgets_data.Place = .{ .latitude = 35.65, .longitude = 139.74 };
    const there = app.tokyo_zone.localAt(app.unix_seconds);
    data.placeClocks(ui, .of("voyage.offices"), .{ .name = "Lisbon", .local = app.lisbon_zone.localAt(app.unix_seconds) }, .{ .name = "Tokyo", .local = there, .daylight = .at(tokyo, there.date, &app.tokyo_zone) }, .{});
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

<a id="widget-views"></a>

### Views: code, sparklines, charts, timelines, node graphs and minimaps · *shipped*

`zui_widgets_views` holds views that show data rather than edit it,
drawn through your `zui_widgets.Widgets`. A code view shows lines in the
code type with their numbers in a gutter, and declares only the lines in
view. It highlights lines, tints the current one, tags each line's
level, and follows the tail as lines arrive until you scroll up, when a
"Jump to latest" chip brings it back. A sparkline draws a run of values
as a line over a shaded area. A chart draws up to six series as bars or
lines, with a tooltip of each series' value at the point under the
pointer or the keyboard; a seventh series fails to compile. A timeline
scrubs a playhead along a track of ranges and markers. A node graph
joins the ports of its nodes with curved edges on a canvas you pan and
zoom, and drags its nodes; `portOnCanvas` gives a port's place to a
graph that draws its own edges. A minimap shows the whole of any content
with the part in view, which you drag.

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

<a id="widget-theme"></a>

### Theming widgets · *shipped*

A skin styles a widget set: any struct that declares
`zuiStyle(part, state, environment)` and returns a
`zui_widgets.Style(Ui)` for each element a widget draws, so a theme pack
restyles every widget without forking it. The skin reads the
environment, so it can follow dark mode, contrast and text size. A
widget draws the style's `focus_ring` while a control has focus. A
mistake in a skin fails to compile with a message naming it.
`zui_widgets.DesignSkin(Ui)` is zui's own skin: every part drawn in the
roles, tiers and shapes of a `zui.design.Design`, through the
`zui.design.Tokens` you resolve again when a preference changes. Its
focus ring stands 2 units outside the control, so it shows on a filled
button or a checked box. A button takes a variant, `primary`,
`secondary`, `tonal`, `tertiary` or `danger`.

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
reason, for the audit to list and not fail.
`tokens.look(Component, part, state)` answers a part's decoration,
padding, gap, text style and least size from a `zui.design.Tokens`, and
checks the component's contract at compile time. `zui_design` resolves
the tokens from a `Design`'s seeds and the user's preferences (below),
or you can fill them by hand.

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

`zui_design.resolve(design, preferences, &tokens)` writes the
`zui.design.Tokens` that `look` reads, from a `Design` and the user's
`Preferences`. It allocates nothing and runs at comptime as well as at
run time, so a design's dark high-contrast tokens can be a constant.
Your own roles take the colors of the roles their `zuiPairs` name. Give
the design its font's metrics,
`app_design.type.faces.regular = .of(text.fontMetrics(body).?)`, and
each type role is sized by the design's x-height in that font, so two
faces look one size. Every pair of a role on its partner is held to
APCA's lightness contrast and WCAG 2's ratio at once: Lc 75 and 4.5:1
for text, Lc 45 and 3:1 for icons, state outlines and the focus ring,
and more at high contrast. At comptime, a design whose own seeds or
pages miss a target fails to compile with a message naming the pair, the
scheme and the lightness that would pass. This holds with contrast and
transparency at an end of their dials and on the design's own page;
between a dial's ends, or on a page the user chose, a miss is repaired
and returned in `Repairs` even at comptime. At run time, a color the
user chose, such as the accent, is moved until it passes, and `resolve`
returns each move in `Repairs`.

Under simulated protanopia, deuteranopia, tritanopia and achromatopsia,
the danger, warning and success fills stay at least 0.15 apart in
lightness, so they can be told apart without their hue. A user who
turned on `Preferences.color_adjustment` (`red_green_protan`,
`red_green_deutan`, `blue_yellow` or `monochrome`; `off` by default)
gets status hues moved off the axis they confuse, or the fills held
further apart. Pairs your components list in `zuiDistinguish` are
checked against your design with `zui_design.checkDistinguished`, and
one that would look alike without color fails to compile unless a part
names its `.cue`.

`Preferences.from(environment, choices)` fills each preference the
system reports, the theme, contrast, text scale, reduced motion and
transparency, from `ui.environment()` while its field of
`zui_design.Choices` is null. Once set, the field is the user's:
`choices.theme = .dark` fixes the theme, and `choices.theme = null`
follows the system again from the next `Preferences.from`. The accent
follows the system while `Factors.accent` is null, and arrives as
`Preferences.system_accent`.

Contrast and transparency are dials from 0 to 1. `Preferences.contrast`
runs from 0, normal contrast, to 1, high contrast, and every target lies
in proportion between them: at 0.5, body text needs Lc 82.5 and 5.75:1.
Following the system, it is 1 where the system asks for high contrast
and 0 where it does not; `choices.contrast = 0.5` stays 0.5 whatever the
system says. `Preferences.transparency` runs from 0, every surface
opaque, to 1, all the design's `materials` allow. It is 0 where the
system asks for reduced transparency, and a contrast of 1 makes every
surface opaque.

A design gives its chrome and its overlays a material, opaque,
translucent or blurred:
`.materials = .{ .chrome = .{ .translucent = .{ .alpha = 0.9 } }, .overlay = .{ .blurred = .{ .alpha = 0.85, .radius = 24 } } }`.
Text on a translucent surface is solved to meet its target over black
and over white, and an alpha too clear for that is raised, as `Repairs`
says. `DesignSkin` declares the blur for menus, popovers, dialogs and
bars, and a renderer that does not blur draws the tint alone. Of the
shipped designs, Fluent is blurred.

Over the system's material (`WindowOptions.material`), an application
that wants one surface behind its whole window, as Windows' settings
have, gives its design a translucent chrome, paints its root in
`surface_chrome` and sets `.on_window_material = true` on its
`DesignSkin` while `ui.environment().system_material`: toolbars and
status bars draw no surface of their own, and cards let the material
through. `skin.cardSurface(.surface)` is that color, for a panel the
application draws itself. Mica never comes near black or white, and
`ui.environment().system_material_range` says what it may come to: with
`preferences.beneath_chrome` set to it, text is solved over that range
alone, so a chrome of alpha 0.05 lets the desktop's colors show plainly.
`AuditOptions.page_stands_for` audits over the same range.

Core's motion and the widgets read reduced motion from the environment,
so an application whose user chooses a degree, `none`, `some`, `most` or
`all`, sends it there as `EnvironmentChange.reduced_motion_choice` in
its next record, and null to follow the system's again.

A user can choose the page: `choices.page = .rgb(0xf7f1e3)` draws every
page on that warm paper. Its lightness decides light's rules or dark's,
whatever the theme, so `Preferences.from` makes `theme` the side it
made, and its hue and chroma tint every surface. A page near the middle
of lightness, on which no text would pass, moves away from its text,
keeping its side, until text passes, and the move is returned in
`Repairs` as a `.page` repair, never a compile error. Choosing a theme
through `zui_design.choose` writes `page` null, and the design's page
returns.

An accent alone is a whole design. Leave out `Seeds.neutral` and the
neutral is the accent's hue at a twentieth of its chroma, and the pages
follow from it. Status colors take the accent's chroma, held between
0.10 and 0.16, so a quiet design's warnings still read as warnings.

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
A pair that a pin keeps from its contrast target, such as a pair with
both roles pinned, fails to compile with a message naming the pair and
the scheme. A pin marked `.unchecked`, with its reason, is drawn as
given in every state, not solved and not held apart from the other
status fills, and `zui_design.uncheckedPins(design)` lists it with its
reason, as an appearance's `unchecked_colors` lists a part's; the audit
lists the text in it once told where it is drawn. A pin that names no
role, or a role pinned twice, fails to compile; resolved at run time, as
the review's workbench does with the pins its design file gives, it is
passed over and named in `Repairs.passed_over_pins`.

`src/appearance.zig`

```zig
pub const darkroom_pinned: zui.design.Design = pinned: {
    var design = darkroom;
    design.pins = &.{
        // The darkroom's safelight red for raised panels; their text is solved against it.
        .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a1714) } },
        // The studio's logo, exactly as the brand book prints it.
        .{ .role = "film_strip", .light = .{ .unchecked = .{ .color = .rgb(0xd62f1f), .reason = "the studio's logo" } }, .dark = .{ .unchecked = .{ .color = .rgb(0xd62f1f), .reason = "the studio's logo" } } },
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
`Tokens.state_outline_width`, never below 1. The focus ring is the wider
of 2 and that width plus 1. At a contrast of c no outline is narrower
than c, so none is narrower than 1 at high contrast.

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
the control its kind deserves: a `choice` (a segmented control while its
words fit, else a dropdown) for a choice among few, a dropdown for one
among many, a slider with a stop at each step, a slider for a range,
swatches with a color picker in a popover, and a switch. A setting the
system also reports offers "System" first, and a name read from others,
the density or the design, reads "Custom" while the factors match none.
Ticking "System" beside a slider reports the system's value and disables
the slider where it stands; unticking it gives back the value the user
had set, which `choices.kept` holds, so saving `choices` keeps it. Offer
one setting in a toolbar, a row on a page of your own, or a panel of
those you list, laid out in zui's order with a reset, under the title of
what each group changes: `presets`, `color_and_theme`,
`size_spacing_and_shape`, `text_and_layout` or `motion_and_performance`,
each also a list to give a panel. `openGroup` draws a group for rows of
your own to follow, and `resetButton` its reset. You keep one `State`:
each frame `follow` resolves the tokens when a choice or the environment
changed and hands back the degree of reduced motion to pass on to the
environment. Its words are a struct of English you replace a field at a
time, and a panel that lists a setting twice, or none, fails to compile.

The motion group says what the user will see. "Animations" offers All,
No slow ones, Quick ones only and Off, which are `reduced_motion`'s
`none`, `some`, `most` and `all`, and following the system reads "System
(All)"; the animation style's `none` reads "Instant". While animations
are off, by the user or by the system, the style and the speed are
disabled, and their description gives the reason,
`Words.animations_are_off`. A group that lists a motion setting ends
with a sample, drawn by `panel` and by `openGroup` alike: a mark that
crosses a track when pressed or when a motion setting changes, through
the design's own motion. It never loops, so a settled window asks for no
frame; it lands at once where the chosen degree drops its pace, holds
still while animations are off, and is decorative to an assistive
technology.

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
    if (appearance.panel(ui, .of("settings.appearance"), zui_appearance.all, &appearance_state)) app.saveChoices(appearance_state.choices);
    if (appearance.panel(ui, .of("settings.reading"), &.{ .text_scale, .reduced_motion, .motion_style, .motion_target, .theme }, &appearance_state)) app.saveChoices(appearance_state.choices);

    const text = appearance.openGroup(ui, .of("editor.text"), .text_and_layout, &appearance_state);
    app.widgets.labeledRowWith(ui, "Line numbers", .{ .divider_above = true });
    _ = app.widgets.toggle(ui, .of("editor.line_numbers"), "", &app.line_numbers, .{ .label = "Line numbers" });
    ui.close();
    text.end(ui);
    if (text.changed) app.saveChoices(appearance_state.choices);
}
```

<a id="design-surface-kinds"></a>

### Surfaces by kind: chrome, alternate rows and `tokens.kind` · *shipped*

A surface is described by what it is for: a neutral depth, `sunken`,
`page`, `surface`, `raised` or `overlay`, or a tint, neutral, the
accent, a status or a category, at a strength, `faint`, `subtle`,
`strong` or `solid`. Two roles join the built-in ones: `surface_chrome`,
a window's title bar, rail, toolbar and status bar, and
`surface_alternate`, a list's alternate rows. The tokens hold every
kind's color with its `regular`, `muted` and `accent` text, each meeting
its target, so a part of yours reads a kind no role names as a plain
value with `tokens.kind`; and a role of your own declares a kind in
`zuiKinds` instead of a pair, and is colored as that kind, layered as a
fill. At high contrast `surface_alternate` stands at least as far from
`surface` as at normal contrast, so a table's alternate rows still show
on black.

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

`zui_icons` names the Tabler Icons that `zui_fonts` bundles as
`tabler_icons`, a subset under the MIT licence. An icon is text:
`zui_icons.utf8(.trash)` in the icon font, at the tokens' icon size for
the control. Give your design `icons = zui_icons.tabler` and the font in
`type.fonts.icons`, and `tokens.icon(.success)` gives the font and
codepoint of each icon a component draws, or null when the design has no
icon font, so nothing is drawn. Besides the arrows, chevrons, status and
editing icons, the subset has a calendar, a clock, a sun, a moon, a
sunrise and a sunset. A design resolved at comptime with the font and
not the icons, or the icons and not the font, fails to compile with a
message naming it.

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
Plasma. Each is re-created from its language's public documentation and
open-source stylesheets, and meets every contrast target in light, dark
and high contrast, under every color vision and at every density, with
nothing repaired. The user's accent, which the hosts report, replaces
the language's at run time. The fonts stay yours: none of Segoe UI,
Adwaita Sans or Noto Sans is bundled, so text is sized to the language's
x-height in your own font.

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

An application can list them from the module's declarations:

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
vocabulary. For applications: `professional`, `tooling`, `colourful`,
`for_children`, `nerdy`, `social`, `angular`, `boring` and `hobby`. For
websites: `fun`, `maximalist` and `niche`. For games: `futuristic`,
`dystopian` and `alien`. Each meets every contrast target in light, dark
and high contrast, under every color vision and at every density, with
nothing repaired. A design is data and embeds no font, so it presets the
face it sets its text in, `factors.face`, and you give the fonts you
have of each face once, as `zui.design.Typefaces`; beside it in
`zui_themes.profiles` is the kind of software it is for, which a list of
designs groups by.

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
declarations cannot: custom drawing, and text laid over a photo's tint.
Each line of text is measured against what is painted beneath its
middle, blending translucent fills, and held to Lc 75 and 4.5:1, or Lc
60 and 3:1 from the title size up; a border in the focus color is
measured against what is just outside and just inside it; every enabled
control is held to the 24-unit floor; a line that runs past the side of
a clip that does not scroll is reported as cut short; and two controls
whose visible areas overlap in one layer are reported. Text over an
image, a stream or a material is measured against what it declares it
stands for: `stands_for` on the `Image` or `Stream` you pass to
`ui.image` or `ui.stream`, and `material_stands_for` on a decoration,
each a `zui.ColorRange` of its darkest and lightest color, or
`.only(color)` for one, and the text must meet its target against both.
Text over one that declares none is not measured, and
`auditListingUnmeasured` lists each such text and focus ring in room you
give, so that no findings is not mistaken for everything measured. A
color you marked `.unchecked` fails like any other until
`AuditOptions.unchecked` names the component or the design's pins and
the element they are drawn in; then the text and focus rings there, in
that color or over it, fail nothing, and `auditListing` lists each with
its reason. The same color outside that element still fails.
`auditDistinguished` checks your components' `zuiDistinguish` pairs in
the tokens you resolved, with the user's accent and color adjustment.
`auditPaddingBalance` finds the parts of your components whose larger
padding is over twice their smaller. Findings go into room you give,
with a count of those that did not fit, and each names the element
`inspect` takes, its check and the value it measured against its target.

`src/appearance.zig`

```zig
pub fn auditFrame(app: *App, frame: *const Ui.Frame) void {
    var room: [64]zui_design.Finding = undefined;
    var unmeasured_room: [16]zui_design.Unmeasured = undefined;
    var unchecked_room: [16]zui_design.UncheckedDrawing = undefined;
    var options: zui_design.AuditOptions = .fromTokensAt(&app.appearance.tokens, app.appearance.preferences.?.contrast);
    // The studio's logo is pinned `.unchecked`, and drawn only in the header.
    options.unchecked = &.{.ofPins(darkroom_pinned, app.appearance.preferences.?.theme, .of("header"))};
    const result = zui_design.auditListing(frame, options, .{ .findings = &room, .unmeasured = &unmeasured_room, .unchecked = &unchecked_room });
    var findings = result.findings;
    zui_design.auditDistinguished(&app.appearance.tokens, .{AlbumChip}, &findings);
    zui_design.auditPaddingBalance(&app.appearance.tokens, .{AlbumChip}, &findings);
    for (findings.slice()) |finding| switch (finding.measured) {
        .text_contrast => |measured| log.warn("text at element {?d}: Lc {d:.0}, needs {d:.0}", .{ finding.element, measured.measured.lightness_contrast, measured.target.lightness_contrast }),
        .target_size => |measured| log.warn("target at element {?d}: {d:.0}x{d:.0}, needs {d:.0}", .{ finding.element, measured.size[0], measured.size[1], measured.floor }),
        else => log.warn("{t} at element {?d}", .{ finding.check(), finding.element }),
    };
    if (findings.dropped > 0) log.warn("{d} more findings", .{findings.dropped});
    for (result.unmeasured.slice()) |unmeasured| log.warn("{t} at element {?d} stands over something with no declared colors", .{ unmeasured.check, unmeasured.element });
    for (result.unchecked.slice()) |drawing| log.info("{s} at element {d} is drawn as given: {s}", .{ drawing.mark.name, drawing.element, drawing.mark.reason });
}
```

<a id="design-permutations"></a>

### `zui_design.Permutations`: every way a component is seen · *shipped*

`zui_design.Permutations(Component, level)` lists the ways a component
is seen: every theme, contrast, density, text scale, color adjustment,
reading direction, corner preference, border width, transparency and
widget state, and the content it declares in `zuiPreviews`. `glance` is
the defaults and the extremes together; `sweep` moves one axis at a
time; `pairs` is a covering array made at comptime, so every pair of two
axes' values is seen at least once; and `full` is every combination,
decoded by index. Each permutation's axes become the `Preferences` to
resolve, the environment changes to send and the state to look up. Its
`PermutationKey` prints as a short line and parses back, and
`zui_design.hashCommands` hashes a frame's commands, so a verdict kept
by key goes stale exactly when what the permutation draws changes.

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
        _ = zui_design.resolve(darkroom, permutation.axes.preferences(darkroom.factors, .{}), &app.review_tokens);
        var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
        for (permutation.axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };
        ui.beginFrame(&.{ .params = app.reviewParams(), .events = &events });
        declareAlbumChip(ui, &app.review_tokens, Pairs.preview(permutation), permutation.axes.state);
        const frame = ui.endFrame();
        defer ui.release(frame);
        try app.verdicts.record(Pairs.key(permutation), zui_design.hashCommands(frame.commands(), frame.textDecorations()));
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
change. `writeCheck` returns whether the review passes, for a CI step to
print before it fails. `zig build review` in `hosts/native/` runs the
review; in `hosts/web/` it writes the review's page.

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
Run it with
`zig build review -- --workbench AlbumChip --design $PWD/darkroom.zon`
in `hosts/native/`; your own target hands the file's bytes to
`loadDesign` when `designCheckDue` says so.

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
the right edge of the window. It lists the frame's diagnostics, each
limit exceeded, named by its `limits` field with what the frame needed,
the first element past it, repeated ids, an unbalanced tree and refused
publishes; the fallbacks in effect, each optional command the renderer
does not draw and what was drawn instead, colors clamped for a renderer
without `zui_extended_color`, and whatever you hand `setRunReport`, such
as `zui_app`'s `Report` of what the host and renderer lack; the element
under the pointer, its rectangle, flags, and each field of its layout,
decoration, effects, floating and text style that differs from the
default; and the element tree, one row per element, indented by depth,
with its name (its id in a build without `-Dzui-debug`), kind and size.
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
needed 5210; what fit was drawn (first dropped id 0x1f)"*, and *"the
full source `import_log` refused 12 publishes; raise its capacity"*.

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

The native Windows and Linux hosts open up to four windows at once
(`Host.max_windows`).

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

zui draws nothing and opens no windows itself: renderers and hosts are
plain types that it checks at compile time. What each one draws or
reports is in its README:
[the GPU renderer](../renderers/gpu/README.md),
[the CPU renderer](../renderers/cpu/README.md),
[the WebGL renderer](../renderers/webgl/README.md),
[the terminal](../renderers/terminal/README.md),
[the native hosts](../hosts/native/README.md) and
[the web host](../hosts/web/README.md).

<a id="renderer"></a>

### Writing a renderer · *shipped*

A renderer declares `zuiSubmit`, the surface kinds it draws into, and
optionally the extra commands it supports and its payload types.
`RenderCommand` is generated from exactly those declarations, so an
exhaustive `switch` names only what this renderer draws. A terminal
renderer handles five variants. A renderer declaring `zui_render_thread`
is submitted from a thread of its own by `zui_app`, when the `Config`
has more than one frame in flight.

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
the [effects](#effects) elements declare. A backdrop blur works on the
pixels as the target stores them, inside its bounds. A gradient's
`colorAt` gives its color at any point, in OKLab, for a renderer that
draws it in strips. A renderer with shaders of its own sets
`pub const MaterialHandle` and declares `.material`; its `material` arm
gets the handle, the fallback color and the corner radius, for the
[materials](#materials) elements declare.

<a id="host"></a>

### Writing a host · *shipped*

A host polls the OS into a `RecordBuilder` without blocking, gives a
waker that producers call from any thread, hands out a surface, and
applies a frame's requests. Then it says who turns the loop: `zuiWait`,
to sleep as `NextFrame` says while `zui_app.run` loops; `zuiRun`, when
the platform owns the loop and the host calls the `zui.Driver` it is
handed from its callbacks; or neither, for a window whose application
steps a `zui_app.Session` itself. A library that reports input as state
rather than events uses `InputSampler` to turn snapshots into the event
log. `checkHostAndRenderer` fails to compile when a host and renderer
share no surface kind.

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

A backend proves its contract by running zui's suite through a harness
that does what only the backend knows how to do. The renderer suite
draws a reference scene, deep clips and out-of-bounds commands, then
reads the pixels back. The host suite checks event order, sticky and
cross-thread wakes, and waits. A host whose platform owns the loop runs
the pushed suite, which hands its `zuiRun` a scripted `zui.Driver` and
checks that each step is scheduled as the one before asked and that a
lost surface is reported and given back; a host its application steps
runs the stepped suite, which checks that a poll never blocks.
`findRendererViolation` and `findHostViolation` return the first
violation instead of failing. Five packages run the renderer suite:
`draw/`, `renderers/cpu/`, `renderers/gpu/`, `renderers/terminal/` and
`renderers/webgl/`.

`zui-d3d11/src/conformance.zig`

```zig
const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const Renderer = @import("renderer.zig").Renderer;

const Harness = struct {
    pub const config = Renderer.config(.{});
    backend: Renderer,
    target: OffscreenTarget,

    pub fn renderer(self: *Harness) *Renderer { return &self.backend; }
    pub fn beginDraw(self: *Harness, size: [2]u32) zui.Surface { return self.target.surface(size); }
    pub fn pixel(self: *Harness, x: u32, y: u32) zui.Color { return self.target.readPixel(x, y); }
    pub fn image(self: *Harness, color: zui.Color) Renderer.ImageHandle { return self.target.solidTexture(color); }
};

test "the D3D11 renderer passes zui's renderer suite" {
    var harness: Harness = undefined;
    harness.init();
    defer harness.deinit();
    try zui_testing.expectRendererConforms(Renderer, &harness, .{ .gpa = std.testing.allocator, .io = std.testing.io });
}
```

The doc comments of `expectRendererConforms` and `expectHostConforms`
list every declaration a harness needs. `renderers/terminal/` and
`renderers/gpu/` each have a `src/conformance.zig` you can copy.

A harness may also give the renderer suite a reference,
`zui_draw.ConformanceReference`, the CPU reference drawing the same
frames. The suite then also draws shapes only the reference can check,
at scales of 1, 1.25, 1.5 and 2, and holds every pixel the reference
drew to the reference's within `zui_testing.reference_tolerances`: 1
level for a rectangle's interior, 4 for an edge or a border, 2 for a
gradient, a glyph, an image or a shadow. A violation names the kind of
primitive, the scale, the pixel and both colors. `zui_draw.CpuRenderer`
and the CPU, GPU and WebGL renderers pass this way.

`src/conformance.zig`

```zig
pub fn reference(harness: *Harness) *zui_draw.ConformanceReference {
    return &harness.cpu_reference; // try harness.cpu_reference.init(gpa, &fonts, zui_testing.largest_reference_target);
}
```

<a id="tooling"></a>

## 07. Testing, remote rendering and profiling

<a id="driver"></a>

### Driver tests by element id · *shipped*

`FixedMetricsText` makes every character 8×16 at size 16, so layout
assertions hold on any machine. `Driver` runs frames of your declare
function and synthesizes input aimed at elements by id: `click`,
`clickAt`, `tap`, `hover`, `drag`, multi-finger `dragFingers` and
`pinch`, `pressKeys`, `typeText`, `focus`, and `frameDelivering` to
inject source deliveries. `expectEach` splits a check of many screens or
themes over threads, each check with a `Ui` of its own.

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
    try zui_testing.expectSnapshot(frame.commands(), frame.textDecorations(), zui.ids(.{ "toolbar", "import" }),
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
    zui_terminal.render(&drawn, zui_terminal.cellsPerUnit(frame.params), frame.commands(), frame.textDecorations());

    var approved: zui_terminal.CellBuffer = .{};
    defer approved.deinit(gpa);
    try approved.resize(gpa, 80, 24);
    try zui_terminal.readSnapshot(&approved, @embedFile("snapshots/settings.terminal.txt"));
    const regions = [_]zui_terminal.SnapshotRegion{
        .{ .name = "sidebar", .rect = frame.rectOf(.of("sidebar")).? },
    };
    var report: std.Io.Writer.Allocating = .init(gpa);
    defer report.deinit();
    const differing = try zui_terminal.writeSnapshotDifferences(&report.writer, &approved, &drawn, zui_terminal.cellsPerUnit(frame.params), &regions, 20);
    if (differing != 0) std.debug.print("{s}", .{report.written()});
    try std.testing.expectEqual(0, differing);
}
```

<a id="cpu-reference"></a>

### Pixels the same on every machine: the CPU reference · *shipped*

`zui_draw.CpuRenderer` draws a frame on the processor into pixels of its
own, for an `offscreen` surface: no GPU, no window and no display. Its
pixels are identical in every optimize mode and on x86-64, 32-bit x86,
ARM64 and WebAssembly, so a test compares them exactly, as the test
card's approved images are. It draws gradients, shadows, transforms,
every corner shape and, into a half-float target, colors past SDR white.
Its images are `zui_draw.reference.Image`s, texels you hand it, and
`zui_draw.png` writes and reads its pixels as a PNG to commit.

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
`driver.replay` runs them again with no loader.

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
encoded as the changes from the one before. The header carries a
fingerprint of the fonts, so a reader that measures with other fonts
refuses the stream instead of drawing misplaced text.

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

fn playBack(gpa: std.mem.Allocator, reader: *std.Io.Reader, fonts: *const Fonts, renderer: *Renderer, surface: zui.Surface) !void {
    var decoder: zui_wire.Decoder(Ui) = try .init(gpa, .of(Ui));
    defer decoder.deinit(gpa);
    try zui_wire.readHeader(reader, zui_wire.fingerprintOf(fonts));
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
sending input one way and drawing frames that come back.
`zig build remote` in `examples/` runs the remote sample this way; on
Windows, the same step in `hosts/native/` runs the tour. The wire
renderer declares `Ui`'s commands and payload types, so an application
with images, custom payloads or materials runs over the wire unchanged.
With `features.chrome_regions`, a frame carries its chrome regions,
which the client hands to its own host, so a remote window can draw its
own title bar. The wire host passes the host conformance suite.

`tools/remote_viewer.zig`

```zig
pub fn main(init: std.process.Init) !void {
    var host: NativeHost = undefined;
    try host.init(init.io, .{ .title = "Darkroom (remote)", .size = .{ 1440, 900 } });
    defer host.deinit();
    var fonts: Fonts = .{};
    var renderer: Renderer = undefined;
    try renderer.init(.{ .gpa = init.gpa, .io = init.io, .surface = host.zuiSurface(.main) }, &fonts);
    defer renderer.deinit();

    const stream = try connectTo(init.io, "127.0.0.1:7420");
    var client: zui_wire.Client(Ui) = undefined;
    try client.init(init.gpa, init.io, stream, .{
        .waker = host.zuiWaker(),
        .fingerprint = zui_wire.fingerprintOf(&fonts),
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
its page transferred: the GPU renderer on WebGL 2. The host's loop is
the worker's event loop: `zuiRun` yields to it, and the worker takes
each turn on an animation frame, at a timer or on the page's input as
the application's `ui.nextFrame()` says. Tasks take turns on threads
that are workers sharing the module's memory, which a browser allows
only on a cross-origin isolated page, so the published page isolates
itself with a service worker. What the page reports to the host is in
[its README](../hosts/web/README.md).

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
application's `Io`. A ring the writer has not emptied drops records and
counts them, and never waits. Without `-Dzui-profile=true`, the tracer
is `void` and every call compiles to nothing.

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
code meant to be; on Linux the scheduler's switches join them. In a
build with `-Dzui-profile=true`, an application on `zui_app` writes
`zui-profile.trace` with no code of its own, and `zui_profile.format`
reads a trace back.

On Linux, each zone's begin and end also read the hardware counters an
application asks for in `Config.counters`, by `rdpmc` where the kernel
allows it, so each zone has its instructions per cycle and its cache
misses; each thread's cycles are sampled with their call stacks, so code
no zone marks is in the trace too; and where the processor can, loads
that miss are sampled with the address they read, which `region` names.
The trace says what the run could not have, and why.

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
a person, and `report.json`, for an agent, beside the trace, both led by
findings ranked by their cost, each with its source location.
`zui-profile query harbor.trace --explain-frame slowest` says what the
slowest frame did, and `--top`, `--zone`, `--frames` and `--compare`
answer the rest, as text or, with `--json`, as JSON.
`zui-profile view harbor.trace` writes both reports and opens the viewer
on the run; a run ends by starting it itself when `zui-profile` is on
the `PATH`. Every command and report section is in
[the profiler's README](../profile/README.md).

<a id="draw"></a>

### The drawing stage, `zui_draw` · *shipped*

`zui_draw.SceneBuilder` builds a frame's commands into 64-byte
primitives in batches, with clip, transform and texture tables. Its
memory is fixed at `init`. A command that does not fit is left out
whole, and `scene.diagnostics` counts it with what was lowered for the
device. Every renderer that draws pixels builds its frames this way: the
CPU reference and the GPU backends execute the same scenes.

`src/my_backend.zig`

```zig
const zui_draw = @import("zui_draw");

var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = try .init(gpa, .{});
defer builder.deinit(gpa);

const frame = ui.endFrame();
builder.build(frame.commands(), frame.textDecorations(), frame.params, &text, .{ .corner_shapes = .initOne(.round) });
const scene = builder.scene();
try scene.diagnostics.check();
for (scene.batches) |batch| myBackend.draw(scene, batch);
```

<a id="gpu"></a>

### The GPU contract, `zui_gpu` · *shipped*

`zui.checkGpu` checks a backend for a graphics API.
`zui_gpu.Gpu(.{ ... })` names a set of backends and keeps the first that
starts at run time; `report()` says why each earlier one failed. An
image is a `zui_gpu.Image` and a material a `zui_gpu.Material`, made
without naming a backend's types. `zui_gpu.Recording` draws nothing and
passes the contract's suite, `zui_gpu.expectGpuConforms`.

`src/gpu.zig`

```zig
const zui_gpu = @import("zui_gpu");
const Ui = zui.Context(.{ .ImageHandle = zui_gpu.Image, .MaterialHandle = zui_gpu.Material, .commands = .initOne(.material) });

var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{ .api = .vulkan, .fail_at_start = error.DriverMissing }), zui_gpu.Recording(.{}) }) = .{};
try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
defer gpu.stop();
const report = gpu.report(); // the second started; the first failed with error.DriverMissing

const portrait = try gpu.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels });
const glow: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
ui.image(.{ .handle = portrait }, .{});
ui.open(.{ .decoration = .{ .background = .rgb(0x10304a), .material = glow } });
```

<a id="gpu-backends"></a>

### GPU backends · *shipped*

| Backend | API | Draws into |
|---|---|---|
| `zui_gpu_gl.OpenGl` | OpenGL 3.3 | textures, Wayland and X11 windows |
| `zui_gpu_gl.OpenGlEs` | OpenGL ES 3.0 | textures, Wayland and X11 windows |
| `zui_gpu_direct3d.Direct3D12` | Direct3D 12 | textures, Win32 windows |
| `zui_gpu_vulkan.Vulkan` | Vulkan 1.3 | textures; Wayland and X11 windows on Linux, Win32 windows on Windows |
| `zui_gpu_webgl.WebGl2` | WebGL 2 | textures, the page's canvas |

`src/renderer.zig`

```zig
const zui_gpu_gl = @import("zui_gpu_gl");
const zui_gpu_vulkan = @import("zui_gpu_vulkan");

pub const Renderer = zui_gpu_renderer.Renderer(.{ .backends = &.{ zui_gpu_vulkan.Vulkan, zui_gpu_gl.OpenGl } });
```

<a id="gpu-renderer"></a>

### The GPU renderer, `zui_gpu_renderer` · *shipped*

`zui_gpu_renderer.Renderer(.{ .backends = ... })` keeps the renderer
contract on a `zui_gpu.Gpu` of those backends. The first that starts
draws; where none starts, the CPU renderer draws. `init` logs which
backend started and why each earlier one did not, and nothing is
allocated after it. `Default` names this target's backends: Direct3D 12
then Vulkan on Windows; Vulkan, OpenGL, then OpenGL ES on Linux; OpenGL
then OpenGL ES elsewhere. It draws gradients, shadows, backdrop blurs,
transforms, materials, every corner shape and extended color, but not
paths. `ZUI_GPU_BACKENDS=vulkan` in the environment switches a backend
off. `zui_webgl.Renderer` is the same renderer on `zui_gpu_webgl.WebGl2`
([in a browser](#browser)).

`src/main.zig`

```zig
const zui_gpu_renderer = @import("zui_gpu_renderer");
const Ui = zui.Context(zui_app.contextConfig(zui_gpu_renderer.Default, .{ .Text = zui_truetype.Text }));

var renderer: zui_gpu_renderer.Default = .{};
try renderer.init(.{ .gpa = gpa, .io = io, .surface = null }, &text);
defer renderer.deinit();

const logo = try renderer.makeImage(.{ .size = .{ 64, 64 }, .rgba = logo_rgba });
try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 640, 384 } }), frame);
try renderer.readFrame(.main, pixels);
```

`RendererSetup.device` draws on a Direct3D 12 or Vulkan device your
program made, such as a game's: zui makes its own queue on it or takes
the one you reserve, never waits for your work, and leaves the device to
you. A device lacking something zui needs is named in
`gpuDiagnostics().missing`, and the CPU renderer draws.
`preferences.memory_budget_bytes` bounds the device memory zui holds.

`src/game.zig`

```zig
const adapter = host.zuiSurfaceAdapter(.main); // the display's adapter, to make the device on
const device = try game.makeDevice(adapter);
try renderer.init(.{
    .gpa = gpa,
    .io = io,
    .surface = host.zuiSurface(.main),
    .device = .{ .direct3d12 = .{ .device = @intFromPtr(device) } },
    .preferences = .{ .memory_budget_bytes = 256 << 20 },
}, &text);
if (renderer.gpuDiagnostics().missing) |missing| std.log.warn("the game's device has no {s}", .{missing});
```

<a id="gaps"></a>

## 08. Declared but not working yet

These names compile, but they don't do anything yet.

- **Paths on the GPU**: `ui.path`, `ui.beginPath` and the NURBS,
  Catmull-Rom and Hermite curves of `zui_curves` draw on
  `zui_draw.CpuRenderer` and `zui_cpu_renderer`, as segments and bands.
  The GPU renderers do not declare the `path` command, so a context on
  them has no paths.

  `src/route.zig`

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

- **WebGPU and Metal**: zui's own backends for them are to come.

- **Running a model, `zui_assist`**: `zui_assist.checkModel` checks a
  model, `RecordingModel` answers from a file of JSON lines, and
  `zui_assist.testing.expectModelConforms` runs the contract's suite.
  Nothing runs a model yet: the actions, plans and grants are to come.

  `src/model.zig`

  ```zig
  test "the harbour's model answers from its recording" {
      var scratch: [4096]u8 = undefined;
      var model: zui_assist.RecordingModel = .init(@embedFile("plan-week.jsonl"), &scratch);
      try zui_assist.testing.expectModelConforms(zui_assist.RecordingModel, &model, .{ .io = std.testing.io });
  }
  ```

- **The journal of an agent's runs, `zui_assist.Journal`**: it records a
  run's domains and steps, and `takeBack` undoes the run, one domain or
  one row. Nothing calls it yet: the runner of plans and actions, the
  storage that keeps runs, and the history page are to come.

  `src/journal.zig`

  ```zig
  const Vessel = struct { id: u64, berth: u8 = 0 };

  const VesselTable = struct {
      rows: struct { buffer: [256]Vessel = undefined, len: u16 = 0 } = .{},

      pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };
  };

  pub fn zuiJournal(app: *App) struct { vessels: *VesselTable } {
      return .{ .vessels = &app.vessels };
  }
  ```

- **Live frame statistics, `zui_stats`**: a sample of each frame goes
  into a ring that another thread or process reads while the application
  runs; the writer never waits, and the reader counts what it lost.
  `zui_stats.ZoneTimer` sums each frame's zones. Nothing fills a ring
  for you yet: collecting in `zui_app`, the memory processes share, and
  the viewer, `zui-stats`, are to come.

  `src/stats.zig`

  ```zig
  test "the harbour's viewer reads what its frames wrote" {
      var memory: [zui_stats.ringBytes(.basic, .frames_128)]u8 align(zui_stats.ring_alignment) = undefined;
      const source = zui_clock.detect();
      var writer: zui_stats.Writer(.basic) = try .init(&memory, .{
          .name = "Harbor",
          .process = 48121,
          .clock = switch (source) {
              .rdtsc => .rdtsc,
              .cntvct_el0 => .cntvct_el0,
              .monotonic => .monotonic,
          },
          .calibration = zui_clock.calibrate(source, std.testing.io),
          .started_unix_ns = 0,
          .limits = @splat(0),
          .frames = .frames_128,
      });
      var sample = std.mem.zeroes(zui_stats.BasicSample);
      sample.frame = 1;
      writer.write(&sample);

      var reader: zui_stats.Reader = try .open(&memory);
      try std.testing.expectEqual(1, reader.next().?.basic.frame);
      try std.testing.expectEqual(0, reader.lost);
  }
  ```

- **The profiler's later parts**: `zui-profile record` and `run`, and
  the reports' startup and closing, are to come. `zui-profile` reads
  symbols only from DWARF, and nothing is sampled on Windows yet.

- **Still to come**: multi-line text editing, and hosts for macOS, iOS
  and Android, which run their own loop through `zuiRun` as the web host
  does.
