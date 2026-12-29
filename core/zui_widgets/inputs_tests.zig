const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_widgets = @import("zui_widgets.zig");
const zui_design = @import("zui_design");

const testing = std.testing;
const Text = zui_testing.FixedMetricsText(u16);
const limits: zui.Limits = .{
    .max_elements = 512,
    .max_text_bytes = 8192,
    .max_depth = 24,
    .max_render_commands = 1024,
    .state_slots = 512,
    .measure_cache_entries = 1024,
};
const Ui = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initOne(.shadow) });
const DrawingUi = zui.Context(.{ .limits = limits, .Text = Text, .commands = .initMany(&.{ .gradient, .transform, .shadow }) });

const icon_font = 7;
const lettered_icons: zui.design.IconSet = .{ .codepoints = .initFill('*') };

fn TokensIn(comptime ContextType: type, comptime with_icons: bool, comptime preferences: zui_design.Preferences) zui.design.Tokens(ContextType, void) {
    @setEvalBranchQuota(10_000_000);
    var design = zui_design.default;
    if (with_icons) {
        design.icons = lettered_icons;
        design.type.fonts.icons = icon_font;
    }
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(design, preferences, &resolved);
    return resolved;
}

const tokens = TokensIn(Ui, false, .{ .theme = .dark });
const icon_tokens = TokensIn(Ui, true, .{ .theme = .dark });
const drawing_tokens = TokensIn(DrawingUi, false, .{ .theme = .dark });
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const widgets: Widgets = .{ .skin = .{ .tokens = &tokens } };
const no_motion_tokens = TokensIn(Ui, false, .{ .theme = .dark, .factors = .{ .motion_style = .none } });
const no_motion_widgets: Widgets = .{ .skin = .{ .tokens = &no_motion_tokens } };
const icon_widgets: Widgets = .{ .skin = .{ .tokens = &icon_tokens } };
const DrawingWidgets = zui_widgets.Widgets(DrawingUi, zui_widgets.DesignSkin(DrawingUi));
const drawing_widgets: DrawingWidgets = .{ .skin = .{ .tokens = &drawing_tokens } };

fn Fixture(comptime ContextType: type) type {
    return struct {
        text: Text = .{},
        ui: ContextType = undefined,
        driver: zui_testing.Driver(ContextType) = undefined,

        fn init(fixture: *@This()) !void {
            fixture.ui = try .init(testing.allocator, testing.io, &fixture.text);
            fixture.driver = .{ .ui = &fixture.ui };
        }

        fn deinit(fixture: *@This()) void {
            fixture.ui.deinit(testing.allocator);
        }
    };
}

const nodeOf = zui_testing.frame_queries.nodeOf;

fn rectangleOf(frame: anytype, id: zui.Id) ?@TypeOf(frame.commands()[0].payload.rectangle) {
    for (frame.commands()) |command| {
        if (command.id == id.hash and command.payload == .rectangle) return command.payload.rectangle;
    }
    return null;
}

fn borderOf(frame: anytype, id: zui.Id) ?@TypeOf(frame.commands()[0].payload.border) {
    for (frame.commands()) |command| {
        if (command.id == id.hash and command.payload == .border) return command.payload.border;
    }
    return null;
}

const textCommand = zui_testing.frame_queries.textCommand;

fn textCount(frame: anytype, content: []const u8) usize {
    var count: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) count += 1;
    }
    return count;
}

fn transformOf(frame: anytype) ?zui.Transform {
    for (frame.commands()) |command| {
        if (command.payload == .transform_begin) return command.payload.transform_begin;
    }
    return null;
}

fn color(role: zui.design.ColorRole) zui.Color {
    return tokens.colors.get(.idle).get(role);
}

const mouse = zui_testing.frame_queries.mouse;

const Labels = struct {
    fn declare(_: *Labels, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) } } });
        widgets.labelWith(ui, "Storage", .{ .role = .title });
        widgets.labelWith(ui, "Updated today", .{ .role = .caption, .tone = .muted });
        widgets.labelWith(ui, "3 new", .{ .tone = .accent });
        widgets.label(ui, "Plain");
        ui.close();
    }
};

test "a label takes any type role, in the page's text color, muted or accented" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Labels = .{};
    const frame = try fixture.driver.frame(&app, Labels.declare, &.{});
    const title = textCommand(frame, "Storage").?.payload.text.style;
    try testing.expectEqual(tokens.text_styles.get(.title).size, title.size);
    try testing.expectEqual(color(.on_surface), title.color);
    const caption = textCommand(frame, "Updated today").?.payload.text.style;
    try testing.expectEqual(tokens.text_styles.get(.caption).size, caption.size);
    try testing.expectEqual(color(.on_surface_muted), caption.color);
    try testing.expectEqual(color(.on_surface_accent), textCommand(frame, "3 new").?.payload.text.style.color);
    try testing.expectEqual(tokens.text_styles.get(.body).size, textCommand(frame, "Plain").?.payload.text.style.size);
}

const SettingsRows = struct {
    const first: zui.Id = .of("first");
    const second: zui.Id = .of("second");

    fn declare(_: *SettingsRows, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) } } });
        widgets.labeledRowWith(ui, "Wi-Fi only", .{ .description = "Waits for Wi-Fi" });
        ui.box(.{ .id = first, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } });
        ui.close();
        widgets.labeledRowWith(ui, "Photos", .{ .divider_above = true });
        ui.box(.{ .id = second, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } });
        ui.close();
        ui.close();
    }
};

test "a labeled row describes itself under its label, and the rows of a list stand apart by an inset divider" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: SettingsRows = .{};
    const frame = try fixture.driver.frame(&app, SettingsRows.declare, &.{});
    const label = textCommand(frame, "Wi-Fi only").?;
    const description = textCommand(frame, "Waits for Wi-Fi").?;
    try testing.expectEqual(label.bounds.x, description.bounds.x);
    try testing.expectApproxEqAbs(label.bounds.y + label.bounds.height, description.bounds.y, 0.5);
    try testing.expectEqual(color(.on_surface_muted), description.payload.text.style.color);
    try testing.expectEqual(tokens.text_styles.get(.caption).size, description.payload.text.style.size);

    var divider: ?zui.Rect = null;
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and command.payload.rectangle.color.eql(color(.outline_muted))) divider = command.bounds;
    }
    const line = divider orelse return error.NoDivider;
    try testing.expectEqual(tokens.space(.l), line.x);
    try testing.expectEqual(@as(f32, 1), line.height);
    try testing.expect(line.y >= description.bounds.y + description.bounds.height);
    try testing.expect(line.y + line.height <= frame.rectOf(SettingsRows.second).?.y);
}

const BelowRow = struct {
    const row: zui.Id = .of("row");
    const control: zui.Id = .of("control");
    below: bool,

    fn declare(app: *BelowRow, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) } } });
        defer ui.close();
        widgets.labeledRowWith(ui, "Wi-Fi only", .{ .description = "Waits for Wi-Fi", .id = row, .control_below = app.below });
        ui.box(.{ .id = control, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } });
        ui.close();
    }
};

test "a labeled row with its control below puts it under the label and description, in the row's whole width" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var beside: BelowRow = .{ .below = false };
    var frame = try fixture.driver.frame(&beside, BelowRow.declare, &.{});
    try testing.expect(frame.rectOf(BelowRow.control).?.x > frame.rectOf(BelowRow.row).?.x + 100);
    var below: BelowRow = .{ .below = true };
    frame = try fixture.driver.frame(&below, BelowRow.declare, &.{});
    const description = textCommand(frame, "Waits for Wi-Fi").?;
    try testing.expectEqual(frame.rectOf(BelowRow.row).?.x, frame.rectOf(BelowRow.control).?.x);
    try testing.expect(frame.rectOf(BelowRow.control).?.y >= description.bounds.y + description.bounds.height);
    try testing.expectApproxEqAbs(400, frame.rectOf(BelowRow.row).?.width, 0.01);
}

const ColumnOfSettings = struct {
    const Units = enum { metric, imperial };
    const Port = enum { rotterdam, antwerp, hamburg, felixstowe, algeciras, valencia };
    const ids = zui.ids(.{ "column", "units", "port", "wifi", "volume" });
    const controls = [_]zui.Id{ ids.units, ids.port, ids.wifi, ids.volume };
    units: Units = .metric,
    port: Port = .antwerp,
    wifi: bool = false,
    volume: f32 = 0.2,
    width: f32 = 640,
    tells_width: bool = false,

    fn declare(app: *ColumnOfSettings, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(app.width) } } });
        defer ui.close();
        const column = widgets.controlColumnWith(ui, ids.column, .{ .width = if (app.tells_width) app.width else null });
        column.row(ui, "Units", .{});
        _ = widgets.choice(ui, ids.units, &app.units, .{ .label = "Units", .room = column.room });
        column.endRow(ui);
        column.row(ui, "Port", .{ .divider_above = true });
        _ = widgets.choice(ui, ids.port, &app.port, .{ .label = "Port", .room = column.room });
        column.endRow(ui);
        column.row(ui, "Wi-Fi only", .{ .description = "Waits for Wi-Fi", .divider_above = true });
        _ = widgets.toggle(ui, ids.wifi, "", &app.wifi, .{ .label = "Wi-Fi only" });
        column.endRow(ui);
        column.row(ui, "Volume", .{ .divider_above = true });
        _ = widgets.slider(ui, ids.volume, &app.volume, .{ .width = .fitPreferring(160), .label = "Volume" });
        column.endRow(ui);
    }

    fn settle(app: *ColumnOfSettings, driver: *zui_testing.Driver(Ui)) !void {
        for (0..4) |_| _ = try driver.frame(app, declare, &.{});
    }

    fn expectEndingOn(frame: anytype, end: f32, widths: [controls.len]f32) !void {
        for (controls, widths) |control, width| {
            const rect = frame.rectOf(control).?;
            try testing.expectApproxEqAbs(end, rect.x + rect.width, 0.01);
            try testing.expectApproxEqAbs(width, rect.width, 0.01);
        }
    }
};

test "a control column ends its rows' controls on one edge, and none changes width as its value changes" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: ColumnOfSettings = .{};
    try app.settle(driver);
    var frame = try driver.frame(&app, ColumnOfSettings.declare, &.{});
    try testing.expect(frame.rectOf(ColumnOfSettings.ids.units.indexedChild("segment", 0)) != null);
    try testing.expect(frame.rectOf(ColumnOfSettings.ids.units).?.width != frame.rectOf(ColumnOfSettings.ids.wifi).?.width);
    const port = frame.rectOf(ColumnOfSettings.ids.port).?;
    const end = port.x + port.width;
    var widths: [ColumnOfSettings.controls.len]f32 = undefined;
    for (ColumnOfSettings.controls, &widths) |control, *width| width.* = frame.rectOf(control).?.width;
    try ColumnOfSettings.expectEndingOn(frame, end, widths);

    app.units = .imperial;
    try app.settle(driver);
    try ColumnOfSettings.expectEndingOn(try driver.frame(&app, ColumnOfSettings.declare, &.{}), end, widths);
    app.port = .felixstowe;
    try app.settle(driver);
    try ColumnOfSettings.expectEndingOn(try driver.frame(&app, ColumnOfSettings.declare, &.{}), end, widths);
    app.wifi = true;
    try app.settle(driver);
    try ColumnOfSettings.expectEndingOn(try driver.frame(&app, ColumnOfSettings.declare, &.{}), end, widths);
    app.volume = 0.9;
    try app.settle(driver);
    frame = try driver.frame(&app, ColumnOfSettings.declare, &.{});
    try ColumnOfSettings.expectEndingOn(frame, end, widths);
}

fn expectSameControls(first: [ColumnOfSettings.controls.len]zui.Rect, second: *const Ui.Frame) !void {
    for (ColumnOfSettings.controls, first) |control, rect| try testing.expectEqual(rect, second.rectOf(control).?);
}

fn controlRects(frame: *const Ui.Frame) [ColumnOfSettings.controls.len]zui.Rect {
    var rects: [ColumnOfSettings.controls.len]zui.Rect = undefined;
    for (ColumnOfSettings.controls, &rects) |control, *rect| rect.* = frame.rectOf(control).?;
    return rects;
}

test "a control column's controls end on one edge in the first frame, where the second leaves them" {
    for ([_]bool{ false, true }) |tells_width| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: ColumnOfSettings = .{ .tells_width = tells_width };
        const first = controlRects(try fixture.driver.frame(&app, ColumnOfSettings.declare, &.{.{ .environment = .{ .direction = direction } }}));
        for (first) |rect| switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(first[0].x + first[0].width, rect.x + rect.width, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(first[0].x, rect.x, 0.01),
        };
        try expectSameControls(first, try fixture.driver.frame(&app, ColumnOfSettings.declare, &.{}));
        app.units = .imperial;
        app.port = .felixstowe;
        app.wifi = true;
        app.volume = 0.9;
        try expectSameControls(first, try fixture.driver.frame(&app, ColumnOfSettings.declare, &.{}));
    };
}

test "a choice in a control column told its width takes in the first frame the form it keeps" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const first_segment = ColumnOfSettings.ids.units.indexedChild("segment", 0);
    var roomy: ColumnOfSettings = .{ .tells_width = true };
    try testing.expect((try fixture.driver.frame(&roomy, ColumnOfSettings.declare, &.{})).rectOf(first_segment) != null);

    const row_label = widgets.style(&fixture.ui, .row_label, .idle);
    var tight: ColumnOfSettings = .{ .tells_width = true, .width = row_label.size[0] + row_label.gap + 60 };
    var fresh: Fixture(Ui) = .{};
    try fresh.init();
    defer fresh.deinit();
    const first_frame = try fresh.driver.frame(&tight, ColumnOfSettings.declare, &.{});
    try testing.expectEqual(null, first_frame.rectOf(first_segment));
    const first = controlRects(first_frame);
    try expectSameControls(first, try fresh.driver.frame(&tight, ColumnOfSettings.declare, &.{}));
}

const ToggleOnItsLine = struct {
    const ids = zui.ids(.{ "container", "row", "alone", "beside", "wide", "start", "labeled", "column", "units", "wifi" });
    const padding = 20;
    const width = 400;
    on: bool = false,

    fn declare(app: *ToggleOnItsLine, ui: *Ui) void {
        ui.open(.{ .id = ids.container, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(width) }, .padding = .all(padding) } });
        defer ui.close();
        _ = widgets.toggle(ui, ids.alone, "", &app.on, .{ .label = "Alone" });
        widgets.labeledRowWith(ui, "Wi-Fi only", .{ .description = "Waits for Wi-Fi", .id = ids.row });
        _ = widgets.toggle(ui, ids.beside, "", &app.on, .{ .label = "Wi-Fi only" });
        ui.close();
        ui.box(.{ .id = ids.wide, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } } });
        _ = widgets.toggle(ui, ids.start, "", &app.on, .{ .label = "Start", .alignment = .start });
        _ = widgets.toggle(ui, ids.labeled, "Labeled", &app.on, .{});
    }

    fn inColumn(app: *ToggleOnItsLine, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(width) }, .padding = .all(padding) } });
        defer ui.close();
        const column = widgets.controlColumn(ui, ids.column);
        column.row(ui, "Units", .{});
        var units: ColumnOfSettings.Units = .metric;
        _ = widgets.choice(ui, ids.units, &units, .{ .label = "Units", .room = column.room });
        column.endRow(ui);
        column.row(ui, "Wi-Fi only", .{ .divider_above = true });
        _ = widgets.toggle(ui, ids.wifi, "", &app.on, .{ .label = "Wi-Fi only" });
        column.endRow(ui);
    }

    fn settle(app: *ToggleOnItsLine, driver: *zui_testing.Driver(Ui), comptime declareFn: anytype, direction: zui.ReadingDirection) !*const Ui.Frame {
        for (0..4) |_| _ = try driver.frame(app, declareFn, &.{.{ .environment = .{ .direction = direction } }});
        return try driver.frame(app, declareFn, &.{.{ .environment = .{ .direction = direction } }});
    }

    fn expectOnEnd(rect: zui.Rect, container: zui.Rect, direction: zui.ReadingDirection) !void {
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(container.x + container.width - padding, rect.x + rect.width, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(container.x + padding, rect.x, 0.01),
        }
    }
};

test "a toggle drawn alone sits against the end of its line, less the padding, alone and in a labeled row, in both directions" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: ToggleOnItsLine = .{};
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        const frame = try app.settle(&fixture.driver, ToggleOnItsLine.declare, direction);
        const container = frame.rectOf(ToggleOnItsLine.ids.container).?;
        try testing.expectApproxEqAbs(@as(f32, ToggleOnItsLine.width), container.width, 0.01);
        try ToggleOnItsLine.expectOnEnd(frame.rectOf(ToggleOnItsLine.ids.alone).?, container, direction);
        try ToggleOnItsLine.expectOnEnd(frame.rectOf(ToggleOnItsLine.ids.beside).?, container, direction);
        try testing.expectEqual(frame.rectOf(ToggleOnItsLine.ids.alone).?.width, frame.rectOf(ToggleOnItsLine.ids.beside).?.width);

        const start = frame.rectOf(ToggleOnItsLine.ids.start).?;
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(container.x + ToggleOnItsLine.padding, start.x, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(container.x + container.width - ToggleOnItsLine.padding, start.x + start.width, 0.01),
        }
        const labeled = frame.rectOf(ToggleOnItsLine.ids.labeled).?;
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(container.x + ToggleOnItsLine.padding, labeled.x, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(container.x + container.width - ToggleOnItsLine.padding, labeled.x + labeled.width, 0.01),
        }
    }
}

test "a toggle in a control column ends on the edge of the wider controls beside it, in both directions" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: ToggleOnItsLine = .{};
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        const frame = try app.settle(&fixture.driver, ToggleOnItsLine.inColumn, direction);
        const units = frame.rectOf(ToggleOnItsLine.ids.units).?;
        const wifi = frame.rectOf(ToggleOnItsLine.ids.wifi).?;
        try testing.expect(wifi.width < units.width);
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(units.x + units.width, wifi.x + wifi.width, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(units.x, wifi.x, 0.01),
        }
    }
}

const Section = struct {
    const id: zui.Id = .of("advanced");
    expanded: bool = false,

    fn declare(app: *Section, ui: *DrawingUi) void {
        _ = drawing_widgets.disclosure(ui, id, "Advanced", &app.expanded);
    }

    fn declareFlat(app: *Section, ui: *Ui) void {
        _ = widgets.disclosure(ui, id, "Advanced", &app.expanded);
    }
};

test "a disclosure's chevron turns a quarter through the disclosure motion, at once under reduced motion, and rests unturned" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Section = .{};
    var frame = try driver.frame(&app, Section.declare, &.{});
    try testing.expectEqual(@as(?zui.Transform, null), transformOf(frame));
    try testing.expect(textCommand(frame, ">") != null);

    _ = try driver.click(&app, Section.declare, Section.id);
    try testing.expect(app.expanded);
    frame = try driver.frame(&app, Section.declare, &.{});
    const partway = (transformOf(frame) orelse return error.NotTurned).rotation;
    try testing.expect(partway > 0 and partway < std.math.pi / 2.0);
    for (0..30) |_| frame = try driver.frame(&app, Section.declare, &.{});
    try testing.expectEqual(@as(?zui.Transform, null), transformOf(frame));
    try testing.expect(textCommand(frame, "v") != null);

    _ = try driver.frame(&app, Section.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.click(&app, Section.declare, Section.id);
    frame = try driver.frame(&app, Section.declare, &.{});
    try testing.expectEqual(@as(?zui.Transform, null), transformOf(frame));
}

test "where the context draws no transforms, a disclosure's chevron points down while expanded" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Section = .{};
    var frame = try fixture.driver.frame(&app, Section.declareFlat, &.{});
    try testing.expect(textCommand(frame, ">") != null);
    frame = try fixture.driver.click(&app, Section.declareFlat, Section.id);
    frame = try fixture.driver.frame(&app, Section.declareFlat, &.{});
    try testing.expect(textCommand(frame, "v") != null);
    try testing.expectEqual(zui.SemanticExpanded.expanded, (try nodeOf(frame, Section.id)).state.expanded);
    _ = try fixture.driver.focus(&app, Section.declareFlat, Section.id);
    _ = try fixture.driver.pressKeys(&app, Section.declareFlat, &.{.space});
    try testing.expect(!app.expanded);
}

const Buttons = struct {
    const ids = zui.ids(.{ "small", "medium", "large", "fixed", "export" });

    fn declareWith(used: Widgets, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 8 } });
        _ = used.button(ui, ids.small, "S", .{ .size = .small });
        _ = used.button(ui, ids.medium, "M", .{});
        _ = used.button(ui, ids.large, "L", .{ .size = .large });
        _ = used.button(ui, ids.fixed, "F", .{ .width = .fixed(30) });
        _ = used.button(ui, ids.@"export", "Export", .{ .leading_icon = .arrow_down });
        ui.close();
    }

    fn declare(_: *Buttons, ui: *Ui) void {
        declareWith(widgets, ui);
    }

    fn declareWithIcons(_: *Buttons, ui: *Ui) void {
        declareWith(icon_widgets, ui);
    }
};

test "a button's size sets its height and its label's type, and a fitted one is at least twice as wide as tall" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Buttons = .{};
    const frame = try fixture.driver.frame(&app, Buttons.declare, &.{});
    inline for (.{ .{ Buttons.ids.small, .small }, .{ Buttons.ids.medium, .medium }, .{ Buttons.ids.large, .large } }) |each| {
        const height = tokens.control_heights.get(each[1]);
        const rect = frame.rectOf(each[0]).?;
        try testing.expectEqual(height, rect.height);
        try testing.expectEqual(2 * height, rect.width);
    }
    try testing.expectEqual(tokens.text_styles.get(.label_strong).size, textCommand(frame, "S").?.payload.text.style.size);
    try testing.expectEqual(tokens.text_styles.get(.body_strong).size, textCommand(frame, "M").?.payload.text.style.size);
    try testing.expectEqual(@as(f32, 30), frame.rectOf(Buttons.ids.fixed).?.width);
}

test "a button draws its leading icon from the design's icon font in its label's color, and without one draws none and counts it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Buttons = .{};
    var frame = try fixture.driver.frame(&app, Buttons.declareWithIcons, &.{});
    const glyph = textCommand(frame, "*") orelse return error.NoIcon;
    try testing.expectEqual(@as(u16, icon_font), glyph.payload.text.style.font);
    try testing.expectEqual(icon_tokens.icon_sizes.get(.medium), glyph.payload.text.style.size);
    try testing.expectEqual(icon_tokens.colors.get(.idle).get(.on_accent), glyph.payload.text.style.color);
    try testing.expect(glyph.bounds.x < textCommand(frame, "Export").?.bounds.x);
    try testing.expectEqual(0, frame.diagnostics.missing_icons);

    frame = try fixture.driver.frame(&app, Buttons.declare, &.{});
    try testing.expectEqual(null, textCommand(frame, "*"));
    try testing.expectEqual(1, frame.diagnostics.missing_icons);
    try testing.expect(frame.diagnostics.ok());
}

const PressedButton = struct {
    const id: zui.Id = .of("save");

    fn declare(_: *PressedButton, ui: *DrawingUi) void {
        _ = drawing_widgets.button(ui, id, "Save", .{});
    }
};

test "a pressed button shrinks to the press scale through the press motion, and at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: PressedButton = .{};
    _ = try driver.frame(&app, PressedButton.declare, &.{});
    const pointer = mouse(driver, try driver.pointOn(PressedButton.id, .{ 0.5, 0.5 }));
    _ = try driver.frame(&app, PressedButton.declare, &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } } });
    var frame = try driver.frame(&app, PressedButton.declare, &.{});
    const partway = (transformOf(frame) orelse return error.NotScaled).scale[0];
    try testing.expect(partway < 1 and partway > drawing_tokens.motion.press_scale);
    for (0..20) |_| frame = try driver.frame(&app, PressedButton.declare, &.{});
    try testing.expectApproxEqAbs(drawing_tokens.motion.press_scale, transformOf(frame).?.scale[0], 1e-4);
    _ = try driver.frame(&app, PressedButton.declare, &.{.{ .pointer_up = .{ .pointer = pointer } }});
    for (0..20) |_| frame = try driver.frame(&app, PressedButton.declare, &.{});
    try testing.expectEqual(@as(?zui.Transform, null), transformOf(frame));

    _ = try driver.frame(&app, PressedButton.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .pointer_down = .{ .pointer = pointer } } });
    frame = try driver.frame(&app, PressedButton.declare, &.{});
    try testing.expectApproxEqAbs(drawing_tokens.motion.press_scale, transformOf(frame).?.scale[0], 1e-4);
}

const Agreement = struct {
    const id: zui.Id = .of("agree");
    agreed: bool = false,

    fn declare(app: *Agreement, ui: *Ui) void {
        _ = widgets.checkbox(ui, id, "I agree", &app.agreed, .{});
    }

    fn declareWithoutMotion(app: *Agreement, ui: *Ui) void {
        _ = no_motion_widgets.checkbox(ui, id, "I agree", &app.agreed, .{});
    }

    fn fillOf(ui: *const Ui, part: zui_widgets.Part) zui.Color {
        return widgets.style(ui, part, ui.widgetState(id)).background.?;
    }

    fn boxFill(frame: *const Ui.Frame) ?zui.Color {
        const side = widgets.skin.zuiStyle(.checkbox_box, .idle, &.{}).size[0];
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.bounds.width == side and command.bounds.height == side) return command.payload.rectangle.color;
        }
        return null;
    }

    fn markShare(frame: *const Ui.Frame) ?f32 {
        const check = textCommand(frame, "\u{2713}") orelse return null;
        return @as(f32, @floatFromInt(check.payload.text.style.color.a)) / @as(f32, @floatFromInt(color(.on_accent).a));
    }
};

test "a checkbox's mark grows in through the check motion, and at once under reduced motion" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Agreement = .{};
    var frame = try driver.frame(&app, Agreement.declare, &.{});
    try testing.expectEqual(null, Agreement.markShare(frame));

    frame = try driver.click(&app, Agreement.declare, Agreement.id);
    try testing.expect(app.agreed);
    frame = try driver.frame(&app, Agreement.declare, &.{});
    const partway = Agreement.markShare(frame) orelse return error.NoMark;
    try testing.expect(partway < 1);
    for (0..20) |_| frame = try driver.frame(&app, Agreement.declare, &.{});
    try testing.expectApproxEqAbs(1, Agreement.markShare(frame).?, 0.01);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.focus(&app, Agreement.declare, Agreement.id);
    frame = try driver.pressKeys(&app, Agreement.declare, &.{.space});
    try testing.expect(!app.agreed);
    frame = try driver.frame(&app, Agreement.declare, &.{});
    const leaving = Agreement.markShare(frame) orelse return error.NoMark;
    try testing.expect(leaving > 0 and leaving < 1);
    try testing.expectEqual(zui.NextFrame.next_display_frame, fixture.ui.nextFrame());
    for (0..20) |_| frame = try driver.frame(&app, Agreement.declare, &.{});
    try testing.expectEqual(null, Agreement.markShare(frame));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.frame(&app, Agreement.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    frame = try driver.pressKeys(&app, Agreement.declare, &.{.space});
    try testing.expect(app.agreed);
    try testing.expectApproxEqAbs(1, Agreement.markShare(frame).?, 0.01);
    frame = try driver.pressKeys(&app, Agreement.declare, &.{.space});
    try testing.expect(!app.agreed);
    try testing.expectEqual(null, Agreement.markShare(frame));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a checkbox's mark and box lands at once under the motion style none" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Agreement = .{};
    var frame = try driver.frame(&app, Agreement.declareWithoutMotion, &.{});
    frame = try driver.click(&app, Agreement.declareWithoutMotion, Agreement.id);
    try testing.expectApproxEqAbs(1, Agreement.markShare(frame).?, 0.01);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    frame = try driver.click(&app, Agreement.declareWithoutMotion, Agreement.id);
    try testing.expect(!app.agreed);
    try testing.expectEqual(null, Agreement.markShare(frame));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a checkbox's box fill mixes between its unchecked and checked fills as the mark grows and shrinks" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Agreement = .{};
    var frame = try driver.frame(&app, Agreement.declare, &.{});
    try testing.expectEqual(Agreement.fillOf(&fixture.ui, .checkbox_box), Agreement.boxFill(frame).?);

    _ = try driver.click(&app, Agreement.declare, Agreement.id);
    frame = try driver.frame(&app, Agreement.declare, &.{});
    const growing = Agreement.boxFill(frame).?;
    try testing.expect(!growing.eql(Agreement.fillOf(&fixture.ui, .checkbox_box)) and !growing.eql(Agreement.fillOf(&fixture.ui, .checkbox_box_checked)));
    for (0..20) |_| frame = try driver.frame(&app, Agreement.declare, &.{});
    try testing.expectEqual(Agreement.fillOf(&fixture.ui, .checkbox_box_checked), Agreement.boxFill(frame).?);

    _ = try driver.click(&app, Agreement.declare, Agreement.id);
    frame = try driver.frame(&app, Agreement.declare, &.{});
    const shrinking = Agreement.boxFill(frame).?;
    try testing.expect(!shrinking.eql(Agreement.fillOf(&fixture.ui, .checkbox_box)) and !shrinking.eql(Agreement.fillOf(&fixture.ui, .checkbox_box_checked)));
    for (0..20) |_| frame = try driver.frame(&app, Agreement.declare, &.{});
    try testing.expectEqual(Agreement.fillOf(&fixture.ui, .checkbox_box), Agreement.boxFill(frame).?);
}

const limits_with_paths: zui.Limits = paths: {
    var with_paths = limits;
    with_paths.max_path_points = 64;
    with_paths.max_paths = 8;
    break :paths with_paths;
};
const PathDrawingUi = zui.Context(.{ .limits = limits_with_paths, .Text = Text, .commands = .initMany(&.{ .shadow, .path }) });
const PathLoweringUi = zui.Context(.{ .limits = limits_with_paths, .Text = Text, .commands = .initOne(.shadow) });

const DrawnCheck = enum { icon_font_glyph, path, fallback_glyph };

fn expectCheckedBoxDrawsOnlyItsCheck(comptime ContextType: type, comptime with_icons: bool, comptime drawn: DrawnCheck) !void {
    const SkinOf = zui_widgets.DesignSkin(ContextType);
    const Checked = struct {
        const id: zui.Id = .of("checked");
        widgets: zui_widgets.Widgets(ContextType, SkinOf),
        checked: bool = true,

        fn declare(app: *@This(), ui: *ContextType) void {
            _ = app.widgets.checkbox(ui, id, "", &app.checked, .{ .label = "Box" });
        }
    };
    var design = zui_design.default;
    if (with_icons) {
        design.icons = lettered_icons;
        design.type.fonts.icons = icon_font;
    }
    for (std.enums.values(zui.design.Spacing)) |spacing| for ([_]f32{ 1, 1.25, 1.5, 2 }) |text_scale| for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        errdefer std.debug.print("at {t} spacing, a text scale of {d} and a device scale of {d}\n", .{ spacing, text_scale, scale });
        var factors = zui_design.default.factors;
        factors.spacing = spacing;
        var resolved: zui.design.Tokens(ContextType, void) = .{};
        _ = zui_design.resolve(design, .{ .theme = .dark, .factors = factors, .text_scale = text_scale }, &resolved);
        var fixture: Fixture(ContextType) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.driver.scale = @splat(scale);
        var app: Checked = .{ .widgets = .{ .skin = .{ .tokens = &resolved } } };
        var frame = try fixture.driver.frame(&app, Checked.declare, &.{});
        for (0..20) |_| frame = try fixture.driver.frame(&app, Checked.declare, &.{});

        const side = app.widgets.skin.zuiStyle(.checkbox_box, .idle, &.{}).size[0];
        var box: ?zui.Rect = null;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and @abs(command.bounds.width - side) < 0.5 and @abs(command.bounds.height - side) < 0.5) box = command.bounds;
        }
        const around = box orelse return error.NoBox;

        var mark: ?zui.Rect = null;
        var paths_drawn: usize = 0;
        var texts_drawn: usize = 0;
        for (frame.commands()) |command| {
            switch (command.payload) {
                .rectangle => try testing.expectEqual(around, command.bounds),
                .text => |text| {
                    texts_drawn += 1;
                    mark = command.bounds;
                    switch (drawn) {
                        .icon_font_glyph => {
                            try testing.expectEqualStrings("*", text.content);
                            try testing.expectEqual(@as(u16, icon_font), text.style.font);
                        },
                        .fallback_glyph => try testing.expectEqualStrings("\u{2713}", text.content),
                        .path => {},
                    }
                },
                else => if (comptime ContextType.RenderCommand.draws_paths) {
                    if (command.payload == .path) {
                        paths_drawn += 1;
                        mark = command.bounds;
                    }
                },
            }
        }
        try testing.expectEqual(if (drawn == .path) 1 else 0, paths_drawn);
        try testing.expectEqual(if (drawn == .path) 0 else 1, texts_drawn);
        try testing.expect(!frame.diagnostics.lowered.contains(.path));
        try testing.expectEqual(0, frame.diagnostics.missing_icons);

        const check = mark orelse return error.NoCheck;
        // The test text measures each byte of the three-byte character as a letter, so it is checked up and down only.
        try testing.expect(check.y >= around.y and check.y + check.height <= around.y + around.height);
        if (drawn != .fallback_glyph) try testing.expect(check.x >= around.x and check.x + check.width <= around.x + around.width);
        if (drawn != .fallback_glyph) try testing.expectApproxEqAbs(around.x + around.width / 2, check.x + check.width / 2, 0.5);
        try testing.expectApproxEqAbs(around.y + around.height / 2, check.y + check.height / 2, 0.5);
    };
}

test "a checked box draws the design's check icon and no filled shape, where paths are drawn and where they are not" {
    try expectCheckedBoxDrawsOnlyItsCheck(Ui, true, .icon_font_glyph);
    try expectCheckedBoxDrawsOnlyItsCheck(PathDrawingUi, true, .icon_font_glyph);
    try expectCheckedBoxDrawsOnlyItsCheck(PathLoweringUi, true, .icon_font_glyph);
}

test "a checked box among a terminal's cells draws the check character, though the design has an icon font" {
    var design = zui_design.default;
    design.icons = lettered_icons;
    design.type.fonts.icons = icon_font;
    var resolved: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(design, .{ .theme = .dark, .factors = zui_design.default.factors }, &resolved);
    const Checked = struct {
        widgets: Widgets,
        checked: bool = true,

        fn declare(app: *@This(), ui: *Ui) void {
            _ = app.widgets.checkbox(ui, .of("checked"), "", &app.checked, .{ .label = "Box" });
        }
    };
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.driver.scale = .{ 1.0 / 8.0, 1.0 / 16.0 };
    var app: Checked = .{ .widgets = .{ .skin = .{ .tokens = &resolved } } };
    const frame = try fixture.driver.frame(&app, Checked.declare, &.{});
    try testing.expect(textCommand(frame, "\u{2713}") != null);
    try testing.expectEqual(null, textCommand(frame, "*"));
}

test "a checked box without the icon font draws a check as a path where paths are drawn, and the check character elsewhere" {
    try expectCheckedBoxDrawsOnlyItsCheck(PathDrawingUi, false, .path);
    try expectCheckedBoxDrawsOnlyItsCheck(Ui, false, .fallback_glyph);
    try expectCheckedBoxDrawsOnlyItsCheck(PathLoweringUi, false, .fallback_glyph);
}

const Volume = struct {
    const id: zui.Id = .of("volume");
    level: u8 = 4,

    fn declare(app: *Volume, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(400) }, .padding = .all(40) } });
        _ = widgets.slider(ui, id, &app.level, .{ .max = 8, .step = 1, .ticks = true, .label = "Volume" });
        ui.close();
    }

    fn ticks(frame: *const Ui.Frame, role: zui.design.ColorRole) usize {
        var count: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.payload.rectangle.color.eql(color(role)) and command.bounds.width == 4 and command.bounds.height == 4) count += 1;
        }
        return count;
    }
};

test "a slider ticks each step, in on_accent on the filled track and outline on the empty one" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Volume = .{};
    _ = try fixture.driver.frame(&app, Volume.declare, &.{});
    const frame = try fixture.driver.frame(&app, Volume.declare, &.{});
    try testing.expectEqual(4, Volume.ticks(frame, .on_accent));
    try testing.expectEqual(4, Volume.ticks(frame, .outline));
}

test "a dragged slider shows its value in a bubble above the thumb, until it is let go" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Volume = .{};
    _ = try driver.frame(&app, Volume.declare, &.{});
    var frame = try driver.frame(&app, Volume.declare, &.{});
    try testing.expectEqual(null, textCommand(frame, "4"));

    const start = mouse(driver, try driver.pointOn(Volume.id, .{ 0.5, 0.5 }));
    _ = try driver.frame(&app, Volume.declare, &.{ .{ .pointer_move = .{ .pointer = start } }, .{ .pointer_down = .{ .pointer = start } } });
    const end = mouse(driver, try driver.pointOn(Volume.id, .{ 1, 0.5 }));
    frame = try driver.frame(&app, Volume.declare, &.{.{ .pointer_move = .{ .pointer = end } }});
    try testing.expectEqual(@as(u8, 8), app.level);
    const bubble = textCommand(frame, "8") orelse return error.NoBubble;
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_surface_inverse), bubble.payload.text.style.color);
    const thumb = frame.rectOf(Volume.id.child("thumb")).?;
    try testing.expect(bubble.bounds.y + bubble.bounds.height <= thumb.y - 8 + 0.5);
    try testing.expectApproxEqAbs(thumb.x + thumb.width / 2, bubble.bounds.x + bubble.bounds.width / 2, 0.5);

    frame = try driver.frame(&app, Volume.declare, &.{.{ .pointer_up = .{ .pointer = end } }});
    frame = try driver.frame(&app, Volume.declare, &.{});
    try testing.expectEqual(null, textCommand(frame, "8"));
}

const Signup = struct {
    const email: zui.Id = .of("email");
    const weight: zui.Id = .of("weight");

    email_bytes: [32]u8 = undefined,
    email_text: zui_widgets.EditableText = undefined,
    weight_bytes: [8]u8 = undefined,
    weight_text: zui_widgets.EditableText = undefined,
    invalid: bool = false,
    used: Widgets = widgets,

    fn init(app: *Signup) void {
        app.email_text = .init(&app.email_bytes, "ada@");
        app.weight_text = .init(&app.weight_bytes, "72");
    }

    fn declare(app: *Signup, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .child_gap = 16 } });
        _ = app.used.textField(ui, email, &app.email_text, .{
            .label = "Email",
            .show_label = true,
            .help = "We send the receipt here.",
            .error_message = if (app.invalid) "Enter a whole address." else "",
            .leading_icon = .search,
        });
        _ = app.used.textField(ui, weight, &app.weight_text, .{ .label = "Weight", .trailing = "kg" });
        ui.close();
    }
};

test "a text field shows its label above it and its help below, and an error in place of the help" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Signup = .{};
    app.init();
    var frame = try fixture.driver.frame(&app, Signup.declare, &.{});
    const field = frame.rectOf(Signup.email).?;
    const label = textCommand(frame, "Email").?;
    try testing.expectEqual(field.x, label.bounds.x);
    try testing.expectApproxEqAbs(field.y - tokens.space(.xs), label.bounds.y + label.bounds.height, 0.5);
    try testing.expectEqual(tokens.text_styles.get(.label_strong).size, label.payload.text.style.size);
    const help = textCommand(frame, "We send the receipt here.").?;
    try testing.expectApproxEqAbs(field.y + field.height + tokens.space(.xs), help.bounds.y, 0.5);
    try testing.expectEqual(color(.on_surface_muted), help.payload.text.style.color);
    try testing.expectEqual(null, borderOf(frame, Signup.email));
    try testing.expectEqualStrings("Email", (try nodeOf(frame, Signup.email)).label);
    try testing.expectEqual(1, frame.diagnostics.missing_icons);

    app.invalid = true;
    frame = try fixture.driver.frame(&app, Signup.declare, &.{});
    try testing.expectEqual(null, textCommand(frame, "We send the receipt here."));
    const message = textCommand(frame, "Enter a whole address.").?;
    try testing.expectEqual(color(.on_danger_container), message.payload.text.style.color);
    const border = borderOf(frame, Signup.email) orelse return error.NoBorder;
    try testing.expectEqual(color(.danger), border.color);
    try testing.expectEqual(@as(f32, 2), border.widths.top);
    try testing.expectEqual(2, frame.diagnostics.missing_icons);
}

test "a text field draws its leading icon before the text and its trailing text after it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Signup = .{ .used = icon_widgets, .invalid = true };
    app.init();
    const frame = try fixture.driver.frame(&app, Signup.declare, &.{});
    try testing.expectEqual(2, textCount(frame, "*"));
    try testing.expectEqual(0, frame.diagnostics.missing_icons);
    var icon: ?zui.Rect = null;
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, "*") and command.payload.text.style.size == icon_tokens.icon_sizes.get(.small)) icon = command.bounds;
    }
    const leading = icon orelse return error.NoIcon;
    try testing.expect(leading.x + leading.width <= textCommand(frame, "ada@").?.bounds.x);
    const weight_field = frame.rectOf(Signup.weight).?;
    const unit = textCommand(frame, "kg").?;
    try testing.expect(unit.bounds.x > textCommand(frame, "72").?.bounds.x);
    try testing.expectApproxEqAbs(weight_field.x + weight_field.width - icon_tokens.space(.m), unit.bounds.x + unit.bounds.width, 0.5);
}

const SignIn = struct {
    const password: zui.Id = .of("password");
    const typed = "hunter2";
    const mask = "•";
    password_bytes: [32]u8 = undefined,
    password_text: zui_widgets.EditableText = undefined,

    fn init(app: *SignIn) void {
        app.password_text = .init(&app.password_bytes, "");
    }

    fn declare(app: *SignIn, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(400) } } });
        _ = widgets.textField(ui, password, &app.password_text, .{ .label = "Password", .purpose = .password });
        ui.close();
    }

    fn typeIn(app: *SignIn, driver: *zui_testing.Driver(Ui)) !*const Ui.Frame {
        _ = try driver.frame(app, declare, &.{});
        _ = try driver.focus(app, declare, password);
        return driver.typeText(app, declare, typed);
    }

    fn masksDrawn(frame: *const Ui.Frame) usize {
        var count: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload == .text) count += std.mem.count(u8, command.payload.text.content, mask);
        }
        return count;
    }

    fn anyTypedCharacterDrawn(frame: *const Ui.Frame) bool {
        for (frame.commands()) |command| {
            if (command.payload == .text and std.mem.indexOfAny(u8, command.payload.text.content, typed) != null) return true;
        }
        return false;
    }
};

test "a password field draws one mask for each character typed and none of the text" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: SignIn = .{};
    app.init();
    const frame = try app.typeIn(&fixture.driver);
    try testing.expectEqualStrings(SignIn.typed, app.password_text.slice());
    try testing.expectEqual(7, SignIn.masksDrawn(frame));
    try testing.expect(!SignIn.anyTypedCharacterDrawn(frame));
}

test "a click between masks puts a password field's caret at that character, and Backspace removes the one before it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: SignIn = .{};
    app.init();
    const typed_frame = try app.typeIn(&fixture.driver);
    const masks = textCommand(typed_frame, SignIn.mask ** 7) orelse return error.NoMasks;
    const mask_width = masks.bounds.width / 7;
    const field = typed_frame.rectOf(SignIn.password).?;
    const clicked = try fixture.driver.clickAt(&app, SignIn.declare, SignIn.password, .{ (masks.bounds.x + 3 * mask_width + 2 - field.x) / field.width, 0.5 });
    try testing.expectEqual([2]u32{ 3, 3 }, clicked.requests().text_input.?.selection);
    _ = try fixture.driver.pressKeys(&app, SignIn.declare, &.{.backspace});
    try testing.expectEqualStrings("huter2", app.password_text.slice());
}

test "a password field refuses copy, gives the input method none of its text, and reports its value as masks" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: SignIn = .{};
    app.init();
    _ = try app.typeIn(&fixture.driver);
    fixture.driver.modifiers = .{ .control = true };
    const frame = try fixture.driver.pressKeys(&app, SignIn.declare, &.{ .c, .x });
    try testing.expectEqualStrings(SignIn.typed, app.password_text.slice());
    try testing.expectEqual(0, frame.requests().services.len);
    const session = frame.requests().text_input.?;
    try testing.expect(session.hints.concealed);
    try testing.expectEqualStrings("", session.surrounding);
    const value = (try nodeOf(frame, SignIn.password)).value.text;
    try testing.expectEqualStrings(SignIn.mask ** 7, value);
    try testing.expectEqual(null, std.mem.indexOfAny(u8, value, SignIn.typed));
}

const Frequency = struct {
    const id: zui.Id = .of("frequency");
    choice: usize = 1,
    used: Widgets = widgets,

    fn declare(app: *Frequency, ui: *Ui) void {
        _ = app.used.dropdown(ui, id, &app.choice, &.{ "Hourly", "Daily", "Weekly" }, .{ .label = "Frequency" });
    }
};

test "an open dropdown checks its selected option at its end, in on_surface_accent" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Frequency = .{ .used = icon_widgets };
    _ = try fixture.driver.frame(&app, Frequency.declare, &.{});
    var frame = try fixture.driver.click(&app, Frequency.declare, Frequency.id);
    frame = try fixture.driver.frame(&app, Frequency.declare, &.{});
    try testing.expectEqual(2, textCount(frame, "*"));
    const option = frame.rectOf(Frequency.id.indexedChild("option", 1)).?;
    var found: ?zui.Rect = null;
    for (frame.commands()) |command| {
        if (command.payload != .text or !std.mem.eql(u8, command.payload.text.content, "*") or command.bounds.y < option.y) continue;
        try testing.expectEqual(icon_tokens.colors.get(.idle).get(.on_surface_accent), command.payload.text.style.color);
        found = command.bounds;
    }
    const check = found orelse return error.NoCheck;
    try testing.expect(check.y < option.y + option.height);
    try testing.expectApproxEqAbs(option.x + option.width - icon_tokens.space(.m), check.x + check.width, 0.5);

    app.used = widgets;
    frame = try fixture.driver.frame(&app, Frequency.declare, &.{});
    try testing.expectEqual(0, textCount(frame, "*"));
    try testing.expect(textCommand(frame, "v") != null);
    try testing.expectEqual(1, frame.diagnostics.missing_icons);
}

const Narrow = struct {
    const id: zui.Id = .of("narrow");
    wraps: bool,
    width: f32 = 220,

    fn declare(app: *Narrow, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(app.width) } } });
        defer ui.close();
        var choice: usize = 0;
        _ = widgets.dropdown(ui, id, &choice, &.{ "Red-green, protanopia deficiency", "Blue-yellow" }, .{ .width = .grow, .wraps_label = app.wraps });
    }
};

test "a dropdown that wraps its label fits a narrow room by growing taller, and one that does not keeps its height" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var wrapping: Narrow = .{ .wraps = true };
    _ = try fixture.driver.frame(&wrapping, Narrow.declare, &.{});
    const wrapped = (try fixture.driver.frame(&wrapping, Narrow.declare, &.{})).rectOf(Narrow.id).?;
    var single: Narrow = .{ .wraps = false };
    const unwrapped = (try fixture.driver.frame(&single, Narrow.declare, &.{})).rectOf(Narrow.id).?;
    try testing.expectApproxEqAbs(220, wrapped.width, 0.01);
    try testing.expect(wrapped.height > unwrapped.height);
}

const Steady = struct {
    const id: zui.Id = .of("steady");
    const labels = [_][]const u8{ "Hourly", "Daily", "Weekly, on weekdays" };
    choice: usize = 0,
    column: f32 = 400,
    width: zui.Sizing = .fit,

    fn declare(app: *Steady, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(app.column) } } });
        defer ui.close();
        _ = widgets.dropdown(ui, id, &app.choice, &labels, .{ .width = app.width });
    }

    fn fieldWidth(fixture: *Fixture(Ui), app: *Steady) !f32 {
        _ = try fixture.driver.frame(app, declare, &.{});
        return (try fixture.driver.frame(app, declare, &.{})).rectOf(id).?.width;
    }
};

test "a dropdown is as wide as its widest option, whichever is chosen" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Steady = .{};
    const first = try Steady.fieldWidth(&fixture, &app);
    for (1..Steady.labels.len) |choice| {
        app.choice = choice;
        try testing.expectEqual(first, try Steady.fieldWidth(&fixture, &app));
    }
    app.choice = 0;
    const shown = textCommand(try fixture.driver.frame(&app, Steady.declare, &.{}), "Hourly");
    try testing.expect(shown != null);
}

test "a dropdown held to a narrow width cuts its label with an ellipsis and keeps that width for every option" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const narrow: f32 = 150;
    var app: Steady = .{ .column = narrow, .width = .fitBetween(0, narrow) };
    app.choice = 2;
    try testing.expectEqual(narrow, try Steady.fieldWidth(&fixture, &app));
    const frame = try fixture.driver.frame(&app, Steady.declare, &.{});
    try testing.expect(textCommand(frame, Steady.labels[2]) == null);
    var cut: ?[]const u8 = null;
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, "…")) cut = command.payload.text.content;
    }
    const shown = cut orelse return error.NoEllipsis;
    try testing.expect(std.mem.startsWith(u8, Steady.labels[2], shown[0 .. shown.len - "…".len]));
    try testing.expect(shown.len < Steady.labels[2].len + "…".len);

    for ([_]usize{ 0, 1 }) |choice| {
        app.choice = choice;
        try testing.expectEqual(narrow, try Steady.fieldWidth(&fixture, &app));
    }
    app.width = .fixed(narrow);
    try testing.expectEqual(narrow, try Steady.fieldWidth(&fixture, &app));
}

test "a fit dropdown in a column narrower than its widest option shrinks to the column and cuts its label" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const narrow: f32 = 150;
    for ([_]zui.Sizing{ .fit, .grow }) |width| {
        var app: Steady = .{ .column = narrow, .width = width };
        app.choice = 2;
        try testing.expectEqual(narrow, try Steady.fieldWidth(&fixture, &app));
        const frame = try fixture.driver.frame(&app, Steady.declare, &.{});
        try testing.expect(textCommand(frame, Steady.labels[2]) == null);
        var cut: ?[]const u8 = null;
        for (frame.commands()) |command| {
            if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, "…")) cut = command.payload.text.content;
        }
        const shown = cut orelse return error.NoEllipsis;
        try testing.expect(std.mem.startsWith(u8, Steady.labels[2], shown[0 .. shown.len - "…".len]));
        for ([_]usize{ 0, 1 }) |choice| {
            app.choice = choice;
            try testing.expectEqual(narrow, try Steady.fieldWidth(&fixture, &app));
        }
    }
}

fn Counted(comptime count: usize) type {
    var names: [count][]const u8 = undefined;
    var values: [count]u8 = undefined;
    for (&names, &values, 0..) |*name, *value, index| {
        name.* = std.fmt.comptimePrint("option_{d}", .{index});
        value.* = index;
    }
    return @Enum(u8, .exhaustive, &names, &values);
}

const WordyPlan = enum { everything_included_forever, nothing_included_ever, only_what_you_ask_for, whatever_comes_next };

fn Choosing(comptime Enum: type) type {
    return struct {
        const id: zui.Id = .of("choosing");
        selected: Enum = @enumFromInt(0),
        room: ?f32 = null,
        column: f32 = 700,
        most_segments: usize = Widgets.choice_most_segments,

        fn declare(app: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(app.column) } } });
            defer ui.close();
            _ = widgets.choice(ui, id, &app.selected, .{ .room = app.room, .most_segments = app.most_segments });
        }

        fn settle(app: *@This(), fixture: *Fixture(Ui)) !*const Ui.Frame {
            _ = try fixture.driver.frame(app, declare, &.{});
            return fixture.driver.frame(app, declare, &.{});
        }

        fn isSegments(frame: *const Ui.Frame) bool {
            return frame.rectOf(id.indexedChild("segment", 0)) != null;
        }
    };
}

test "a choice of up to four options is segments and of more a dropdown, whichever is selected" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    inline for (2..8) |count| {
        const Enum = Counted(count);
        var app: Choosing(Enum) = .{};
        for (std.enums.values(Enum)) |tag| {
            app.selected = tag;
            const frame = try app.settle(&fixture);
            try testing.expectEqual(count <= 4, Choosing(Enum).isSegments(frame));
        }
    }
}

test "a choice's limit on segments is its own field" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    inline for (.{ 5, 6, 7 }) |count| {
        var app: Choosing(Counted(count)) = .{ .most_segments = 6 };
        try testing.expectEqual(count <= 6, Choosing(Counted(count)).isSegments(try app.settle(&fixture)));
    }
}

test "a choice whose labels do not fit as segments in its room is a dropdown, whichever is selected" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var roomy: Choosing(WordyPlan) = .{ .room = std.math.inf(f32) };
    const frame = try roomy.settle(&fixture);
    try testing.expect(Choosing(WordyPlan).isSegments(frame));
    const segments_width = frame.rectOf(Choosing(WordyPlan).id).?.width;

    for (std.enums.values(WordyPlan)) |plan| {
        var snug: Choosing(WordyPlan) = .{ .selected = plan, .room = segments_width * 2 };
        try testing.expect(Choosing(WordyPlan).isSegments(try snug.settle(&fixture)));
        var tight: Choosing(WordyPlan) = .{ .selected = plan, .room = segments_width / 2 };
        try testing.expect(!Choosing(WordyPlan).isSegments(try tight.settle(&fixture)));
    }
}

test "a choice in a narrow column is a dropdown that shrinks to the column, and segments in a wide one" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const Three = Counted(3);
    var wide: Choosing(Three) = .{ .column = 700, .room = 700 };
    try testing.expect(Choosing(Three).isSegments(try wide.settle(&fixture)));
    const narrow: f32 = 100;
    var app: Choosing(Three) = .{ .column = narrow, .room = narrow };
    for (std.enums.values(Three)) |tag| {
        app.selected = tag;
        const frame = try app.settle(&fixture);
        try testing.expect(!Choosing(Three).isSegments(frame));
        try testing.expect(frame.rectOf(Choosing(Three).id).?.width <= narrow);
    }
}

test "a choice without a given room takes what the viewport leaves, and holds its form as the selection changes" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const Three = Counted(3);
    var app: Choosing(Three) = .{};
    try testing.expect(Choosing(Three).isSegments(try app.settle(&fixture)));
    fixture.driver.viewport = .{ 60, 600 };
    for (std.enums.values(Three)) |tag| {
        app.selected = tag;
        try testing.expect(!Choosing(Three).isSegments(try app.settle(&fixture)));
    }
    fixture.driver.viewport = .{ 800, 600 };
    for (std.enums.values(Three)) |tag| {
        app.selected = tag;
        try testing.expect(Choosing(Three).isSegments(try app.settle(&fixture)));
    }
}

test "choosing a segment of a choice selects it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const Three = Counted(3);
    var app: Choosing(Three) = .{};
    _ = try app.settle(&fixture);
    _ = try fixture.driver.click(&app, Choosing(Three).declare, Choosing(Three).id.indexedChild("segment", 2));
    try testing.expectEqual(@as(Three, @enumFromInt(2)), app.selected);
}

const IndexChoosing = struct {
    const id: zui.Id = .of("index.choosing");
    const labels = [_][]const u8{ "Hourly", "Daily", "Weekly", "Monthly", "Yearly" };
    selected: usize = 1,
    count: usize,

    fn declare(app: *IndexChoosing, ui: *Ui) void {
        _ = widgets.choiceIndex(ui, id, &app.selected, labels[0..app.count], .{ .label = "Frequency" });
    }
};

test "a choice over an index is segments for up to four labels and a dropdown for more or for none" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    for (0..IndexChoosing.labels.len + 1) |count| {
        var app: IndexChoosing = .{ .count = count };
        _ = try fixture.driver.frame(&app, IndexChoosing.declare, &.{});
        const frame = try fixture.driver.frame(&app, IndexChoosing.declare, &.{});
        try testing.expectEqual(count != 0 and count <= 4, frame.rectOf(IndexChoosing.id.indexedChild("segment", 0)) != null);
    }
}

test "choosing a segment of an index choice writes its index" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: IndexChoosing = .{ .count = 3 };
    _ = try fixture.driver.frame(&app, IndexChoosing.declare, &.{});
    _ = try fixture.driver.click(&app, IndexChoosing.declare, IndexChoosing.id.indexedChild("segment", 2));
    try testing.expectEqual(2, app.selected);
}

const Rooms = struct {
    const Room = enum { single, double, family_suite };
    const id: zui.Id = .of("room");
    room: Room = .single,
    direction: zui.Direction = .top_to_bottom,

    fn declare(app: *Rooms, ui: *Ui) void {
        _ = widgets.radioGroup(ui, id, &app.room, .{ .label = "Room", .direction = app.direction });
    }

    fn option(index: usize) zui.Id {
        return id.indexedChild("option", index);
    }
};

test "a radio group chooses by click, and the arrow keys move the choice and the focus with it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Rooms = .{};
    var frame = try driver.frame(&app, Rooms.declare, &.{});
    try testing.expectEqualStrings("Family suite", textCommand(frame, "Family suite").?.payload.text.content);
    _ = try driver.click(&app, Rooms.declare, Rooms.option(2));
    try testing.expectEqual(.family_suite, app.room);

    _ = try driver.focus(&app, Rooms.declare, Rooms.option(2));
    _ = try driver.pressKeys(&app, Rooms.declare, &.{.down});
    try testing.expectEqual(.single, app.room);
    frame = try driver.frame(&app, Rooms.declare, &.{});
    try testing.expect(fixture.ui.focused(Rooms.option(0)));
    _ = try driver.pressKeys(&app, Rooms.declare, &.{.up});
    try testing.expectEqual(.family_suite, app.room);

    app.direction = .left_to_right;
    _ = try driver.frame(&app, Rooms.declare, &.{});
    _ = try driver.pressKeys(&app, Rooms.declare, &.{.right});
    try testing.expectEqual(.single, app.room);
    frame = try driver.frame(&app, Rooms.declare, &.{});
    try testing.expect(frame.rectOf(Rooms.option(1)).?.x > frame.rectOf(Rooms.option(0)).?.x);
}

const RoomsDrawn = struct {
    fn declare(app: *Rooms, ui: *DrawingUi) void {
        _ = drawing_widgets.radioGroup(ui, Rooms.id, &app.room, .{ .label = "Room" });
    }

    fn circleFill(frame: anytype, index: usize) ?zui.Color {
        const option = frame.rectOf(Rooms.option(index)).?;
        const side = drawing_tokens.control_heights.get(.small) / 2 + 4;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.bounds.x == option.x and command.bounds.y >= option.y and command.bounds.y < option.y + option.height and command.bounds.width == side and command.bounds.height == side) return command.payload.rectangle.color;
        }
        return null;
    }

    fn fillOf(ui: *const DrawingUi, index: usize, part: zui_widgets.Part) zui.Color {
        return drawing_widgets.style(ui, part, ui.widgetState(Rooms.option(index))).background.?;
    }
};

test "a radio's dot grows in the chosen option and fades from the one left, at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Rooms = .{};
    var frame = try driver.frame(&app, RoomsDrawn.declare, &.{});
    try testing.expectEqual(RoomsDrawn.fillOf(&fixture.ui, 0, .radio_circle_selected), RoomsDrawn.circleFill(frame, 0).?);
    try testing.expectEqual(RoomsDrawn.fillOf(&fixture.ui, 2, .radio_circle), RoomsDrawn.circleFill(frame, 2).?);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.click(&app, RoomsDrawn.declare, Rooms.option(2));
    try testing.expectEqual(.family_suite, app.room);
    frame = try driver.frame(&app, RoomsDrawn.declare, &.{});
    for ([_]usize{ 0, 2 }) |index| {
        const fill = RoomsDrawn.circleFill(frame, index).?;
        try testing.expect(!fill.eql(RoomsDrawn.fillOf(&fixture.ui, index, .radio_circle)) and !fill.eql(RoomsDrawn.fillOf(&fixture.ui, index, .radio_circle_selected)));
    }
    try testing.expectEqual(zui.NextFrame.next_display_frame, fixture.ui.nextFrame());
    for (0..20) |_| frame = try driver.frame(&app, RoomsDrawn.declare, &.{});
    try testing.expectEqual(RoomsDrawn.fillOf(&fixture.ui, 0, .radio_circle), RoomsDrawn.circleFill(frame, 0).?);
    try testing.expectEqual(RoomsDrawn.fillOf(&fixture.ui, 2, .radio_circle_selected), RoomsDrawn.circleFill(frame, 2).?);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.frame(&app, RoomsDrawn.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    frame = try driver.click(&app, RoomsDrawn.declare, Rooms.option(1));
    try testing.expectEqual(.double, app.room);
    try testing.expectEqual(RoomsDrawn.fillOf(&fixture.ui, 1, .radio_circle_selected), RoomsDrawn.circleFill(frame, 1).?);
    try testing.expectEqual(RoomsDrawn.fillOf(&fixture.ui, 2, .radio_circle), RoomsDrawn.circleFill(frame, 2).?);
    _ = try driver.frame(&app, RoomsDrawn.declare, &.{});
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "only the chosen option is in the Tab order, and each says whether it is chosen" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Rooms = .{ .room = .double };
    _ = try fixture.driver.frame(&app, Rooms.declare, &.{});
    const frame = try fixture.driver.pressKeys(&app, Rooms.declare, &.{.tab});
    try testing.expect(fixture.ui.focused(Rooms.option(1)));
    for (0..3) |index| {
        const node = try nodeOf(frame, Rooms.option(index));
        try testing.expectEqual(zui.SemanticRole.radio, node.role);
        try testing.expectEqual(zui.SemanticChecked.of(index == 1), node.state.checked);
    }
    try testing.expectEqualStrings("Room", (try nodeOf(frame, Rooms.id)).label);
    const ring = borderOf(frame, Rooms.option(1)) orelse return error.NoRing;
    try testing.expectEqual(tokens.colors.get(.focused).get(.focus), ring.color);
    const circle_ring = tokens.colors.get(.idle).get(.accent);
    var rings: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload == .border and command.payload.border.color.eql(circle_ring) and command.payload.border.widths.top == 5.5) rings += 1;
    }
    try testing.expectEqual(1, rings);
}

const Views = struct {
    const View = enum { list, grid, map };
    const id: zui.Id = .of("view");
    view: View = .list,

    fn declare(app: *Views, ui: *DrawingUi) void {
        _ = drawing_widgets.segmented(ui, id, &app.view, .{ .label = "View" });
    }

    fn segment(index: usize) zui.Id {
        return id.indexedChild("segment", index);
    }

    fn thumbX(frame: *const DrawingUi.Frame) ?f32 {
        const surface = drawing_tokens.colors.get(.idle).get(.surface_raised);
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.payload.rectangle.color.eql(surface)) return command.bounds.x;
        }
        return null;
    }

    fn separators(frame: *const DrawingUi.Frame) usize {
        const line = drawing_tokens.colors.get(.idle).get(.outline_muted);
        var count: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.payload.rectangle.color.eql(line) and command.bounds.width == 1) count += 1;
        }
        return count;
    }
};

test "a segmented control slides its thumb to the chosen segment through the toggle spring, and at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Views = .{};
    _ = try driver.frame(&app, Views.declare, &.{});
    var frame = try driver.frame(&app, Views.declare, &.{});
    try testing.expectApproxEqAbs(frame.rectOf(Views.segment(0)).?.x, Views.thumbX(frame).?, 0.5);
    try testing.expectEqual(1, Views.separators(frame));

    _ = try driver.click(&app, Views.declare, Views.segment(2));
    try testing.expectEqual(.map, app.view);
    frame = try driver.frame(&app, Views.declare, &.{});
    const target = frame.rectOf(Views.segment(2)).?.x;
    try testing.expect(Views.thumbX(frame).? < target - 1);
    for (0..40) |_| frame = try driver.frame(&app, Views.declare, &.{});
    try testing.expectApproxEqAbs(target, Views.thumbX(frame).?, 0.5);
    try testing.expectEqual(1, Views.separators(frame));

    _ = try driver.focus(&app, Views.declare, Views.segment(2));
    _ = try driver.pressKeys(&app, Views.declare, &.{.right});
    try testing.expectEqual(.list, app.view);
    _ = try driver.frame(&app, Views.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.pressKeys(&app, Views.declare, &.{.left});
    try testing.expectEqual(.map, app.view);
    frame = try driver.frame(&app, Views.declare, &.{});
    try testing.expectApproxEqAbs(frame.rectOf(Views.segment(2)).?.x, Views.thumbX(frame).?, 0.5);
}

const MirroredViews = struct {
    view: Views.View = .map,
    mirrored: zui.Mirrored = .inherit,

    fn declare(app: *MirroredViews, ui: *DrawingUi) void {
        ui.open(.{ .layout = .{ .mirrored = app.mirrored } });
        _ = drawing_widgets.segmented(ui, Views.id, &app.view, .{ .label = "View" });
        ui.close();
    }
};

test "a segmented control's thumb, segments and arrow keys mirror together, by the element's mirroring rather than the environment's" {
    const Case = struct { direction: zui.ReadingDirection, mirrored: zui.Mirrored, flows_right_to_left: bool };
    const cases = [_]Case{
        .{ .direction = .left_to_right, .mirrored = .yes, .flows_right_to_left = true },
        .{ .direction = .right_to_left, .mirrored = .no, .flows_right_to_left = false },
        .{ .direction = .right_to_left, .mirrored = .inherit, .flows_right_to_left = true },
    };
    for (cases) |case| {
        var fixture: Fixture(DrawingUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: MirroredViews = .{ .mirrored = case.mirrored };
        _ = try driver.frame(&app, MirroredViews.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = case.direction } } });
        const frame = try driver.frame(&app, MirroredViews.declare, &.{});
        const first = frame.rectOf(Views.segment(0)).?;
        const chosen = frame.rectOf(Views.segment(2)).?;
        try testing.expectEqual(case.flows_right_to_left, chosen.x < first.x);
        try testing.expectEqual(null, zui_testing.frame_queries.rowOutOfOrder(frame));
        try testing.expectApproxEqAbs(chosen.x, Views.thumbX(frame).?, 0.5);

        _ = try driver.focus(&app, MirroredViews.declare, Views.segment(2));
        _ = try driver.pressKeys(&app, MirroredViews.declare, &.{if (case.flows_right_to_left) .left else .right});
        try testing.expectEqual(.list, app.view);
    }
}

const Seat = enum { window, aisle, middle, exit_row };

const Chooser = enum { tabs, segmented, radio_group };

const Choosers = struct {
    const tabs_id: zui.Id = .of("choosers.tabs");
    const segments_id: zui.Id = .of("choosers.segments");
    const options_id: zui.Id = .of("choosers.options");

    tab: Seat = .window,
    segment: Seat = .window,
    option: Seat = .window,
    options_disabled: bool = false,

    fn declare(app: *Choosers, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .child_gap = 10 } });
        _ = widgets.tabs(ui, tabs_id, &app.tab, .{});
        _ = widgets.segmented(ui, segments_id, &app.segment, .{});
        _ = widgets.radioGroup(ui, options_id, &app.option, .{ .disabled = app.options_disabled });
        ui.close();
    }

    fn selection(app: *Choosers, chooser: Chooser) *Seat {
        return switch (chooser) {
            .tabs => &app.tab,
            .segmented => &app.segment,
            .radio_group => &app.option,
        };
    }

    fn member(chooser: Chooser, seat: Seat) zui.Id {
        const index = @intFromEnum(seat);
        return switch (chooser) {
            .tabs => tabs_id.indexedChild("tab", index),
            .segmented => segments_id.indexedChild("segment", index),
            .radio_group => options_id.indexedChild("option", index),
        };
    }

    fn pressFrom(app: *Choosers, driver: *zui_testing.Driver(Ui), chooser: Chooser, start: Seat, key: zui.Key) !Seat {
        app.selection(chooser).* = start;
        _ = try driver.frame(app, declare, &.{});
        _ = try driver.focus(app, declare, member(chooser, start));
        _ = try driver.pressKeys(app, declare, &.{key});
        return app.selection(chooser).*;
    }
};

fn expectArrowsMove(driver: *zui_testing.Driver(Ui), app: *Choosers, chooser: Chooser, forward: zui.Key, backward: zui.Key) !void {
    try testing.expectEqual(.aisle, try app.pressFrom(driver, chooser, .window, forward));
    try testing.expectEqual(.middle, try app.pressFrom(driver, chooser, .aisle, forward));
    try testing.expectEqual(.window, try app.pressFrom(driver, chooser, .exit_row, forward));
    try testing.expectEqual(.window, try app.pressFrom(driver, chooser, .aisle, backward));
    try testing.expectEqual(.exit_row, try app.pressFrom(driver, chooser, .window, backward));
}

test "the arrow keys step a tab strip, a segmented control and a radio group, and wrap at their ends" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Choosers = .{};
    _ = try fixture.driver.frame(&app, Choosers.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    for (std.enums.values(Chooser)) |chooser| {
        try expectArrowsMove(&fixture.driver, &app, chooser, .right, .left);
    }
    try testing.expectEqual(.aisle, try app.pressFrom(&fixture.driver, .radio_group, .window, .down));
    try testing.expectEqual(.window, try app.pressFrom(&fixture.driver, .radio_group, .exit_row, .down));
    try testing.expectEqual(.window, try app.pressFrom(&fixture.driver, .radio_group, .aisle, .up));
    try testing.expectEqual(.exit_row, try app.pressFrom(&fixture.driver, .radio_group, .window, .up));
}

test "right to left, the left arrow steps a tab strip, a segmented control and a radio group forward" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Choosers = .{};
    _ = try fixture.driver.frame(&app, Choosers.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = .right_to_left } } });
    for (std.enums.values(Chooser)) |chooser| {
        try expectArrowsMove(&fixture.driver, &app, chooser, .left, .right);
    }
    try testing.expectEqual(.aisle, try app.pressFrom(&fixture.driver, .radio_group, .window, .down));
    try testing.expectEqual(.exit_row, try app.pressFrom(&fixture.driver, .radio_group, .window, .up));
}

test "Home and End move a tab strip's selection to its ends, and a segmented control and a radio group ignore them" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Choosers = .{};
    _ = try driver.frame(&app, Choosers.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    try testing.expectEqual(.window, try app.pressFrom(driver, .tabs, .middle, .home));
    try testing.expectEqual(.exit_row, try app.pressFrom(driver, .tabs, .aisle, .end));
    try testing.expectEqual(.window, try app.pressFrom(driver, .tabs, .window, .home));
    try testing.expectEqual(.exit_row, try app.pressFrom(driver, .tabs, .exit_row, .end));
    for ([_]Chooser{ .segmented, .radio_group }) |chooser| {
        try testing.expectEqual(.middle, try app.pressFrom(driver, chooser, .middle, .home));
        try testing.expectEqual(.middle, try app.pressFrom(driver, chooser, .middle, .end));
    }

    _ = try driver.frame(&app, Choosers.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    try testing.expectEqual(.window, try app.pressFrom(driver, .tabs, .middle, .home));
    try testing.expectEqual(.exit_row, try app.pressFrom(driver, .tabs, .middle, .end));
}

test "Up and Down step a radio group only, and a tab strip and a segmented control leave them" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Choosers = .{};
    _ = try driver.frame(&app, Choosers.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    for ([_]Chooser{ .tabs, .segmented }) |chooser| {
        try testing.expectEqual(.middle, try app.pressFrom(driver, chooser, .middle, .up));
        try testing.expectEqual(.middle, try app.pressFrom(driver, chooser, .middle, .down));
    }
    try testing.expectEqual(.aisle, try app.pressFrom(driver, .radio_group, .window, .down));
    try testing.expectEqual(.window, try app.pressFrom(driver, .radio_group, .aisle, .up));
}

test "a disabled radio group keeps its choice against the arrow keys and clicks" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Choosers = .{ .option = .aisle };
    _ = try driver.frame(&app, Choosers.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.focus(&app, Choosers.declare, Choosers.member(.radio_group, .aisle));
    app.options_disabled = true;
    _ = try driver.frame(&app, Choosers.declare, &.{});
    for ([_]zui.Key{ .down, .up, .right, .left }) |key| {
        _ = try driver.pressKeys(&app, Choosers.declare, &.{key});
        try testing.expectEqual(.aisle, app.option);
    }
    _ = try driver.click(&app, Choosers.declare, Choosers.member(.radio_group, .exit_row));
    try testing.expectEqual(.aisle, app.option);

    app.options_disabled = false;
    _ = try driver.frame(&app, Choosers.declare, &.{});
    _ = try driver.click(&app, Choosers.declare, Choosers.member(.radio_group, .exit_row));
    try testing.expectEqual(.exit_row, app.option);
}

const Nights = struct {
    const id: zui.Id = .of("nights");
    const decrement = id.child("decrement");
    const increment = id.child("increment");
    nights: u8 = 2,

    fn declare(app: *Nights, ui: *Ui) void {
        ui.open(.{ .layout = .{ .padding = .all(20) } });
        _ = widgets.numberStepper(ui, id, &app.nights, .{ .min = 1, .max = 5, .unit = "nights", .label = "Nights" });
        ui.close();
    }
};

test "a number stepper steps with its buttons, disabled at each limit, and with Up and Down" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Nights = .{};
    var frame = try driver.frame(&app, Nights.declare, &.{});
    try testing.expect(textCommand(frame, "2") != null);
    try testing.expect(textCommand(frame, "nights") != null);
    _ = try driver.click(&app, Nights.declare, Nights.decrement);
    try testing.expectEqual(@as(u8, 1), app.nights);
    frame = try driver.click(&app, Nights.declare, Nights.decrement);
    try testing.expectEqual(@as(u8, 1), app.nights);
    try testing.expect((try nodeOf(frame, Nights.decrement)).state.disabled);

    _ = try driver.focus(&app, Nights.declare, Nights.id);
    _ = try driver.pressKeys(&app, Nights.declare, &.{ .up, .up, .up, .up, .up, .up });
    try testing.expectEqual(@as(u8, 5), app.nights);
    frame = try driver.pressKeys(&app, Nights.declare, &.{.down});
    try testing.expectEqual(@as(u8, 4), app.nights);
    const node = try nodeOf(frame, Nights.id);
    try testing.expectEqualStrings("Nights", node.label);
    try testing.expectEqual(@as(f64, 4), node.value.range.value);
    _ = try driver.action(&app, Nights.declare, Nights.id, .{ .adjust = -2 });
    try testing.expectEqual(@as(u8, 2), app.nights);
}

test "right to left, a number stepper's buttons swap sides while its number and unit still read left to right" {
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: Nights = .{};
        _ = try fixture.driver.frame(&app, Nights.declare, &.{.{ .environment = .{ .direction = direction } }});
        const frame = try fixture.driver.frame(&app, Nights.declare, &.{});
        const decrement = frame.rectOf(Nights.decrement).?;
        const increment = frame.rectOf(Nights.increment).?;
        try testing.expectEqual(direction == .right_to_left, increment.x < decrement.x);
        try testing.expect(textCommand(frame, "2").?.bounds.x < textCommand(frame, "nights").?.bounds.x);
    }
}

const HeldRooms = struct {
    const id: zui.Id = .of("rooms");
    const decrement = id.child("decrement");
    const increment = id.child("increment");
    rooms: u8 = 10,

    fn declare(app: *HeldRooms, ui: *Ui) void {
        ui.open(.{ .layout = .{ .padding = .all(20) } });
        _ = widgets.numberStepper(ui, id, &app.rooms, .{ .min = 0, .max = 99 });
        ui.close();
    }
};

fn pressAt(position: [2]f32, at: zui.Instant) [2]zui.Event {
    const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .buttons = .of(&.{.primary}), .at = at };
    return .{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } } };
}

fn releaseAt(position: [2]f32, at: zui.Instant) zui.Event {
    return .{ .pointer_up = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = at } } };
}

test "a held stepper button repeats by the key repeat settings, asking for a frame only at each step, and its release adds none" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.frame_interval_ns = 0;
    driver.now = .fromNanoseconds(std.time.ns_per_s);
    var app: HeldRooms = .{};
    _ = try driver.frame(&app, HeldRooms.declare, &.{ .{ .environment = .{ .key_repeat_delay_seconds = 0.25 } }, .{ .environment = .{ .key_repeat_interval_seconds = 0.125 } } });
    const on_increment = try driver.pointOn(HeldRooms.increment, .{ 0.5, 0.5 });
    const pressed_at = driver.now;
    _ = try driver.frame(&app, HeldRooms.declare, &pressAt(on_increment, pressed_at));
    try testing.expectEqual(@as(u8, 10), app.rooms);
    for ([_]f64{ 0.25, 0.375, 0.5 }, 11..) |due, rooms| {
        try testing.expectEqual(zui.NextFrame{ .at = pressed_at.addSeconds(due) }, fixture.ui.nextFrame());
        driver.now = pressed_at.addSeconds(due);
        _ = try driver.frame(&app, HeldRooms.declare, &.{});
        try testing.expectEqual(@as(u8, @intCast(rooms)), app.rooms);
    }
    _ = try driver.frame(&app, HeldRooms.declare, &.{releaseAt(on_increment, driver.now)});
    try testing.expectEqual(@as(u8, 13), app.rooms);
    _ = try driver.click(&app, HeldRooms.declare, HeldRooms.increment);
    try testing.expectEqual(@as(u8, 14), app.rooms);
    _ = try driver.click(&app, HeldRooms.declare, HeldRooms.decrement);
    try testing.expectEqual(@as(u8, 13), app.rooms);
}

test "a held stepper button stops while the pointer is outside it, catches up a few steps at most, and never repeats where keys do not" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.frame_interval_ns = 0;
    driver.now = .fromNanoseconds(std.time.ns_per_s);
    var app: HeldRooms = .{};
    _ = try driver.frame(&app, HeldRooms.declare, &.{});
    const on_decrement = try driver.pointOn(HeldRooms.decrement, .{ 0.5, 0.5 });
    _ = try driver.frame(&app, HeldRooms.declare, &pressAt(on_decrement, driver.now));
    driver.now = driver.now.addSeconds(5);
    _ = try driver.frame(&app, HeldRooms.declare, &.{});
    try testing.expectEqual(@as(u8, 6), app.rooms);

    const outside: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 700, 500 }, .buttons = .of(&.{.primary}), .at = driver.now };
    _ = try driver.frame(&app, HeldRooms.declare, &.{.{ .pointer_move = .{ .pointer = outside } }});
    driver.now = driver.now.addSeconds(5);
    _ = try driver.frame(&app, HeldRooms.declare, &.{});
    try testing.expectEqual(@as(u8, 6), app.rooms);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    _ = try driver.frame(&app, HeldRooms.declare, &.{releaseAt(outside.position, driver.now)});

    app.rooms = 1;
    _ = try driver.frame(&app, HeldRooms.declare, &pressAt(on_decrement, driver.now));
    driver.now = driver.now.addSeconds(5);
    _ = try driver.frame(&app, HeldRooms.declare, &.{});
    _ = try driver.frame(&app, HeldRooms.declare, &.{});
    try testing.expectEqual(@as(u8, 0), app.rooms);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    _ = try driver.frame(&app, HeldRooms.declare, &.{releaseAt(on_decrement, driver.now)});
    app.rooms = 6;

    _ = try driver.frame(&app, HeldRooms.declare, &.{.{ .environment = .{ .key_repeat_interval_seconds = 0 } }});
    _ = try driver.frame(&app, HeldRooms.declare, &pressAt(on_decrement, driver.now));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    driver.now = driver.now.addSeconds(5);
    _ = try driver.frame(&app, HeldRooms.declare, &.{releaseAt(on_decrement, driver.now)});
    try testing.expectEqual(@as(u8, 5), app.rooms);
}

test "typing into a focused number stepper replaces its value" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Nights = .{};
    _ = try driver.frame(&app, Nights.declare, &.{});
    _ = try driver.focus(&app, Nights.declare, Nights.id);
    _ = try driver.typeText(&app, Nights.declare, "4");
    try testing.expectEqual(@as(u8, 4), app.nights);
    _ = try driver.typeText(&app, Nights.declare, "0");
    try testing.expectEqual(@as(u8, 5), app.nights);
    _ = try driver.pressKeys(&app, Nights.declare, &.{.backspace});
    try testing.expectEqual(@as(u8, 4), app.nights);
    const frame = try driver.typeText(&app, Nights.declare, "x");
    try testing.expectEqual(@as(u8, 4), app.nights);
    try testing.expect(textCommand(frame, "4") != null);
}

test "dragging a number stepper's value sideways scrubs a step for every four units" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Nights = .{ .nights = 1 };
    _ = try driver.frame(&app, Nights.declare, &.{});
    const start = try driver.pointOn(Nights.id.child("value"), .{ 0.5, 0.5 });
    const down = mouse(driver, start);
    _ = try driver.frame(&app, Nights.declare, &.{ .{ .pointer_move = .{ .pointer = down } }, .{ .pointer_down = .{ .pointer = down } } });
    _ = try driver.frame(&app, Nights.declare, &.{.{ .pointer_move = .{ .pointer = mouse(driver, .{ start[0] + 9, start[1] }) } }});
    try testing.expectEqual(@as(u8, 3), app.nights);
    _ = try driver.frame(&app, Nights.declare, &.{.{ .pointer_move = .{ .pointer = mouse(driver, .{ start[0] + 100, start[1] }) } }});
    try testing.expectEqual(@as(u8, 5), app.nights);
    _ = try driver.frame(&app, Nights.declare, &.{.{ .pointer_up = .{ .pointer = mouse(driver, .{ start[0] + 100, start[1] }) } }});
}

const EditedField = struct {
    const id: zui.Id = .of("edited");
    const wide = 780;
    const narrow = 160;

    bytes: [64]u8 = undefined,
    text: zui_widgets.EditableText = undefined,
    tokens: zui.design.Tokens(Ui, void) = .{},
    purpose: zui.TextPurpose = .text,
    width: f32 = wide,

    fn resolve(app: *EditedField, value: []const u8, text_scale: f32) void {
        app.text = .init(&app.bytes, value);
        _ = zui_design.resolve(zui_design.default, .{ .text_scale = text_scale }, &app.tokens);
    }

    fn declare(app: *EditedField, ui: *Ui) void {
        const used: Widgets = .{ .skin = .{ .tokens = &app.tokens } };
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(app.width) }, .padding = .all(16) } });
        _ = used.textField(ui, id, &app.text, .{ .label = "Name", .purpose = app.purpose });
        ui.close();
    }

    fn reading(direction: zui.ReadingDirection) zui.Event {
        return .{ .environment = .{ .direction = direction } };
    }

    fn onlyLine(frame: *const Ui.Frame) !Ui.RenderCommand {
        var line: ?Ui.RenderCommand = null;
        for (frame.commands()) |command| {
            if (command.payload != .text) continue;
            if (line != null) return error.ValueDrawnInPieces;
            line = command;
        }
        return line orelse error.ValueNotDrawn;
    }

    fn caretOf(frame: *const Ui.Frame) !zui.Rect {
        return frame.rectOf(id.child("caret")) orelse error.NoCaret;
    }

    fn click(app: *EditedField, driver: *zui_testing.Driver(Ui), x: f32) !u32 {
        const field = driver.ui.rectOf(id).?;
        const frame = try driver.clickAt(app, declare, id, .{ (x - field.x) / field.width, 0.5 });
        return frame.requests().text_input.?.selection[1];
    }
};

const field_scales = [_]f32{ 1, 1.25, 1.5, 2 };
const field_text_scales = [_]f32{ 1, 1.1, 2 };
const directions = [_]zui.ReadingDirection{ .left_to_right, .right_to_left };

test "every glyph of a field's value holds still as its caret comes, passes and leaves, the caret on whole pixels" {
    const value = "Ada Lovelace";
    for (field_scales) |scale| for (field_text_scales) |text_scale| for (directions) |direction| for ([_]zui.TextPurpose{ .text, .password }) |purpose| {
        errdefer std.debug.print("at a scale of {d}, a text scale of {d}, {t}, {t}\n", .{ scale, text_scale, direction, purpose });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = @splat(scale);
        var app: EditedField = .{ .purpose = purpose };
        app.resolve(value, text_scale);
        _ = try driver.frame(&app, EditedField.declare, &.{EditedField.reading(direction)});
        const at_rest = try EditedField.onlyLine(try driver.frame(&app, EditedField.declare, &.{}));
        const shown = if (purpose == .password) SignIn.mask ** value.len else value;
        try testing.expectEqualStrings(shown, at_rest.payload.text.content);

        _ = try driver.focus(&app, EditedField.declare, EditedField.id);
        const advance = fixture.text.zuiMeasure(if (purpose == .password) SignIn.mask else "a", .{ .font = 0, .size = at_rest.payload.text.style.size, .letter_spacing = at_rest.payload.text.style.letter_spacing })[0];
        var before: usize = value.len;
        while (true) : (before -= 1) {
            errdefer std.debug.print("with {d} characters before the caret\n", .{before});
            const frame = try driver.frame(&app, EditedField.declare, &.{});
            const line = try EditedField.onlyLine(frame);
            try testing.expectEqual(at_rest.bounds, line.bounds);
            try testing.expectEqualStrings(shown, line.payload.text.content);
            const caret = try EditedField.caretOf(frame);
            const steps_from_text = (caret.x - line.bounds.x) * scale;
            try testing.expectApproxEqAbs(@floor(@as(f32, @floatFromInt(before)) * advance * scale + 0.5 + 1.0 / 512.0), steps_from_text, 0.01);
            try testing.expectApproxEqAbs(@round(caret.x * scale), caret.x * scale, 0.01);
            try testing.expectEqual(caret, frame.requests().text_input.?.caret);
            const visible = frame.rectOf(EditedField.id.child("scroll")).?;
            try testing.expect(caret.x >= visible.x - 0.01 and caret.x + caret.width <= visible.x + visible.width + 0.01);
            if (before == 0) break;
            _ = try driver.pressKeys(&app, EditedField.declare, &.{.left});
        }

        fixture.ui.requestFocus(.none);
        _ = try driver.frame(&app, EditedField.declare, &.{});
        const left = try driver.frame(&app, EditedField.declare, &.{});
        try testing.expect(!fixture.ui.focused(EditedField.id));
        try testing.expectEqual(at_rest.bounds, (try EditedField.onlyLine(left)).bounds);
    };
}

test "a mask drawn in several runs keeps its glyphs still and its caret at the end of what is before it" {
    const masks_in_a_run = 32;
    for (field_scales) |scale| for (field_text_scales) |text_scale| for (directions) |direction| {
        errdefer std.debug.print("at a scale of {d}, a text scale of {d}, {t}\n", .{ scale, text_scale, direction });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = @splat(scale);
        driver.viewport = .{ 3000, 600 };
        var app: EditedField = .{ .purpose = .password, .width = 2800 };
        app.resolve("0123456789" ** 4, text_scale);
        _ = try driver.frame(&app, EditedField.declare, &.{EditedField.reading(direction)});
        var frame = try driver.frame(&app, EditedField.declare, &.{});
        const first = (textCommand(frame, SignIn.mask ** masks_in_a_run) orelse return error.NoFirstRun).bounds;
        const last = (textCommand(frame, SignIn.mask ** (40 - masks_in_a_run)) orelse return error.NoLastRun).bounds;

        _ = try driver.focus(&app, EditedField.declare, EditedField.id);
        frame = try driver.frame(&app, EditedField.declare, &.{});
        try testing.expectApproxEqAbs(last.x + last.width, (try EditedField.caretOf(frame)).x, 0.01);
        for (0..40 - masks_in_a_run) |_| frame = try driver.pressKeys(&app, EditedField.declare, &.{.left});
        try testing.expectApproxEqAbs(last.x, (try EditedField.caretOf(frame)).x, 0.01);
        try testing.expectEqual(first, textCommand(frame, SignIn.mask ** masks_in_a_run).?.bounds);
        try testing.expectEqual(last, textCommand(frame, SignIn.mask ** (40 - masks_in_a_run)).?.bounds);
    };
}

test "a click in a field lands on the boundary nearest it, on both sides of the caret" {
    const value = "Ada Lovelace";
    for (field_scales) |scale| for (directions) |direction| for ([_]zui.TextPurpose{ .text, .password }) |purpose| {
        errdefer std.debug.print("at a scale of {d}, {t}, {t}\n", .{ scale, direction, purpose });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = @splat(scale);
        var app: EditedField = .{ .purpose = purpose };
        app.resolve(value, 1);
        _ = try driver.frame(&app, EditedField.declare, &.{EditedField.reading(direction)});
        const line = (try EditedField.onlyLine(try driver.frame(&app, EditedField.declare, &.{}))).bounds;
        const advance = line.width / value.len;
        for ([_]u32{ 0, 5, value.len }) |caret_at| for (0..value.len + 1) |nearest| for ([_]f32{ -0.4, 0.4 }) |aside| {
            errdefer std.debug.print("a click {d} characters aside boundary {d}, the caret at {d}\n", .{ aside, nearest, caret_at });
            try testing.expectEqual(caret_at, try app.click(driver, line.x + advance * @as(f32, @floatFromInt(caret_at))));
            const clicked = try app.click(driver, line.x + advance * (@as(f32, @floatFromInt(nearest)) + aside));
            try testing.expectEqual(@as(u32, @intCast(nearest)), clicked);
        };
    };
}

test "a text composed inside a field's value is drawn at the caret, which stands at the end of what is before it" {
    for (field_scales) |scale| for (directions) |direction| {
        errdefer std.debug.print("at a scale of {d}, {t}\n", .{ scale, direction });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = @splat(scale);
        var app: EditedField = .{};
        app.resolve("Ada", 1);
        _ = try driver.frame(&app, EditedField.declare, &.{EditedField.reading(direction)});
        _ = try driver.focus(&app, EditedField.declare, EditedField.id);
        _ = try driver.pressKeys(&app, EditedField.declare, &.{.left});
        const at_rest = (try EditedField.onlyLine(try driver.frame(&app, EditedField.declare, &.{}))).bounds;

        const frame = try driver.frame(&app, EditedField.declare, &.{.{ .composition = .{ .field = EditedField.id.hash, .text = "かな", .caret = 3, .at = driver.now } }});
        const before = (textCommand(frame, "Ad") orelse return error.ValueNotDrawn).bounds;
        const composed_before = (textCommand(frame, "か") orelse return error.CompositionNotDrawn).bounds;
        const caret = try EditedField.caretOf(frame);
        const composed_after = (textCommand(frame, "な") orelse return error.CompositionNotDrawn).bounds;
        const after = (textCommand(frame, "a") orelse return error.ValueNotDrawn).bounds;
        try testing.expectApproxEqAbs(before.x + before.width, composed_before.x, 0.01);
        try testing.expectApproxEqAbs(composed_before.x + composed_before.width, caret.x, 0.01);
        try testing.expectApproxEqAbs(caret.x + caret.width, composed_after.x, 0.01);
        try testing.expectApproxEqAbs(composed_after.x + composed_after.width, after.x, 0.01);
        try testing.expectEqual(caret, frame.requests().text_input.?.caret);
        for ([_]zui.Id{ EditedField.id.child("composed before"), EditedField.id.child("composed after") }) |part| {
            const underline = borderOf(frame, part) orelse return error.NoUnderline;
            try testing.expect(underline.widths.bottom > 0);
        }

        _ = try driver.frame(&app, EditedField.declare, &.{.{ .composition = .{ .field = EditedField.id.hash, .text = "", .caret = 0, .at = driver.now } }});
        const ended = try driver.frame(&app, EditedField.declare, &.{});
        try testing.expectEqual(at_rest, (try EditedField.onlyLine(ended)).bounds);
    };
}

test "a value longer than its field scrolls until its caret is seen, at both ends and between them" {
    const value = "Ada Lovelace and Charles Babbage";
    for (field_scales) |scale| for (field_text_scales) |text_scale| for (directions) |direction| {
        errdefer std.debug.print("at a scale of {d}, a text scale of {d}, {t}\n", .{ scale, text_scale, direction });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = @splat(scale);
        var app: EditedField = .{ .width = EditedField.narrow };
        app.resolve(value, text_scale);
        _ = try driver.frame(&app, EditedField.declare, &.{EditedField.reading(direction)});
        _ = try driver.focus(&app, EditedField.declare, EditedField.id);
        for ([_]zui.Key{ .end, .left, .home, .right, .end, .home }) |key| {
            errdefer std.debug.print("after {t}\n", .{key});
            const frame = try driver.pressKeys(&app, EditedField.declare, &.{key});
            const visible = frame.rectOf(EditedField.id.child("scroll")).?;
            const line = (try EditedField.onlyLine(frame)).bounds;
            const caret = try EditedField.caretOf(frame);
            try testing.expect(line.width > visible.width);
            try testing.expect(caret.x >= visible.x - 0.01 and caret.x + caret.width <= visible.x + visible.width + 0.01);
            const drawn = for (frame.commands()) |command| {
                if (command.id == EditedField.id.child("caret").hash and command.payload == .rectangle) break command.bounds;
            } else return error.CaretNotDrawn;
            try testing.expectEqual(caret, drawn);
            switch (key) {
                .home => try testing.expectApproxEqAbs(visible.x, line.x, 0.01),
                .end => try testing.expectApproxEqAbs(line.x + line.width, caret.x, 1 / scale + 0.01),
                else => {},
            }
        }
    };
}

test "among cells a caret wide enough to fill one is drawn beneath the letter it stands before" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.scale = .{ 0.25, 0.125 };
    var app: EditedField = .{};
    app.resolve("Ada", 1);
    _ = try driver.frame(&app, EditedField.declare, &.{});
    _ = try driver.focus(&app, EditedField.declare, EditedField.id);
    const frame = try driver.pressKeys(&app, EditedField.declare, &.{.home});
    var caret_drawn = false;
    for (frame.commands()) |command| {
        if (command.id == EditedField.id.child("caret").hash and command.payload == .rectangle) {
            caret_drawn = true;
            try testing.expectEqual(1 / driver.scale[0], command.bounds.width);
        }
        if (command.payload == .text) try testing.expect(caret_drawn);
    }
    try testing.expect(caret_drawn);
}

const Search = struct {
    const id: zui.Id = .of("search");
    bytes: [32]u8 = undefined,
    query: zui_widgets.EditableText = undefined,

    fn init(app: *Search, initial: []const u8) void {
        app.query = .init(&app.bytes, initial);
    }

    fn declare(app: *Search, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(300) }, .padding = .all(10) } });
        _ = widgets.searchField(ui, id, &app.query, .{ .shortcut = "Ctrl K", .label = "Search" });
        ui.close();
    }
};

test "a search field shows its shortcut while empty and unfocused, and a clear button while it has text" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Search = .{};
    app.init("");
    var frame = try driver.frame(&app, Search.declare, &.{});
    try testing.expect(textCommand(frame, "Ctrl K") != null);
    try testing.expect(textCommand(frame, "Search") != null);
    try testing.expectEqual(null, frame.rectOf(Search.id.child("clear")));
    try testing.expectEqual(1, frame.diagnostics.missing_icons);
    const field = rectangleOf(frame, Search.id).?;
    try testing.expectEqual(frame.rectOf(Search.id).?.height / 2, field.corner_radius.top_left);

    _ = try driver.focus(&app, Search.declare, Search.id);
    frame = try driver.typeText(&app, Search.declare, "lisbon");
    try testing.expectEqual(null, textCommand(frame, "Ctrl K"));
    frame = try driver.frame(&app, Search.declare, &.{});
    try testing.expect(textCommand(frame, "×") != null);
    _ = try driver.click(&app, Search.declare, Search.id.child("clear"));
    try testing.expectEqualStrings("", app.query.slice());
}

const Placeheld = struct {
    const id: zui.Id = .of("placeheld");
    bytes: [32]u8 = undefined,
    text: zui_widgets.EditableText = undefined,

    fn declare(app: *Placeheld, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(300) }, .padding = .all(10) } });
        _ = widgets.textField(ui, id, &app.text, .{ .label = "Name", .placeholder = "Ada Lovelace" });
        ui.close();
    }
};

test "a focused empty text field keeps its placeholder beside its caret until a character is typed" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Placeheld = .{};
    app.text = .init(&app.bytes, "");
    var frame = try driver.frame(&app, Placeheld.declare, &.{});
    const unfocused = (textCommand(frame, "Ada Lovelace") orelse return error.PlaceholderHidden).bounds;
    try testing.expectEqual(null, frame.rectOf(Placeheld.id.child("caret")));

    frame = try driver.focus(&app, Placeheld.declare, Placeheld.id);
    const placeholder = (textCommand(frame, "Ada Lovelace") orelse return error.PlaceholderHidden).bounds;
    const caret = frame.rectOf(Placeheld.id.child("caret")) orelse return error.NoCaret;
    try testing.expectEqual(unfocused, placeholder);
    try testing.expectApproxEqAbs(placeholder.x, caret.x, 0.5);

    frame = try driver.typeText(&app, Placeheld.declare, "A");
    try testing.expectEqual(null, textCommand(frame, "Ada Lovelace"));
    try testing.expect(textCommand(frame, "A") != null);
}

test "right to left, a focused empty text field's caret sits at the right edge where its placeholder starts" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Placeheld = .{};
    app.text = .init(&app.bytes, "");
    _ = try driver.frame(&app, Placeheld.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    const unfocused = (textCommand(try driver.frame(&app, Placeheld.declare, &.{}), "Ada Lovelace") orelse return error.PlaceholderHidden).bounds;
    const frame = try driver.focus(&app, Placeheld.declare, Placeheld.id);
    const placeholder = (textCommand(frame, "Ada Lovelace") orelse return error.PlaceholderHidden).bounds;
    const caret = frame.rectOf(Placeheld.id.child("caret")) orelse return error.NoCaret;
    try testing.expectEqual(unfocused, placeholder);
    try testing.expectApproxEqAbs(placeholder.x + placeholder.width, caret.x + caret.width, 0.5);
}

test "a composition in progress hides a text field's placeholder" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Placeheld = .{};
    app.text = .init(&app.bytes, "");
    _ = try driver.frame(&app, Placeheld.declare, &.{});
    _ = try driver.focus(&app, Placeheld.declare, Placeheld.id);
    _ = try driver.frame(&app, Placeheld.declare, &.{});
    const preedit = "かな";
    const frame = try driver.frame(&app, Placeheld.declare, &.{.{ .composition = .{ .field = Placeheld.id.hash, .text = preedit, .caret = 6, .at = driver.now } }});
    try testing.expectEqual(null, textCommand(frame, "Ada Lovelace"));
    try testing.expect(textCommand(frame, preedit) != null);
}

test "Escape clears a search field, and a second Escape leaves it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Search = .{};
    app.init("harbor");
    _ = try driver.frame(&app, Search.declare, &.{});
    _ = try driver.focus(&app, Search.declare, Search.id);
    _ = try driver.pressKeys(&app, Search.declare, &.{.escape});
    try testing.expectEqualStrings("", app.query.slice());
    try testing.expect(fixture.ui.focused(Search.id));
    _ = try driver.pressKeys(&app, Search.declare, &.{.escape});
    _ = try driver.frame(&app, Search.declare, &.{});
    try testing.expect(!fixture.ui.focused(Search.id));
}

const Toolbar = struct {
    const close: zui.Id = .of("close");
    const help: zui.Id = .of("help");
    closes: u32 = 0,
    follows: u32 = 0,
    used: Widgets = widgets,

    fn declare(app: *Toolbar, ui: *Ui) void {
        ui.open(.{ .layout = .{ .padding = .all(10), .child_gap = 10, .child_alignment = .{ .y = .center } } });
        if (app.used.iconButton(ui, close, .close, .{ .label = "Close", .size = .small })) app.closes += 1;
        if (app.used.link(ui, help, "Help", "https://example.com/help")) app.follows += 1;
        ui.close();
    }

    fn underline(frame: *const Ui.Frame) ?zui.Color {
        const decoration = textCommand(frame, "Help").?.payload.text.decorationIn(frame.textDecorations());
        return if (decoration.line == .underline) decoration.color else null;
    }
};

test "an icon button is a square of its size, named by its label, and draws its icon only from an icon font" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Toolbar = .{};
    var frame = try driver.frame(&app, Toolbar.declare, &.{});
    const side = tokens.control_heights.get(.small);
    try testing.expectEqual(side, frame.rectOf(Toolbar.close).?.width);
    try testing.expectEqual(side, frame.rectOf(Toolbar.close).?.height);
    const node = try nodeOf(frame, Toolbar.close);
    try testing.expectEqual(zui.SemanticRole.button, node.role);
    try testing.expectEqualStrings("Close", node.label);
    try testing.expectEqual(1, frame.diagnostics.missing_icons);
    _ = try driver.click(&app, Toolbar.declare, Toolbar.close);
    _ = try driver.focus(&app, Toolbar.declare, Toolbar.close);
    _ = try driver.pressKeys(&app, Toolbar.declare, &.{.space});
    try testing.expectEqual(@as(u32, 2), app.closes);

    frame = try driver.hover(&app, Toolbar.declare, Toolbar.close);
    try testing.expectEqual(tokens.colors.get(.hovered).get(.secondary_container), rectangleOf(frame, Toolbar.close).?.color);
    app.used = icon_widgets;
    frame = try driver.frame(&app, Toolbar.declare, &.{});
    const glyph = textCommand(frame, "*").?.payload.text.style;
    try testing.expectEqual(icon_tokens.icon_sizes.get(.small), glyph.size);
    try testing.expectEqual(icon_tokens.colors.get(.hovered).get(.on_surface), glyph.color);
    try testing.expectEqual(0, frame.diagnostics.missing_icons);
}

test "a link is underlined faintly until hovered, reports its address, and is followed by click or Enter" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Toolbar = .{};
    var frame = try driver.frame(&app, Toolbar.declare, &.{});
    const accent = color(.on_surface_accent);
    try testing.expectEqual(accent, textCommand(frame, "Help").?.payload.text.style.color);
    try testing.expectApproxEqAbs(@as(f32, 0.4), @as(f32, @floatFromInt(Toolbar.underline(frame).?.a)) / 255, 0.01);
    try testing.expect(frame.rectOf(Toolbar.help).?.height >= tokens.target_floors.get(.pointer));
    const node = try nodeOf(frame, Toolbar.help);
    try testing.expectEqual(zui.SemanticRole.link, node.role);
    try testing.expectEqualStrings("https://example.com/help", node.value.text);

    frame = try driver.hover(&app, Toolbar.declare, Toolbar.help);
    try testing.expectEqual(@as(u8, 255), Toolbar.underline(frame).?.a);
    _ = try driver.click(&app, Toolbar.declare, Toolbar.help);
    _ = try driver.focus(&app, Toolbar.declare, Toolbar.help);
    _ = try driver.pressKeys(&app, Toolbar.declare, &.{.enter});
    try testing.expectEqual(@as(u32, 2), app.follows);
}

const WrappedLink = struct {
    const id: zui.Id = .of("wrapped_link");

    fn declare(_: *WrappedLink, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(80) } } });
        _ = widgets.link(ui, id, "Terms of carriage by sea", "https://example.com/terms");
        ui.close();
    }
};

test "a link wrapped by its parent is underlined on each of its lines and is as tall as they are" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: WrappedLink = .{};
    const frame = try fixture.driver.frame(&app, WrappedLink.declare, &.{});
    var lines: f32 = 0;
    var line_height: f32 = 0;
    for (frame.commands()) |command| if (command.payload == .text) {
        const decoration = command.payload.text.decorationIn(frame.textDecorations());
        try testing.expectEqual(zui.TextDecorationLine.underline, decoration.line);
        try testing.expectEqual(1, decoration.thickness);
        lines += 1;
        line_height = command.bounds.height;
    };
    try testing.expect(lines >= 2);
    const link = frame.rectOf(WrappedLink.id).?;
    try testing.expectEqual(80, link.width);
    try testing.expectEqual(lines * line_height, link.height);
}

const ShortLink = struct {
    const id: zui.Id = .of("short_link");

    fn declare(_: *ShortLink, ui: *Ui) void {
        ui.open(.{ .layout = .{ .padding = .all(10) } });
        _ = widgets.link(ui, id, "?", "https://example.com/help");
        ui.close();
    }
};

test "a link shorter than the pointer's floor is hit across the whole floor, its text centred at its own width" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: ShortLink = .{};
    const frame = try fixture.driver.frame(&app, ShortLink.declare, &.{});
    const floor = tokens.target_floors.get(.pointer);
    const target = frame.rectOf(ShortLink.id).?;
    const drawn = textCommand(frame, "?").?.bounds;
    try testing.expect(drawn.width < floor);
    try testing.expect(target.width >= floor and target.height >= floor);
    try testing.expectApproxEqAbs(target.x + (target.width - drawn.width) / 2, drawn.x, 0.5);
}

const steppers_text_scale = 3;
const large_text_tokens = TokensIn(Ui, false, .{ .theme = .dark, .factors = compact_factors, .text_scale = steppers_text_scale });
const compact_factors: zui.design.Factors = factors: {
    var factors = zui_design.default.factors;
    factors.spacing = .compact;
    break :factors factors;
};
const large_text_widgets: Widgets = .{ .skin = .{ .tokens = &large_text_tokens } };

const StackedSteppers = struct {
    const first: zui.Id = .of("first");
    const second: zui.Id = .of("second");
    adults: u8 = 2,
    children: u8 = 1,

    fn declare(app: *StackedSteppers, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(10) } });
        _ = large_text_widgets.numberStepper(ui, first, &app.adults, .{ .min = 0, .max = 9, .label = "Adults" });
        _ = large_text_widgets.numberStepper(ui, second, &app.children, .{ .min = 0, .max = 9, .label = "Children" });
        ui.close();
    }
};

test "a number stepper is as tall as its value under large text, so stacked steppers never overlap" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: StackedSteppers = .{};
    const frame = try fixture.driver.frame(&app, StackedSteppers.declare, &.{});
    for ([_]zui.Id{ StackedSteppers.first, StackedSteppers.second }) |stepper| {
        const outer = frame.rectOf(stepper).?;
        const value = frame.rectOf(stepper.child("value")).?;
        try testing.expect(value.height >= large_text_tokens.text_styles.get(.numeric).line_height);
        try testing.expect(value.y >= outer.y and value.y + value.height <= outer.y + outer.height);
    }
    const first = frame.rectOf(StackedSteppers.first.child("value")).?;
    try testing.expect(first.y + first.height <= frame.rectOf(StackedSteppers.second).?.y);
}

const Filters = struct {
    const sea: zui.Id = .of("sea");
    const city: zui.Id = .of("city");
    sea_view: bool = false,
    toggles: u32 = 0,
    closes: u32 = 0,

    fn declare(app: *Filters, ui: *DrawingUi) void {
        ui.open(.{ .layout = .{ .padding = .all(10), .child_gap = 10 } });
        if (drawing_widgets.chip(ui, sea, "Sea view", .{ .selected = &app.sea_view }).toggled) app.toggles += 1;
        if (drawing_widgets.chip(ui, city, "Lisbon", .{ .closable = true }).closed) app.closes += 1;
        ui.close();
    }
};

test "a filter chip toggles by click and Space, filling in accent_container and leading with a growing check" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Filters = .{};
    var frame = try driver.frame(&app, Filters.declare, &.{});
    const resting_width = frame.rectOf(Filters.sea).?.width;
    try testing.expectEqual(drawing_tokens.colors.get(.idle).get(.surface_sunken), rectangleOf(frame, Filters.sea).?.color);

    _ = try driver.click(&app, Filters.declare, Filters.sea);
    try testing.expect(app.sea_view);
    frame = try driver.frame(&app, Filters.declare, &.{});
    const partway = frame.rectOf(Filters.sea).?.width;
    try testing.expect(partway > resting_width);
    for (0..20) |_| frame = try driver.frame(&app, Filters.declare, &.{});
    const full = drawing_tokens.icon_sizes.get(.small) + drawing_tokens.space(.xs);
    try testing.expectApproxEqAbs(resting_width + full, frame.rectOf(Filters.sea).?.width, 0.5);
    try testing.expect(partway < resting_width + full);
    try testing.expectEqual(drawing_tokens.colors.get(.hovered).get(.accent_container), rectangleOf(frame, Filters.sea).?.color);
    try testing.expectEqual(1, frame.diagnostics.missing_icons);

    _ = try driver.focus(&app, Filters.declare, Filters.sea);
    _ = try driver.pressKeys(&app, Filters.declare, &.{.space});
    try testing.expect(!app.sea_view);
    try testing.expectEqual(@as(u32, 2), app.toggles);
}

test "a filter chip's check shrinks away and its fill fades when it is deselected, at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Filters = .{ .sea_view = true };
    var frame = try driver.frame(&app, Filters.declare, &.{});
    const resting_width = frame.rectOf(Filters.sea).?.width;
    const full = drawing_tokens.icon_sizes.get(.small) + drawing_tokens.space(.xs);
    try testing.expectEqual(drawing_tokens.colors.get(.idle).get(.accent_container), rectangleOf(frame, Filters.sea).?.color);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.click(&app, Filters.declare, Filters.sea);
    try testing.expect(!app.sea_view);
    frame = try driver.frame(&app, Filters.declare, &.{});
    const leaving = frame.rectOf(Filters.sea).?.width;
    try testing.expect(leaving < resting_width and leaving > resting_width - full);
    const fill = rectangleOf(frame, Filters.sea).?.color;
    const selected_fill = drawing_widgets.style(&fixture.ui, .chip_selected, fixture.ui.widgetState(Filters.sea)).background.?;
    const plain_fill = drawing_widgets.style(&fixture.ui, .chip, fixture.ui.widgetState(Filters.sea)).background.?;
    try testing.expect(!fill.eql(selected_fill) and !fill.eql(plain_fill));
    try testing.expectEqual(zui.NextFrame.next_display_frame, fixture.ui.nextFrame());
    for (0..20) |_| frame = try driver.frame(&app, Filters.declare, &.{});
    try testing.expectApproxEqAbs(resting_width - full, frame.rectOf(Filters.sea).?.width, 0.5);
    try testing.expectEqual(plain_fill, rectangleOf(frame, Filters.sea).?.color);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.frame(&app, Filters.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.click(&app, Filters.declare, Filters.sea);
    try testing.expect(app.sea_view);
    frame = try driver.click(&app, Filters.declare, Filters.sea);
    try testing.expect(!app.sea_view);
    try testing.expectApproxEqAbs(resting_width - full, frame.rectOf(Filters.sea).?.width, 0.5);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a closable chip closes by its button, by Delete or Backspace, and by a dismiss action" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Filters = .{};
    const frame = try driver.frame(&app, Filters.declare, &.{});
    const close = frame.rectOf(Filters.city.child("close")).?;
    try testing.expect(close.height >= drawing_tokens.target_floors.get(.pointer));
    try testing.expect(textCommand(frame, "×") != null);
    _ = try driver.click(&app, Filters.declare, Filters.city.child("close"));
    try testing.expectEqual(@as(u32, 1), app.closes);
    _ = try driver.focus(&app, Filters.declare, Filters.city);
    _ = try driver.pressKeys(&app, Filters.declare, &.{.delete});
    _ = try driver.pressKeys(&app, Filters.declare, &.{.backspace});
    try testing.expectEqual(@as(u32, 3), app.closes);
}

const DismissableTag = struct {
    const id: zui.Id = .of("tag");
    closes: u32 = 0,

    fn declare(app: *DismissableTag, ui: *Ui) void {
        if (widgets.chip(ui, id, "Urgent", .{ .closable = true }).closed) app.closes += 1;
    }
};

test "a closable chip lists the dismiss action" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: DismissableTag = .{};
    const frame = try fixture.driver.frame(&app, DismissableTag.declare, &.{});
    try testing.expect((try nodeOf(frame, DismissableTag.id)).actions.contains(.dismiss));
    _ = try fixture.driver.action(&app, DismissableTag.declare, DismissableTag.id, .dismiss);
    try testing.expectEqual(@as(u32, 1), app.closes);
}

const Breakfast = struct {
    const id: zui.Id = .of("breakfast");
    on: bool = false,

    fn declare(app: *Breakfast, ui: *DrawingUi) void {
        _ = drawing_widgets.toggle(ui, id, "Breakfast", &app.on, .{});
    }

    fn declareFlat(app: *Breakfast, ui: *Ui) void {
        _ = widgets.toggle(ui, id, "Breakfast", &app.on, .{});
    }

    fn declareWithoutMotion(app: *Breakfast, ui: *Ui) void {
        _ = no_motion_widgets.toggle(ui, id, "Breakfast", &app.on, .{});
    }

    fn thumbBounds(frame: anytype) ?zui.Rect {
        const side = drawing_tokens.control_heights.get(.small) - 8;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.bounds.height == side) return command.bounds;
        }
        return null;
    }

    fn thumbColor(frame: anytype) ?zui.Color {
        const side = drawing_tokens.control_heights.get(.small) - 8;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.bounds.height == side) return command.payload.rectangle.color;
        }
        return null;
    }

    fn trackColor(frame: anytype) ?zui.Color {
        const track_height = drawing_tokens.control_heights.get(.small) - 4;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.bounds.height == track_height) return command.payload.rectangle.color;
        }
        return null;
    }

    /// The rectangle as tall as the thumb, which is in `state`'s layer of
    /// `surface`.
    fn thumb(frame: anytype, surface: zui.design.ColorRole, state: zui.WidgetState) ?zui.Rect {
        const side = drawing_tokens.control_heights.get(.small) - 8;
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.bounds.height == side) {
                if (!command.payload.rectangle.color.eql(drawing_tokens.colors.get(state).get(surface))) return null;
                return command.bounds;
            }
        }
        return null;
    }
};

test "a toggle switches by click and Space, its thumb springing across, and at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Breakfast = .{};
    var frame = try driver.frame(&app, Breakfast.declare, &.{});
    const off = Breakfast.thumb(frame, .outline, .idle) orelse return error.NoThumb;
    const track_height = drawing_tokens.control_heights.get(.small) - 4;
    try testing.expectEqual(track_height - 4, off.height);

    _ = try driver.click(&app, Breakfast.declare, Breakfast.id);
    try testing.expect(app.on);
    frame = try driver.frame(&app, Breakfast.declare, &.{});
    const travel = 2 * track_height - 8 - 4 - off.width;
    const partway = (Breakfast.thumbBounds(frame) orelse return error.NoThumb).x;
    try testing.expect(partway > off.x and partway < off.x + travel);
    for (0..40) |_| frame = try driver.frame(&app, Breakfast.declare, &.{});
    try testing.expectApproxEqAbs(off.x + travel, Breakfast.thumb(frame, .surface_raised, .hovered).?.x, 0.5);
    var accent_track: ?zui.Rect = null;
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and command.payload.rectangle.color.eql(drawing_tokens.colors.get(.hovered).get(.accent))) accent_track = command.bounds;
    }
    try testing.expectEqual(2 * track_height - 8, (accent_track orelse return error.NoTrack).width);

    _ = try driver.frame(&app, Breakfast.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.focus(&app, Breakfast.declare, Breakfast.id);
    frame = try driver.pressKeys(&app, Breakfast.declare, &.{.space});
    try testing.expect(!app.on);
    frame = try driver.frame(&app, Breakfast.declare, &.{});
    try testing.expectApproxEqAbs(off.x, Breakfast.thumb(frame, .outline, .hovered).?.x, 0.5);
}

test "a toggle's thumb springs back and its track and thumb colors fade when it is switched off, at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Breakfast = .{ .on = true };
    var frame = try driver.frame(&app, Breakfast.declare, &.{});
    const on_bounds = Breakfast.thumbBounds(frame) orelse return error.NoThumb;
    try testing.expectEqual(drawing_tokens.colors.get(.idle).get(.accent), Breakfast.trackColor(frame).?);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.click(&app, Breakfast.declare, Breakfast.id);
    try testing.expect(!app.on);
    frame = try driver.frame(&app, Breakfast.declare, &.{});
    const leaving = (Breakfast.thumbBounds(frame) orelse return error.NoThumb).x;
    try testing.expect(leaving < on_bounds.x);
    const state = fixture.ui.widgetState(Breakfast.id);
    const accent = drawing_tokens.colors.get(state).get(.accent);
    const muted = drawing_tokens.colors.get(state).get(.outline_muted);
    try testing.expect(!Breakfast.trackColor(frame).?.eql(accent) and !Breakfast.trackColor(frame).?.eql(muted));
    try testing.expectEqual(zui.NextFrame.next_display_frame, fixture.ui.nextFrame());
    for (0..60) |_| frame = try driver.frame(&app, Breakfast.declare, &.{});
    const off_x = Breakfast.thumbBounds(frame).?.x;
    try testing.expect(off_x < leaving);
    try testing.expectEqual(muted, Breakfast.trackColor(frame).?);
    try testing.expectEqual(drawing_tokens.colors.get(state).get(.outline), Breakfast.thumbColor(frame).?);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.frame(&app, Breakfast.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.click(&app, Breakfast.declare, Breakfast.id);
    try testing.expect(app.on);
    frame = try driver.click(&app, Breakfast.declare, Breakfast.id);
    try testing.expect(!app.on);
    try testing.expectEqual(muted, Breakfast.trackColor(frame).?);
    try testing.expectApproxEqAbs(off_x, Breakfast.thumbBounds(frame).?.x, 0.5);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a toggle lands at once under the motion style none" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Breakfast = .{};
    _ = try driver.frame(&app, Breakfast.declareWithoutMotion, &.{});
    _ = try driver.click(&app, Breakfast.declareWithoutMotion, Breakfast.id);
    try testing.expect(app.on);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    _ = try driver.click(&app, Breakfast.declareWithoutMotion, Breakfast.id);
    try testing.expect(!app.on);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a pressed toggle's thumb widens toward its travel, and the switch reports itself on or off" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Breakfast = .{};
    var frame = try driver.frame(&app, Breakfast.declareFlat, &.{});
    const resting = Breakfast.thumb(frame, .outline, .idle).?;
    const node = try nodeOf(frame, Breakfast.id);
    try testing.expectEqual(zui.SemanticRole.toggle, node.role);
    try testing.expectEqual(zui.SemanticChecked.unchecked, node.state.checked);
    const pointer = mouse(driver, try driver.pointOn(Breakfast.id, .{ 0.9, 0.5 }));
    frame = try driver.frame(&app, Breakfast.declareFlat, &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } } });
    for (0..30) |_| frame = try driver.frame(&app, Breakfast.declareFlat, &.{});
    const pressed = Breakfast.thumb(frame, .outline, .pressed).?;
    try testing.expectEqual(resting.x, pressed.x);
    try testing.expectEqual(resting.width + 4, pressed.width);
}

const Ringed = struct {
    const save: zui.Id = .of("save");
    const share: zui.Id = .of("share");
    const note: zui.Id = .of("note");

    note_bytes: [16]u8 = undefined,
    note_text: zui_widgets.EditableText = undefined,
    saves: u32 = 0,

    fn init(app: *Ringed) void {
        app.note_text = .init(&app.note_bytes, "");
    }

    fn declare(app: *Ringed, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(20), .child_gap = 20 } });
        if (widgets.button(ui, save, "Save", .{})) app.saves += 1;
        _ = widgets.button(ui, share, "Share", .{});
        _ = widgets.textField(ui, note, &app.note_text, .{ .label = "Note" });
        ui.close();
    }

    fn ringed(ui: *const Ui, frame: anytype, id: zui.Id) bool {
        const drawn = borderOf(frame, id) orelse return false;
        const part: zui_widgets.Part = if (id.hash == note.hash) .text_field else .button;
        const ring = widgets.style(ui, part, .focused).focus_ring.?;
        return drawn.color.eql(ring.color) and std.meta.eql(drawn.widths, ring.widths);
    }

    fn start(fixture: *Fixture(Ui), app: *Ringed) !void {
        try fixture.init();
        app.init();
        _ = try fixture.driver.frame(app, declare, &.{});
    }

    fn pointerAt(driver: anytype, id: zui.Id) !zui.Pointer {
        return .{ .id = .mouse, .kind = .mouse, .position = try driver.pointOn(id, .{ 0.5, 0.5 }), .at = driver.now };
    }
};

test "the ring shows after Tab, a gamepad's move and an accessibility action, and not after a click" {
    var fixture: Fixture(Ui) = .{};
    var app: Ringed = .{};
    try Ringed.start(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    var frame = try driver.pressKeys(&app, Ringed.declare, &.{.tab});
    try testing.expect(fixture.ui.focused(Ringed.save));
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.save));
    try testing.expectEqual(zui.WidgetState.focused, fixture.ui.widgetState(Ringed.save));

    frame = try driver.click(&app, Ringed.declare, Ringed.share);
    try testing.expect(fixture.ui.focused(Ringed.share));
    try testing.expect(!fixture.ui.focusVisible());
    try testing.expect(!Ringed.ringed(&fixture.ui, frame, Ringed.share));

    frame = try driver.pressDirection(&app, Ringed.declare, .down);
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.share));

    _ = try driver.click(&app, Ringed.declare, Ringed.share);
    frame = try driver.action(&app, Ringed.declare, Ringed.save, .focus);
    try testing.expect(fixture.ui.focused(Ringed.save));
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.save));
}

test "Space on a clicked button shows its ring, and Ctrl+S does not" {
    var fixture: Fixture(Ui) = .{};
    var app: Ringed = .{};
    try Ringed.start(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&app, Ringed.declare, Ringed.save);
    try testing.expectEqual(1, app.saves);
    driver.modifiers = .{ .control = true };
    var frame = try driver.pressKeys(&app, Ringed.declare, &.{.s});
    try testing.expect(!Ringed.ringed(&fixture.ui, frame, Ringed.save));
    frame = try driver.pressKeys(&app, Ringed.declare, &.{.control});
    try testing.expect(!Ringed.ringed(&fixture.ui, frame, Ringed.save));
    driver.modifiers = .{};
    frame = try driver.pressKeys(&app, Ringed.declare, &.{.shift});
    try testing.expect(!Ringed.ringed(&fixture.ui, frame, Ringed.save));

    frame = try driver.pressKeys(&app, Ringed.declare, &.{.space});
    try testing.expectEqual(2, app.saves);
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.save));
}

test "a click's release hides the ring, its press does not, and a press Escape cancels keeps it" {
    var fixture: Fixture(Ui) = .{};
    var app: Ringed = .{};
    try Ringed.start(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.pressKeys(&app, Ringed.declare, &.{.tab});
    const on_save = try Ringed.pointerAt(driver, Ringed.save);
    var frame = try driver.frame(&app, Ringed.declare, &.{ .{ .pointer_move = .{ .pointer = on_save } }, .{ .pointer_down = .{ .pointer = on_save } } });
    try testing.expect(fixture.ui.pressed(Ringed.save));
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.save));

    frame = try driver.pressKeys(&app, Ringed.declare, &.{.escape});
    try testing.expect(!fixture.ui.pressed(Ringed.save));
    frame = try driver.frame(&app, Ringed.declare, &.{.{ .pointer_up = .{ .pointer = on_save } }});
    try testing.expectEqual(0, app.saves);
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.save));

    frame = try driver.click(&app, Ringed.declare, Ringed.save);
    try testing.expectEqual(1, app.saves);
    try testing.expect(fixture.ui.focused(Ringed.save));
    try testing.expect(!Ringed.ringed(&fixture.ui, frame, Ringed.save));
}

test "a focused button draws the focus ring alike a table row and a code view, in the focus color and the ring width" {
    var fixture: Fixture(Ui) = .{};
    var app: Ringed = .{};
    try Ringed.start(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    var frame = try driver.tabTo(&app, Ringed.declare, Ringed.save);
    const ring = borderOf(frame, Ringed.save) orelse return error.NoRing;
    try testing.expectEqual(tokens.colors.get(.focused).get(.focus), ring.color);
    try testing.expectEqual(zui.Edges.all(tokens.focus_ring_width), ring.widths);
    const button = frame.rectOf(Ringed.save).?;
    for (frame.commands()) |command| {
        if (command.id == Ringed.save.hash and command.payload == .border) {
            try testing.expectApproxEqAbs(button.x - 4, command.bounds.x, 0.5);
            try testing.expectApproxEqAbs(button.y - 4, command.bounds.y, 0.5);
            try testing.expectApproxEqAbs(button.width + 8, command.bounds.width, 0.5);
            try testing.expectApproxEqAbs(button.height + 8, command.bounds.height, 0.5);
        }
    }

    frame = try driver.click(&app, Ringed.declare, Ringed.share);
    try testing.expect(borderOf(frame, Ringed.share) == null);
}

test "a focused control keeps its ring while hovered, the hover's fill drawn with it" {
    var fixture: Fixture(Ui) = .{};
    var app: Ringed = .{};
    try Ringed.start(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.pressKeys(&app, Ringed.declare, &.{.tab});
    const frame = try driver.hover(&app, Ringed.declare, Ringed.save);
    try testing.expectEqual(zui.WidgetState.hovered, fixture.ui.widgetState(Ringed.save));
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.save));
    try testing.expectEqual(widgets.style(&fixture.ui, .button, .hovered).background.?, rectangleOf(frame, Ringed.save).?.color);

    const wheel = try driver.frame(&app, Ringed.declare, &.{.{ .wheel = .{ .position = try driver.pointOn(Ringed.save, .{ 0.5, 0.5 }), .delta = .{ 0, 40 }, .at = driver.now } }});
    try testing.expect(Ringed.ringed(&fixture.ui, wheel, Ringed.save));
}

test "a text field shows its ring however it was focused, a click too" {
    var fixture: Fixture(Ui) = .{};
    var app: Ringed = .{};
    try Ringed.start(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&app, Ringed.declare, Ringed.note);
    const frame = try driver.frame(&app, Ringed.declare, &.{.{ .pointer_leave = .mouse }});
    try testing.expect(fixture.ui.focused(Ringed.note));
    try testing.expect(!fixture.ui.focusVisible());
    try testing.expect(Ringed.ringed(&fixture.ui, frame, Ringed.note));
    try testing.expectEqual(zui.WidgetState.idle, fixture.ui.widgetState(Ringed.note));
}

const page_room = 16;

fn auditGlance(comptime Component: type, permutation: zui_design.Permutation, preview: anytype) !void {
    var resolved: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(zui_design.default, permutation.axes.preferences(zui_design.default.factors, .{}), &resolved);
    const skinned: Widgets = .{ .skin = .{ .tokens = &resolved } };
    var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
    for (permutation.axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };

    const Shown = struct {
        widgets: Widgets,
        preview: @TypeOf(preview),

        fn declare(shown: *@This(), ui: *Ui) void {
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(16) },
                .decoration = .{ .background = shown.widgets.skin.tokens.colors.get(.idle).get(.surface) },
            });
            Component.declare(shown.widgets, ui, shown.preview);
            ui.close();
        }
    };
    var shown: Shown = .{ .widgets = skinned, .preview = preview };
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.driver.frame(&shown, Shown.declare, &events);
    _ = try fixture.driver.frame(&shown, Shown.declare, &.{});
    const frame = try fixture.driver.pressKeys(&shown, Shown.declare, &.{.tab});
    const options: zui_design.AuditOptions = .fromTokens(&resolved, permutation.axes.contrast);
    var room: [page_room]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    for (findings.slice()) |finding| std.debug.print("{s} {d} {any}: element {?d} {any}\n", .{ @typeName(Component), permutation.preview, permutation.axes, finding.element, finding.measured });
    try testing.expectEqual(0, findings.slice().len + findings.dropped);
}

test "every input's glance permutations audit clean" {
    inline for (zui_widgets.previews.inputs) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            try auditGlance(Component, permutation, Glance.preview(permutation));
        }
    }
}

test "every input audits clean in every scheme and density" {
    inline for (zui_widgets.previews.inputs) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (std.enums.values(zui_design.Scheme)) |scheme| {
            for (std.enums.values(zui.design.Density)) |density| {
                for (0..Glance.preview_count) |preview| {
                    const permutation: zui_design.Permutation = .{
                        .axes = .{ .theme = if (scheme == .light or scheme == .light_high_contrast) .light else .dark, .contrast = scheme.environmentContrast(), .spacing = density },
                        .preview = @intCast(preview),
                    };
                    try auditGlance(Component, permutation, Glance.preview(permutation));
                }
            }
        }
    }
}

pub fn EveryInput(comptime SkinnedWidgets: type) type {
    return struct {
        const Self = @This();
        const Choice = enum { one, two, three };
        pub const ids = struct {
            pub const stepper: zui.Id = .of("input.stepper");
        };

        widgets: SkinnedWidgets,
        stacked: Choice = .one,
        row: Choice = .two,
        segment: Choice = .one,
        count: i32 = 2,
        empty_bytes: [16]u8 = undefined,
        empty: zui_widgets.EditableText = undefined,
        typed_bytes: [16]u8 = undefined,
        typed: zui_widgets.EditableText = undefined,
        chosen: bool = true,
        unchosen: bool = false,
        on: bool = true,
        off: bool = false,

        pub fn init(form: *Self, skinned: SkinnedWidgets) void {
            form.* = .{ .widgets = skinned };
            form.empty = .init(&form.empty_bytes, "");
            form.typed = .init(&form.typed_bytes, "query");
        }

        pub fn declare(form: *Self, ui: anytype) void {
            const used = form.widgets;
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(360) }, .padding = .all(10), .child_gap = 10 } });
            _ = used.radioGroup(ui, .of("input.stacked"), &form.stacked, .{});
            _ = used.radioGroup(ui, .of("input.row"), &form.row, .{ .direction = .left_to_right });
            _ = used.segmented(ui, .of("input.segmented"), &form.segment, .{});
            _ = used.numberStepper(ui, ids.stepper, &form.count, .{ .unit = "nights" });
            _ = used.searchField(ui, .of("input.empty_search"), &form.empty, .{ .shortcut = "Ctrl K" });
            _ = used.searchField(ui, .of("input.typed_search"), &form.typed, .{});
            inline for (comptime std.enums.values(zui_widgets.IconButtonVariant)) |variant| {
                _ = used.iconButton(ui, .of("input.icon." ++ @tagName(variant)), .close, .{ .label = @tagName(variant), .variant = variant });
            }
            _ = used.link(ui, .of("input.link"), "link", "https://example.com");
            _ = used.chip(ui, .of("input.chosen_chip"), "chosen", .{ .selected = &form.chosen, .leading_icon = .info });
            _ = used.chip(ui, .of("input.closable_chip"), "closable", .{ .selected = &form.unchosen, .closable = true });
            _ = used.toggle(ui, .of("input.on"), "on", &form.on, .{});
            _ = used.toggle(ui, .of("input.off"), "off", &form.off, .{});
            ui.close();
        }
    };
}

fn isSliderTick(command: Ui.RenderCommand) bool {
    if (command.payload != .rectangle or command.bounds.width != 4 or command.bounds.height != 4) return false;
    const fill = command.payload.rectangle.color;
    return fill.eql(color(.on_accent)) or fill.eql(color(.outline));
}

const ScrolledSteps = struct {
    const list: zui.Id = .of("steps.list");
    const slider: zui.Id = .of("steps.slider");
    level: f32 = 0.5,

    fn declare(app: *ScrolledSteps, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(40) } });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(300), .height = .fixed(40) } } });
        ui.open(.{ .id = list, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300), .height = .fixed(100) } } });
        _ = widgets.slider(ui, slider, &app.level, .{ .step = 0.25, .ticks = true });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(300), .height = .fixed(1000) } } });
        ui.close();
        ui.close();
    }

    /// Counts the ticks that show, failing on one that shows outside `area`.
    fn ticksShownInside(frame: *const Ui.Frame, area: zui.Rect) !usize {
        var clips: [16]zui.Rect = undefined;
        var depth: usize = 0;
        var shown_ticks: usize = 0;
        for (frame.commands()) |command| switch (command.payload) {
            .clip_begin => |clip| {
                clips[depth] = if (depth == 0) clip else clips[depth - 1].intersect(clip);
                depth += 1;
            },
            .clip_end => depth -= 1,
            .rectangle => if (isSliderTick(command)) {
                const shown = if (depth == 0) command.bounds else command.bounds.intersect(clips[depth - 1]);
                if (shown.isEmpty()) continue;
                shown_ticks += 1;
                try testing.expect(shown.y >= area.y - 0.5 and shown.y + shown.height <= area.y + area.height + 0.5);
            },
            else => {},
        };
        return shown_ticks;
    }
};

test "a slider's ticks scroll out of sight with the slider, never over what is above its list" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: ScrolledSteps = .{};
    _ = try fixture.driver.frame(&app, ScrolledSteps.declare, &.{});
    var frame = try fixture.driver.frame(&app, ScrolledSteps.declare, &.{});
    const list = frame.rectOf(ScrolledSteps.list).?;
    try testing.expectEqual(4, try ScrolledSteps.ticksShownInside(frame, list));

    for ([_]f32{ 20, 60 }) |scrolled| {
        fixture.ui.setScrollOffset(ScrolledSteps.list, .{ 0, scrolled });
        _ = try fixture.driver.frame(&app, ScrolledSteps.declare, &.{});
        frame = try fixture.driver.frame(&app, ScrolledSteps.declare, &.{});
        try testing.expectEqual(scrolled, fixture.ui.scrollOffset(ScrolledSteps.list)[1]);
        _ = try ScrolledSteps.ticksShownInside(frame, list);
    }
    try testing.expectEqual(0, try ScrolledSteps.ticksShownInside(frame, list));
}

const ResizedSteps = struct {
    const id: zui.Id = .of("resized.steps");
    level: f32 = 0.5,
    width: f32 = 0,

    fn declare(app: *ResizedSteps, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(app.width) } } });
        _ = widgets.slider(ui, id, &app.level, .{ .step = 0.25, .ticks = true });
        ui.close();
    }
};

test "a slider's ticks are centered on their values in the first frame and in the frame its width changes, in both directions" {
    for (std.enums.values(zui.ReadingDirection)) |direction| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: ResizedSteps = .{};
        const turned: zui.Event = .{ .environment = .{ .direction = direction } };
        for ([_]f32{ 300, 200, 417, 417 }) |width| {
            app.width = width;
            const frame = try fixture.driver.frame(&app, ResizedSteps.declare, &.{turned});
            const slider = frame.rectOf(ResizedSteps.id).?;
            try testing.expectEqual(width, slider.width);
            const thumb = frame.rectOf(ResizedSteps.id.child("thumb")).?;
            for ([_]usize{ 0, 1, 3, 4 }) |index| {
                const tick = frame.rectOf(ResizedSteps.id.indexedChild("tick", index)).?;
                const along = thumb.width / 2 + @as(f32, @floatFromInt(index)) / 4 * (slider.width - thumb.width);
                const center = if (direction == .right_to_left) slider.x + slider.width - along else slider.x + along;
                try testing.expectApproxEqAbs(center, tick.x + tick.width / 2, 0.5);
                try testing.expectApproxEqAbs(slider.y + slider.height / 2, tick.y + tick.height / 2, 0.5);
            }
            try testing.expectEqual(null, frame.rectOf(ResizedSteps.id.indexedChild("tick", 2)));
        }
    }
}

const ShapedUi = zui.Context(.{ .limits = limits, .Text = Text, .corner_shapes = .initFull() });
const ShapedWidgets = zui_widgets.Widgets(ShapedUi, zui_widgets.DesignSkin(ShapedUi));

fn shapedTokens(corner_shape: zui.CornerShape) zui.design.Tokens(ShapedUi, void) {
    var design = zui_design.default;
    design.factors.corner_shape = corner_shape;
    var resolved: zui.design.Tokens(ShapedUi, void) = .{};
    _ = zui_design.resolve(design, .{ .theme = .dark }, &resolved);
    return resolved;
}

const ShapedSteps = struct {
    widgets: ShapedWidgets,
    level: u8 = 4,

    fn declare(app: *ShapedSteps, ui: *ShapedUi) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(400) }, .padding = .all(40) } });
        _ = app.widgets.slider(ui, .of("steps"), &app.level, .{ .max = 8, .step = 1, .ticks = true });
        ui.close();
    }
};

test "a slider's ticks take the indicator's full corners, drawn round whether the shape is continuous or round" {
    for ([_]zui.CornerShape{ .continuous, .round }) |corner_shape| {
        const shaped_tokens = shapedTokens(corner_shape);
        var fixture: Fixture(ShapedUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: ShapedSteps = .{ .widgets = .{ .skin = .{ .tokens = &shaped_tokens } } };
        _ = try fixture.driver.frame(&app, ShapedSteps.declare, &.{});
        const frame = try fixture.driver.frame(&app, ShapedSteps.declare, &.{});
        const tick_colors = shaped_tokens.colors.get(.idle);
        var ticks: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload != .rectangle or command.bounds.width != 4 or command.bounds.height != 4) continue;
            const fill = command.payload.rectangle.color;
            if (!fill.eql(tick_colors.get(.on_accent)) and !fill.eql(tick_colors.get(.outline))) continue;
            ticks += 1;
            try testing.expectEqual(zui.CornerShape.round, command.payload.rectangle.corner_shape);
            try testing.expectEqual(zui.CornerRadius.all(@min(shaped_tokens.corner_radii.get(.indicator).top_left, 2)), command.payload.rectangle.corner_radius);
        }
        try testing.expectEqual(8, ticks);
    }
}

test "a slider's filled and empty tracks meet at the thumb's center, behind it, at every value" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Volume = .{};
    for (0..9) |level| {
        app.level = @intCast(level);
        const frame = try fixture.driver.frame(&app, Volume.declare, &.{});
        const thumb = frame.rectOf(Volume.id.child("thumb")).?;
        const filled = frame.rectOf(Volume.id.child("filled")).?;
        const empty = for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.payload.rectangle.color.eql(color(.outline_muted)) and command.bounds.height == 4) break command.bounds;
        } else return error.NoEmptyTrack;
        const center = thumb.x + thumb.width / 2;
        try testing.expectApproxEqAbs(center, filled.x + filled.width, 0.5);
        try testing.expectApproxEqAbs(center, empty.x, 0.5);
        try testing.expect(filled.x + filled.width > thumb.x and empty.x < thumb.x + thumb.width);
    }
}

const Windowed = struct {
    const id: zui.Id = .of("windowed");
    const labels = [_][]const u8{ "Hourly", "Daily", "Weekly", "Monthly", "Yearly" };
    choice: usize = 2,
    changes: usize = 0,
    alignment: zui.Alignment2 = .{ .x = .center, .y = .center },
    treatment: zui_widgets.ColumnTreatment = .fade,

    fn declare(app: *Windowed, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = app.alignment } });
        defer ui.close();
        if (widgets.dropdown(ui, id, &app.choice, &labels, .{ .label = "Repeat", .style = .window, .treatment = app.treatment })) app.changes += 1;
    }

    fn column() zui.Id {
        return id.child("column");
    }

    fn row(index: usize) zui.Id {
        return column().indexedChild("option", index);
    }

    fn middleOf(rect: zui.Rect) f32 {
        return rect.y + rect.height / 2;
    }

    /// How far the middle of `index`'s row lies from the field's middle.
    fn rowOffset(frame: *const Ui.Frame, index: usize) !f32 {
        const field = frame.rectOf(id) orelse return error.NoField;
        const shown = frame.rectOf(row(index)) orelse return error.NoRow;
        return middleOf(shown) - middleOf(field);
    }

    fn opened(fixture: *Fixture(Ui), app: *Windowed) !*const Ui.Frame {
        _ = try fixture.driver.frame(app, declare, &.{});
        _ = try fixture.driver.frame(app, declare, &.{});
        _ = try fixture.driver.click(app, declare, id);
        return fixture.driver.frame(app, declare, &.{});
    }

    fn slowDrag(fixture: *Fixture(Ui), app: *Windowed, distance: f32) !*const Ui.Frame {
        return slowDragOn(fixture, app, declare, column(), distance);
    }

    fn settled(fixture: *Fixture(Ui), app: *Windowed) !*const Ui.Frame {
        for (0..90) |_| _ = try fixture.driver.frame(app, declare, &.{});
        return fixture.driver.frame(app, declare, &.{});
    }
};

/// Pressed on `target`'s middle, moved `distance` down over a sixth of a
/// second and held still before the release, so it does not coast.
fn slowDragOn(fixture: *Fixture(Ui), app: anytype, comptime declare: anytype, target: zui.Id, distance: f32) !*const Ui.Frame {
    const driver = &fixture.driver;
    const start = try driver.pointOn(target, .{ 0.5, 0.5 });
    const pressed: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = start, .at = driver.now, .buttons = .of(&.{.primary}) };
    _ = try driver.frame(app, declare, &.{ .{ .pointer_move = .{ .pointer = mouse(driver, start) } }, .{ .pointer_down = .{ .pointer = pressed } } });
    const steps = 10;
    for (1..steps + 1) |step| {
        var moved = pressed;
        moved.position[1] = start[1] + distance * @as(f32, @floatFromInt(step)) / steps;
        moved.at = driver.now;
        _ = try driver.frame(app, declare, &.{.{ .pointer_move = .{ .pointer = moved } }});
    }
    for (0..12) |_| _ = try driver.frame(app, declare, &.{});
    const end: [2]f32 = .{ start[0], start[1] + distance };
    return driver.frame(app, declare, &.{.{ .pointer_up = .{ .pointer = mouse(driver, end) } }});
}

test "a window dropdown opens with its selected option over the field, as wide as the field, and the rows around it in view" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{};
    const frame = try Windowed.opened(&fixture, &app);
    const field = frame.rectOf(Windowed.id).?;
    const window = frame.rectOf(Windowed.column()).?;
    const row_height = frame.rectOf(Windowed.row(2)).?.height;
    try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 2), 0.01);
    try testing.expectApproxEqAbs(-row_height, try Windowed.rowOffset(frame, 1), 0.01);
    try testing.expectApproxEqAbs(row_height, try Windowed.rowOffset(frame, 3), 0.01);
    try testing.expectApproxEqAbs(field.x, window.x, 0.01);
    try testing.expectApproxEqAbs(field.width, window.width, 0.01);
    try testing.expectApproxEqAbs(5 * row_height, window.height, 0.01);
    try testing.expect(frame.rectOf(Windowed.id.indexedChild("option", 0)) == null);
    try testing.expectEqual(0, app.changes);
}

test "a window dropdown's arrow keys slide the column to rest on the next option, and Enter chooses it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{};
    _ = try Windowed.opened(&fixture, &app);
    var frame = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.down});
    const sliding = try Windowed.rowOffset(frame, 3);
    try testing.expect(sliding > 0.5);
    frame = try Windowed.settled(&fixture, &app);
    try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 3), 0.01);
    try testing.expectEqual(2, app.choice);

    _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{ .down, .up, .end });
    frame = try Windowed.settled(&fixture, &app);
    try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 4), 0.01);
    _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.enter});
    frame = try fixture.driver.frame(&app, Windowed.declare, &.{});
    try testing.expectEqual(4, app.choice);
    try testing.expectEqual(1, app.changes);
    try testing.expect(frame.rectOf(Windowed.column()) == null);
    try testing.expect(fixture.ui.focused(Windowed.id));
}

test "a window dropdown's column follows the wheel a row a notch and comes to rest on an option" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{};
    var frame = try Windowed.opened(&fixture, &app);
    const row_height = frame.rectOf(Windowed.row(2)).?.height;
    const over = try fixture.driver.pointOn(Windowed.column(), .{ 0.5, 0.5 });
    _ = try fixture.driver.frame(&app, Windowed.declare, &.{.{ .wheel = .{ .position = over, .delta = .{ 0, -row_height * 1.2 }, .at = fixture.driver.now } }});
    frame = try Windowed.settled(&fixture, &app);
    try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 1), 0.01);
    _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.enter});
    try testing.expectEqual(1, app.choice);
}

test "a window dropdown's column follows a drag, rests on the option nearest where it was let go, and a click on a row chooses it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{};
    var frame = try Windowed.opened(&fixture, &app);
    const row_height = frame.rectOf(Windowed.row(2)).?.height;
    frame = try Windowed.slowDrag(&fixture, &app, -1.3 * row_height);
    try testing.expectEqual(2, app.choice);
    frame = try Windowed.settled(&fixture, &app);
    try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 3), 0.01);
    try testing.expect(frame.rectOf(Windowed.column()) != null);

    _ = try fixture.driver.click(&app, Windowed.declare, Windowed.row(1));
    frame = try fixture.driver.frame(&app, Windowed.declare, &.{});
    try testing.expectEqual(1, app.choice);
    try testing.expectEqual(1, app.changes);
    try testing.expect(frame.rectOf(Windowed.column()) == null);
}

test "Escape closes a window dropdown and keeps its choice" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{};
    _ = try Windowed.opened(&fixture, &app);
    _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{ .down, .escape });
    const frame = try fixture.driver.frame(&app, Windowed.declare, &.{});
    try testing.expectEqual(2, app.choice);
    try testing.expectEqual(0, app.changes);
    try testing.expect(frame.rectOf(Windowed.column()) == null);
    try testing.expect(fixture.ui.focused(Windowed.id));
}

test "a window dropdown at the top or bottom edge opens as a list, and at the left or right edge as a window over its field" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    for ([_]zui.Alignment{ .start, .end }) |vertical| {
        var app: Windowed = .{ .alignment = .{ .x = .center, .y = vertical } };
        const frame = try Windowed.opened(&fixture, &app);
        try testing.expect(frame.rectOf(Windowed.column()) == null);
        try testing.expect(frame.rectOf(Windowed.id.indexedChild("option", 2)) != null);
        _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.escape});
    }
    for ([_]zui.Alignment{ .start, .end }) |horizontal| {
        var app: Windowed = .{ .alignment = .{ .x = horizontal, .y = .center } };
        const frame = try Windowed.opened(&fixture, &app);
        const field = frame.rectOf(Windowed.id).?;
        const window = frame.rectOf(Windowed.column()).?;
        try testing.expectApproxEqAbs(field.x, window.x, 0.01);
        try testing.expectApproxEqAbs(field.width, window.width, 0.01);
        try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 2), 0.01);
        _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.escape});
    }
}

test "a window dropdown with room for one row either side of its field shows three" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{};
    var frame = try Windowed.opened(&fixture, &app);
    const row_height = frame.rectOf(Windowed.row(2)).?.height;
    _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.escape});
    fixture.driver.viewport[1] = 3.5 * row_height;
    frame = try Windowed.opened(&fixture, &app);
    try testing.expectApproxEqAbs(3 * row_height, frame.rectOf(Windowed.column()).?.height, 0.01);
}

test "under reduced motion a window dropdown's column moves at once" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    inline for (comptime std.enums.values(zui_widgets.ColumnTreatment)) |treatment| {
        var app: Windowed = .{ .treatment = treatment };
        _ = try fixture.driver.frame(&app, Windowed.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
        _ = try Windowed.opened(&fixture, &app);
        var frame = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.down});
        try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 3), 0.01);
        const over = try fixture.driver.pointOn(Windowed.column(), .{ 0.5, 0.5 });
        const row_height = frame.rectOf(Windowed.row(3)).?.height;
        _ = try fixture.driver.frame(&app, Windowed.declare, &.{.{ .wheel = .{ .position = over, .delta = .{ 0, row_height * 0.8 }, .at = fixture.driver.now } }});
        frame = try fixture.driver.frame(&app, Windowed.declare, &.{});
        try testing.expectApproxEqAbs(0, try Windowed.rowOffset(frame, 4), 0.01);
        _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.escape});
    }
}

/// The share of the window's surface laid over `index`'s row, which fades
/// it; 0 where none is.
fn veilOver(frame: *const Ui.Frame, index: usize) !f32 {
    const row = frame.rectOf(Windowed.row(index)) orelse return error.NoRow;
    var share: f32 = 0;
    for (frame.commands()) |command| {
        if (command.payload != .rectangle or !std.meta.eql(command.bounds, row)) continue;
        share = @as(f32, @floatFromInt(command.payload.rectangle.color.a)) / 255;
    }
    return share;
}

test "each treatment of a sliding column fades its rows by their distance from the middle" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const Expected = struct { zui_widgets.ColumnTreatment, f32, f32 };
    for ([_]Expected{ .{ .fade, 1.0 / 3.0, 2.0 / 3.0 }, .{ .drum, 1 - @cos(std.math.pi / 6.0), 0.5 }, .{ .band, 0, 0.5 } }) |expected| {
        var app: Windowed = .{ .treatment = expected[0] };
        const frame = try Windowed.opened(&fixture, &app);
        errdefer std.debug.print("{t}\n", .{expected[0]});
        try testing.expectApproxEqAbs(expected[1], try veilOver(frame, 1), 0.01);
        try testing.expectApproxEqAbs(expected[1], try veilOver(frame, 3), 0.01);
        try testing.expectApproxEqAbs(expected[2], try veilOver(frame, 0), 0.01);
        try testing.expectApproxEqAbs(expected[2], try veilOver(frame, 4), 0.01);
        _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.escape});
    }
}

test "a drum's sliding column swings past the option it comes to rest on" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Windowed = .{ .treatment = .drum };
    _ = try Windowed.opened(&fixture, &app);
    _ = try fixture.driver.pressKeys(&app, Windowed.declare, &.{.down});
    var passed = false;
    for (0..60) |_| {
        const frame = try fixture.driver.frame(&app, Windowed.declare, &.{});
        if (try Windowed.rowOffset(frame, 3) < -0.5) passed = true;
    }
    try testing.expect(passed);
}

/// A sliding column on its own, which stays in view when it chooses.
const Column = struct {
    const id: zui.Id = .of("column");
    index: usize = 2,
    choices: usize = 0,
    treatment: zui_widgets.ColumnTreatment = .fade,

    fn declare(app: *Column, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = .{ .x = .center, .y = .center } } });
        defer ui.close();
        if (widgets.slidingColumn(ui, id, &app.index, &Windowed.labels, .{ .label = "Repeat", .treatment = app.treatment }) == .chosen) app.choices += 1;
    }

    fn row(index: usize) zui.Id {
        return id.indexedChild("option", index);
    }

    /// How far the middle of `index`'s row lies from the column's middle.
    fn rowOffset(frame: *const Ui.Frame, index: usize) !f32 {
        const column = frame.rectOf(id) orelse return error.NoColumn;
        const shown = frame.rectOf(row(index)) orelse return error.NoRow;
        return Windowed.middleOf(shown) - Windowed.middleOf(column);
    }

    fn rowHeight(frame: *const Ui.Frame) !f32 {
        return (frame.rectOf(row(2)) orelse return error.NoRow).height;
    }

    /// Declared twice, so the wheel finds it, and focused by a click on its
    /// middle row, which chooses the option already there.
    fn focused(fixture: *Fixture(Ui), app: *Column) !*const Ui.Frame {
        _ = try fixture.driver.frame(app, declare, &.{});
        _ = try fixture.driver.frame(app, declare, &.{});
        _ = try fixture.driver.click(app, declare, row(2));
        return fixture.driver.frame(app, declare, &.{});
    }

    fn wheel(fixture: *Fixture(Ui), app: *Column, rows: f32) !*const Ui.Frame {
        const row_height = (fixture.ui.rectOf(row(2)) orelse return error.NoRow).height;
        const over = try fixture.driver.pointOn(id, .{ 0.5, 0.5 });
        return fixture.driver.frame(app, declare, &.{.{ .wheel = .{ .position = over, .delta = .{ 0, rows * row_height }, .at = fixture.driver.now } }});
    }
};

/// The time the column's motion takes to move from one option to another.
const column_seconds = tokens.motion.reorder.settlingSeconds();

/// Expects `index`'s row partway to the column's middle halfway through the
/// motion, and on it once the motion's time is up.
fn expectSlidesOver(fixture: *Fixture(Ui), app: *Column, index: usize, from: f32) !void {
    const waitFor = zui_testing.frame_queries.waitFor;
    var frame = try waitFor(&fixture.driver, app, Column.declare, column_seconds / 2);
    const partway = try Column.rowOffset(frame, index);
    errdefer std.debug.print("partway {d} of {d}\n", .{ partway, from });
    try testing.expect(@abs(partway) > 0.5 and @abs(partway) < @abs(from) - 0.5);
    try testing.expect(std.math.sign(partway) == std.math.sign(from));
    frame = try waitFor(&fixture.driver, app, Column.declare, column_seconds / 2 + 1.0 / 30.0);
    try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, index), 0.01);
}

test "a sliding column moves to a clicked row, a key's option and a wheel notch's over the motion of a list item" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Column = .{};
    var frame = try Column.focused(&fixture, &app);
    const row_height = try Column.rowHeight(frame);
    try testing.expectEqual(1, app.choices);

    _ = try fixture.driver.click(&app, Column.declare, Column.row(3));
    try testing.expectEqual(3, app.index);
    try testing.expectEqual(2, app.choices);
    try expectSlidesOver(&fixture, &app, 3, row_height);

    _ = try fixture.driver.pressKeys(&app, Column.declare, &.{.up});
    try testing.expectEqual(2, app.index);
    try expectSlidesOver(&fixture, &app, 2, -row_height);

    frame = try Column.wheel(&fixture, &app, 0.8);
    try testing.expectEqual(3, app.index);
    try expectSlidesOver(&fixture, &app, 3, row_height);
}

test "a wheel notch moves a sliding column one option however far it travels, and never leaves it between options" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Column = .{};
    _ = try Column.focused(&fixture, &app);
    var frame = try Column.wheel(&fixture, &app, 2.6);
    try testing.expectEqual(3, app.index);
    for (0..90) |_| frame = try fixture.driver.frame(&app, Column.declare, &.{});
    try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 3), 0.01);

    frame = try Column.wheel(&fixture, &app, -0.3);
    for (0..90) |_| frame = try fixture.driver.frame(&app, Column.declare, &.{});
    try testing.expectEqual(3, app.index);
    try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 3), 0.01);
    frame = try Column.wheel(&fixture, &app, -0.3);
    try testing.expectEqual(2, app.index);
    for (0..90) |_| frame = try fixture.driver.frame(&app, Column.declare, &.{});
    try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 2), 0.01);
    try testing.expectEqual(1, app.choices);
}

test "a sliding column let go between options eases to the nearest over the motion of a list item" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Column = .{};
    var frame = try Column.focused(&fixture, &app);
    const row_height = try Column.rowHeight(frame);
    _ = try slowDragOn(&fixture, &app, Column.declare, Column.id, -1.3 * row_height);
    frame = try fixture.driver.frame(&app, Column.declare, &.{});
    try testing.expectEqual(3, app.index);
    const let_go = try Column.rowOffset(frame, 3);
    try testing.expect(let_go < -0.5 and let_go > -0.5 * row_height);
    try expectSlidesOver(&fixture, &app, 3, let_go);
    try testing.expectEqual(1, app.choices);
}

test "under reduced motion a sliding column lands at once on a clicked row, a key's option, a wheel notch's and where a drag lets it go" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    inline for (comptime std.enums.values(zui_widgets.ColumnTreatment)) |treatment| {
        errdefer std.debug.print("{t}\n", .{treatment});
        var app: Column = .{ .treatment = treatment };
        _ = try fixture.driver.frame(&app, Column.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
        var frame = try Column.focused(&fixture, &app);
        const row_height = try Column.rowHeight(frame);
        frame = try fixture.driver.click(&app, Column.declare, Column.row(3));
        try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 3), 0.01);
        frame = try fixture.driver.pressKeys(&app, Column.declare, &.{.up});
        try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 2), 0.01);
        frame = try Column.wheel(&fixture, &app, 0.8);
        try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 3), 0.01);
        _ = try slowDragOn(&fixture, &app, Column.declare, Column.id, 0.7 * row_height);
        frame = try fixture.driver.frame(&app, Column.declare, &.{});
        try testing.expectEqual(2, app.index);
        try testing.expectApproxEqAbs(0, try Column.rowOffset(frame, 2), 0.01);
    }
}

test "a window dropdown's and a sliding column's treatment is the drum unless one is chosen" {
    try testing.expectEqual(.drum, (Widgets.DropdownOptions{}).treatment);
    try testing.expectEqual(.drum, (Widgets.SlidingColumnOptions{}).treatment);
    try testing.expectEqual(.drum, (Widgets.DropdownEnumOptions(Seat){}).treatment);
}

fn preferencesIn(scheme: zui_design.Scheme) zui_design.Preferences {
    return .{ .theme = scheme.side(), .contrast = if (scheme.environmentContrast() == .high) 1 else 0 };
}

const SchemedWindow = struct {
    widgets: Widgets,
    choice: usize = 2,

    fn declare(app: *SchemedWindow, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = .{ .x = .center, .y = .center } } });
        defer ui.close();
        _ = app.widgets.dropdown(ui, Windowed.id, &app.choice, &Windowed.labels, .{ .label = "Repeat", .style = .window, .treatment = .drum });
    }
};

test "a window dropdown's veils are its popup's surface over square corners, in every scheme" {
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        errdefer std.debug.print("{t}\n", .{scheme});
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var resolved: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, preferencesIn(scheme), &resolved);
        var app: SchemedWindow = .{ .widgets = .{ .skin = .{ .tokens = &resolved } } };
        _ = try fixture.driver.frame(&app, SchemedWindow.declare, &.{});
        _ = try fixture.driver.frame(&app, SchemedWindow.declare, &.{});
        _ = try fixture.driver.click(&app, SchemedWindow.declare, Windowed.id);
        const frame = try fixture.driver.frame(&app, SchemedWindow.declare, &.{});
        const popup = rectangleOf(frame, Windowed.id.child("popup")).?;
        var veils: usize = 0;
        for ([_]usize{ 0, 1, 3, 4 }) |index| {
            const row = frame.rectOf(Windowed.row(index)).?;
            for (frame.commands()) |command| {
                if (command.payload != .rectangle or !std.meta.eql(command.bounds, row)) continue;
                const veil = command.payload.rectangle;
                try testing.expectEqual(popup.color.r, veil.color.r);
                try testing.expectEqual(popup.color.g, veil.color.g);
                try testing.expectEqual(popup.color.b, veil.color.b);
                try testing.expectEqual(zui.CornerRadius.zero, veil.corner_radius);
                veils += 1;
            }
        }
        try testing.expectEqual(4, veils);
    }
}

const Bedded = struct {
    const bed_id: zui.Id = .of("bed");
    const column_id: zui.Id = .of("bedded");
    widgets: Widgets,
    surface: zui.Color,
    radius: f32,
    shape: zui.CornerShape,
    inset: [2]f32,
    index: usize = 2,

    fn declare(app: *Bedded, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = .{ .x = .center, .y = .center } } });
        defer ui.close();
        ui.open(.{
            .id = bed_id,
            .decoration = .{ .background = app.surface, .corner_radius = .all(app.radius), .corner_shape = app.shape },
            .layout = .{ .padding = .{ .left = app.inset[0], .right = app.inset[0], .top = app.inset[1], .bottom = app.inset[1] } },
        });
        defer ui.close();
        _ = app.widgets.slidingColumn(ui, column_id, &app.index, &Windowed.labels, .{
            .label = "Repeat",
            .treatment = .drum,
            .bed = .{ .surface = app.surface, .corner_radius = .all(app.radius), .corner_shape = app.shape, .inset = app.inset },
        });
    }
};

test "a column in a bed veils its rows in the bed's surface, with corners the bed's less the room the column keeps from it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var resolved: zui.design.Tokens(Ui, void) = .{};
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        _ = zui_design.resolve(zui_design.default, preferencesIn(scheme), &resolved);
        const surface = resolved.colors.get(.idle).get(.surface_sunken);
        for ([_]f32{ 0, 4, 10, 40 }) |radius| for (std.enums.values(zui.CornerShape)) |shape| for ([_][2]f32{ .{ 8, 4 }, .{ 4, 4 }, .{ 6, 12 } }) |inset| {
            errdefer std.debug.print("{t}, radius {d}, {t}, inset {d},{d}\n", .{ scheme, radius, shape, inset[0], inset[1] });
            var app: Bedded = .{ .widgets = .{ .skin = .{ .tokens = &resolved } }, .surface = surface, .radius = radius, .shape = shape, .inset = inset };
            _ = try fixture.driver.frame(&app, Bedded.declare, &.{});
            const frame = try fixture.driver.frame(&app, Bedded.declare, &.{});
            const bed = frame.rectOf(Bedded.bed_id).?;
            const column = frame.rectOf(Bedded.column_id).?;
            try testing.expectApproxEqAbs(inset[0], column.x - bed.x, 0.01);
            try testing.expectApproxEqAbs(inset[1], column.y - bed.y, 0.01);
            const expected = @max(radius - @max(inset[0], inset[1]) * shape.radiusPerGap(), 0);
            var veils: usize = 0;
            for ([_]usize{ 0, 1, 3, 4 }) |index| {
                const row = frame.rectOf(Bedded.column_id.indexedChild("option", index)).?;
                for (frame.commands()) |command| {
                    if (command.payload != .rectangle or !std.meta.eql(command.bounds, row)) continue;
                    const veil = command.payload.rectangle;
                    try testing.expectEqual(surface.r, veil.color.r);
                    try testing.expectEqual(surface.g, veil.color.g);
                    try testing.expectEqual(surface.b, veil.color.b);
                    const drawn = shape.radiusIn(.all(expected), row);
                    try testing.expectApproxEqAbs(drawn.top_left, veil.corner_radius.top_left, 0.01);
                    try testing.expectApproxEqAbs(drawn.bottom_right, veil.corner_radius.bottom_right, 0.01);
                    veils += 1;
                }
            }
            try testing.expectEqual(4, veils);
        };
    }
}
