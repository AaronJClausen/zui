const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const look_output = @import("look_output");
const ui_types = @import("ui.zig");
const App = @import("app.zig").App;
const Kit = @import("kit.zig").Kit;
const Components = @import("components.zig").Components;

const Ui = ui_types.Ui;
const Driver = zui_testing.Driver(Ui);

/// The app without a window, for tests and `zig build look`. It points into
/// itself, so it stays where `init` found it.
///
/// ```zig
/// var harness: Harness = undefined;
/// try harness.init(.settings);
/// defer harness.deinit();
/// _ = try harness.click(.of("settings.save"));
/// ```
pub const Harness = struct {
    pub const Shown = union(enum) { screen: App.ScreenName, components, own: OwnScreen };

    /// A screen a test declares itself, in the app's window.
    pub const OwnScreen = struct {
        context: *anyopaque,
        declareFn: *const fn (context: *anyopaque, ui: *Ui, kit: Kit) void,
    };

    /// A window as people have it. Every screen is checked in all of them.
    pub const View = struct {
        name: []const u8,
        size: [2]u32,
        theme: zui.Environment.Theme = .light,
        contrast: zui.Environment.Contrast = .normal,
        text_scale: f32 = 1,
    };

    pub const views = [_]View{
        .{ .name = "wide", .size = .{ 1100, 720 } },
        .{ .name = "wide-dark", .size = .{ 1100, 720 }, .theme = .dark },
        .{ .name = "wide-contrast", .size = .{ 1100, 720 }, .contrast = .high },
        .{ .name = "wide-large-text", .size = .{ 1100, 720 }, .text_scale = 2 },
        .{ .name = "half", .size = .{ 640, 720 } },
        .{ .name = "narrow", .size = .{ 360, 640 } },
        .{ .name = "narrow-dark-contrast", .size = .{ 360, 640 }, .theme = .dark, .contrast = .high },
        .{ .name = "narrow-large-text", .size = .{ 360, 640 }, .text_scale = 2 },
    };

    const most_frames_to_settle = 240;
    pub const most_streams = 4;

    const largest_view: [2]u32 = largest: {
        var size: [2]u32 = .{ 0, 0 };
        for (views) |view| size = .{ @max(size[0], view.size[0]), @max(size[1], view.size[1]) };
        break :largest size;
    };

    gpa: std.mem.Allocator,
    io: std.Io,
    text: ui_types.Text,
    app: App,
    ui: Ui,
    driver: Driver,
    shown: Shown,
    last_frame: *const Ui.Frame,
    /// Made when first drawn with, as large as the largest of `views`.
    renderer: ?zui_draw.CpuRenderer,
    stream_drawings: [most_streams]zui_testing.StreamDrawing,

    pub fn init(harness: *Harness, screen: App.ScreenName) !void {
        try harness.initShowing(std.testing.allocator, std.testing.io, .{ .screen = screen });
    }

    pub fn initShowing(harness: *Harness, gpa: std.mem.Allocator, io: std.Io, shown: Shown) !void {
        harness.gpa = gpa;
        harness.io = io;
        harness.text = .{};
        try harness.app.init(&harness.text);
        harness.ui = try .init(gpa, io, &harness.text);
        harness.renderer = null;
        harness.driver = .{ .ui = &harness.ui, .streams = harness.stream_drawings[0..0] };
        errdefer harness.deinit();
        if (Ui.has_sources) harness.driver.sources = &harness.app.sources;
        harness.show(shown);
        try harness.look(views[0]);
    }

    pub fn deinit(harness: *Harness) void {
        if (harness.renderer) |*renderer| renderer.deinit(harness.gpa);
        harness.ui.deinit(harness.gpa);
    }

    /// A content stream drawn without its producer's thread: after each
    /// frame that places it, `drawFrame` fills one of its frames at that
    /// placement and the driver's clock, and returns the size it drew; the
    /// view drawn next shows it.
    ///
    /// ```zig
    /// const stream = try harness.makeStream(.{ .producer = .cpu, .max_pixel_size = .{ 320, 180 } }, &painter, Painter.drawFrame);
    /// ```
    pub fn makeStream(
        harness: *Harness,
        options: zui.StreamOptions,
        producer: anytype,
        comptime drawFrame: fn (@TypeOf(producer), zui.StreamFrame, zui.StreamPlacement, zui.Instant) [2]u32,
    ) !zui.StreamHandle {
        const count = harness.driver.streams.len;
        if (count == most_streams) return error.TooManyStreams;
        const renderer = try harness.drawingRenderer();
        const stream = try renderer.zuiMakeStream(options);
        const Erased = struct {
            fn drawErased(context: *anyopaque, frame: zui.StreamFrame, placement: zui.StreamPlacement, now: zui.Instant) [2]u32 {
                return drawFrame(@ptrCast(@alignCast(context)), frame, placement, now);
            }
        };
        harness.stream_drawings[count] = .{ .stream = stream.id, .producer = renderer.zuiStreamProducer(stream.id), .context = producer, .drawFn = Erased.drawErased };
        harness.driver.streams = harness.stream_drawings[0 .. count + 1];
        return stream;
    }

    fn drawingRenderer(harness: *Harness) !*zui_draw.CpuRenderer {
        if (harness.renderer == null) harness.renderer = try .init(harness.gpa, &harness.text, .{ .target_size_limit = largest_view });
        return &harness.renderer.?;
    }

    pub fn show(harness: *Harness, shown: Shown) void {
        harness.shown = shown;
        if (shown == .screen) harness.app.show(shown.screen);
    }

    pub fn look(harness: *Harness, view: View) !void {
        harness.driver.viewport = .{ @floatFromInt(view.size[0]), @floatFromInt(view.size[1]) };
        harness.last_frame = try harness.driver.frame(harness, declare, &.{
            .{ .environment = .{ .theme = view.theme } },
            .{ .environment = .{ .contrast = view.contrast } },
            .{ .environment = .{ .text_scale = view.text_scale } },
            .{ .environment = .{ .reduced_motion = true } },
        });
        try harness.settle();
    }

    /// Draws frames until the app asks for no more; one that never stops
    /// asking would drain a battery.
    pub fn settle(harness: *Harness) !void {
        for (0..most_frames_to_settle) |_| {
            harness.last_frame = try harness.driver.frame(harness, declare, &.{});
            if (harness.nextFrame() == .on_event) return;
        }
        return error.NeverIdle;
    }

    fn nextFrame(harness: *const Harness) zui.NextFrame {
        return if (Ui.has_sources) harness.ui.nextFrame(&harness.app.sources) else harness.ui.nextFrame();
    }

    pub fn click(harness: *Harness, id: zui.Id) !void {
        harness.last_frame = try harness.driver.click(harness, declare, id);
    }

    pub fn focus(harness: *Harness, id: zui.Id) !void {
        harness.last_frame = try harness.driver.focus(harness, declare, id);
    }

    pub fn typeText(harness: *Harness, text: []const u8) !void {
        harness.last_frame = try harness.driver.typeText(harness, declare, text);
    }

    /// One frame in which each source named receives what background work
    /// would have sent it.
    pub fn deliver(harness: *Harness, deliveries: Driver.OptionalDeliveries) !void {
        harness.last_frame = try harness.driver.frameDelivering(harness, declare, deliveries);
    }

    pub fn shows(harness: *const Harness, content: []const u8) bool {
        for (harness.last_frame.commands()) |command| {
            if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
        }
        return false;
    }

    pub fn audit(harness: *const Harness, room: []zui_design.Finding) zui_design.Findings {
        const appearance = &harness.app.appearance;
        return zui_design.audit(harness.last_frame, .fromTokensAt(&appearance.tokens, appearance.preferences.?.contrast), room);
    }

    /// A part of a view compared with a reference on its own: where the
    /// element `id` was laid out.
    pub const ReferenceArea = struct { name: []const u8, id: zui.Id };

    /// How far an area's pixels are from the reference's, in levels of the
    /// sRGB encoding, 0 to 255.
    pub const AreaDifference = struct {
        name: []const u8,
        mean: f32 = 0,
        largest: f32 = 0,
        pixels: usize = 0,

        fn add(area: *AreaDifference, difference: f32) void {
            area.mean += difference;
            area.largest = @max(area.largest, difference);
            area.pixels += 1;
        }
    };

    pub const most_reference_areas = 16;

    /// How a view differs from a reference, the whole view first, then each
    /// area named.
    pub const ReferenceComparison = struct {
        areas: [most_reference_areas + 1]AreaDifference = undefined,
        area_count: usize = 0,
        /// Areas past `most_reference_areas`, not compared.
        areas_left_out: usize = 0,
        image: zui_testing.ImageComparison = .{},

        pub fn differences(comparison: *const ReferenceComparison) []const AreaDifference {
            return comparison.areas[0..comparison.area_count];
        }

        /// The area that differs most on average, if its mean is past `most_mean`.
        pub fn worstBeyond(comparison: *const ReferenceComparison, most_mean: f32) ?AreaDifference {
            var worst: ?AreaDifference = null;
            for (comparison.differences()) |area| {
                if (area.mean > most_mean and (worst == null or area.mean > worst.?.mean)) worst = area;
            }
            return worst;
        }

        pub fn format(comparison: ReferenceComparison, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            for (comparison.differences()) |area| {
                try writer.print("\n  {s}: a mean difference of {d:.2} levels, at most {d:.0}, over {d} pixels", .{ area.name, area.mean, area.largest, area.pixels });
            }
            if (comparison.areas_left_out > 0) try writer.print("\n  and {d} areas more, not compared", .{comparison.areas_left_out});
        }
    };

    /// Draws the view and compares it with `reference_png`, a PNG of the
    /// view's size such as a screenshot of the design being rebuilt, each
    /// area on its own. Writes `<name>.drawn.png`, `<name>.reference.png`
    /// and `<name>.diff.png` into zig-out/look; in the difference, red is
    /// beyond 2 levels, amber within them, and grey the same.
    ///
    /// ```zig
    /// try harness.expectLooksLike(Harness.views[0], @embedFile("references/settings-wide.png"), &.{
    ///     .{ .name = "appearance", .id = .of("settings.appearance") },
    /// }, "settings-wide", 4);
    /// ```
    pub fn compareWithReference(harness: *Harness, view: View, reference_png: []const u8, areas: []const ReferenceArea, name: []const u8) !ReferenceComparison {
        const reference = try zui_draw.png.read(harness.gpa, reference_png);
        defer reference.deinit(harness.gpa);
        if (reference.width != view.size[0] or reference.height != view.size[1]) {
            std.debug.print("the reference for {s} is {d}x{d}; the {s} view is {d}x{d}\n", .{ name, reference.width, reference.height, view.name, view.size[0], view.size[1] });
            return error.ReferenceSizeDiffers;
        }
        const drawn = try harness.draw(view);

        var comparison: ReferenceComparison = .{};
        var regions: [most_reference_areas]zui_testing.SnapshotRegion = undefined;
        comparison.areas[0] = .{ .name = "the whole view" };
        comparison.area_count = 1;
        for (areas) |area| {
            if (comparison.area_count > most_reference_areas) {
                comparison.areas_left_out += 1;
                continue;
            }
            regions[comparison.area_count - 1] = .{ .name = area.name, .rect = harness.last_frame.rectOf(area.id) orelse {
                std.debug.print("the area {s} of {s} was not laid out in the {s} view\n", .{ area.name, name, view.name });
                return error.AreaNotShown;
            } };
            comparison.areas[comparison.area_count] = .{ .name = area.name };
            comparison.area_count += 1;
        }
        const named_regions = regions[0 .. comparison.area_count - 1];

        const diff = try harness.gpa.alloc([4]u8, drawn.len);
        defer harness.gpa.free(diff);
        comparison.image = zui_testing.compareImages(EveryPixelDrawn{}, view.size, drawn, reference.texels, named_regions, .{ 1, 1 }, diff);
        for (0..view.size[1]) |y| for (0..view.size[0]) |x| {
            const index = y * view.size[0] + x;
            const difference = zui_testing.levelDifference(levelsOf(drawn[index]), levelsOf(reference.texels[index]));
            comparison.areas[0].add(difference);
            const center: [2]f32 = .{ @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5 };
            for (named_regions, comparison.areas[1..comparison.area_count]) |region, *area| {
                const rect = region.rect;
                if (center[0] >= rect.x and center[0] < rect.x + rect.width and center[1] >= rect.y and center[1] < rect.y + rect.height) area.add(difference);
            }
        };
        for (comparison.areas[0..comparison.area_count]) |*area| {
            if (area.pixels > 0) area.mean /= @floatFromInt(area.pixels);
        }

        const directory = try std.Io.Dir.cwd().createDirPathOpen(harness.io, look_output.directory, .{});
        defer directory.close(harness.io);
        const images = [_]struct { part: []const u8, texels: []const [4]u8 }{
            .{ .part = "drawn", .texels = drawn },
            .{ .part = "reference", .texels = reference.texels },
            .{ .part = "diff", .texels = diff },
        };
        for (images) |image| {
            var file_name: [256]u8 = undefined;
            var encoded: std.Io.Writer.Allocating = .init(harness.gpa);
            defer encoded.deinit();
            try zui_draw.png.write(harness.gpa, &encoded.writer, .{ .width = view.size[0], .height = view.size[1], .texels = image.texels });
            try directory.writeFile(harness.io, .{ .sub_path = try std.fmt.bufPrint(&file_name, "{s}.{s}.png", .{ name, image.part }), .data = encoded.written() });
        }
        return comparison;
    }

    /// Fails when an area of the view differs from `reference_png` by more
    /// than `most_mean` levels on average, naming the area that differs most.
    pub fn expectLooksLike(harness: *Harness, view: View, reference_png: []const u8, areas: []const ReferenceArea, name: []const u8, most_mean: f32) !void {
        const comparison = try harness.compareWithReference(view, reference_png, areas, name);
        const worst = comparison.worstBeyond(most_mean) orelse return;
        std.debug.print("{s} differs from its reference most in {s}, by a mean of {d:.2} levels; images in {s}:{f}\n", .{ name, worst.name, worst.mean, look_output.directory, comparison });
        return error.LooksDifferent;
    }

    /// Draws the view and writes it as a PNG, as `zig build look` does.
    pub fn writeLook(harness: *Harness, view: View, writer: *std.Io.Writer) !void {
        const drawn = try harness.draw(view);
        try zui_draw.png.write(harness.gpa, writer, .{ .width = view.size[0], .height = view.size[1], .texels = drawn });
    }

    /// Draws the view with every stream made, for a view no larger than the largest of `views`.
    pub fn draw(harness: *Harness, view: View) ![]const [4]u8 {
        const renderer = try harness.drawingRenderer();
        try harness.look(view);
        try renderer.zuiSubmit(.offscreen(.{ .pixel_size = view.size }), harness.last_frame);
        return renderer.sdrTarget().texels[0 .. @as(usize, view.size[0]) * view.size[1]];
    }

    const EveryPixelDrawn = struct {
        pub fn kindsAt(_: EveryPixelDrawn, _: u32, _: u32) DrawnKinds {
            return .{};
        }
    };

    const DrawnKinds = struct {
        rectangle_interior: bool = false,
        rectangle_edge: bool = false,
        border: bool = false,
        gradient: bool = false,
        glyph: bool = false,
        image: bool = true,
        shadow: bool = false,
        topmost: zui_testing.PixelKind = .image,
    };

    fn levelsOf(texel: [4]u8) [3]f32 {
        return .{ @floatFromInt(texel[0]), @floatFromInt(texel[1]), @floatFromInt(texel[2]) };
    }

    fn declare(harness: *Harness, ui: *Ui) void {
        switch (harness.shown) {
            .screen => harness.app.declare(ui),
            .components => declareComponents(ui, &harness.app),
            .own => |own| declareOwn(ui, &harness.app, own),
        }
    }

    fn declareOwn(ui: *Ui, app: *App, own: OwnScreen) void {
        const kit = app.kitFor(ui);
        ui.open(.{ .id = .of("window"), .layout = .{ .sizing = .grow_both }, .decoration = .{ .background = kit.tokens.colors.get(.idle).get(.background) } });
        defer ui.close();
        own.declareFn(own.context, ui, kit);
    }

    fn declareComponents(ui: *Ui, app: *App) void {
        const kit = app.kitFor(ui);
        ui.open(.{ .id = .of("window"), .layout = .{ .sizing = .grow_both }, .decoration = .{ .background = kit.tokens.colors.get(.idle).get(.background) } });
        defer ui.close();
        const page = kit.page(ui, .of("components"), "Components");
        defer page.end(ui);
        inline for (@typeInfo(Components).@"struct".decls) |component| {
            kit.widgets.labelWith(ui, component.name, .{ .role = .code, .tone = .muted });
            @field(Components, component.name).preview(ui, kit);
        }
    }
};
