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

fn TokensIn(comptime ContextType: type, preferences: zui_design.Preferences) zui.design.Tokens(ContextType, void) {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(zui_design.default, preferences, &resolved);
    return resolved;
}

const tokens = TokensIn(Ui, .{ .theme = .dark });
const drawing_tokens = TokensIn(DrawingUi, .{ .theme = .dark });
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const widgets: Widgets = .{ .skin = .{ .tokens = &tokens } };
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

fn shadowOf(frame: anytype, id: zui.Id) ?@TypeOf(frame.commands()[0].payload.shadow) {
    for (frame.commands()) |command| {
        if (command.id == id.hash and command.payload == .shadow) return command.payload.shadow;
    }
    return null;
}

fn textBounds(frame: anytype, content: []const u8) ?zui.Rect {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return command.bounds;
    }
    return null;
}

fn textColor(frame: anytype, content: []const u8) ?zui.Color {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return command.payload.text.style.color;
    }
    return null;
}

fn expectNear(expected: zui.Rect, actual: zui.Rect) !void {
    inline for (.{ "x", "y", "width", "height" }) |field| try testing.expectApproxEqAbs(@field(expected, field), @field(actual, field), 0.5);
}

fn sameShadow(declared: anytype, drawn: anytype) bool {
    return declared.color.eql(drawn.color) and std.meta.eql(declared.offset, drawn.offset) and declared.blur == drawn.blur;
}

fn expectShadow(declared: anytype, drawn: anytype) !void {
    const shadow = drawn orelse return error.NoShadow;
    try testing.expect(sameShadow(declared, shadow));
}

fn thumbRectangle(frame: anytype, area: zui.Id) !zui.Rect {
    const thumb = area.child("vertical_track").child("thumb");
    const hit = frame.rectOf(thumb) orelse return error.NoThumb;
    for (frame.commands()) |command| {
        if (command.payload != .rectangle) continue;
        const bounds = command.bounds;
        if (bounds.x >= hit.x and bounds.x + bounds.width <= hit.x + hit.width + 0.01 and bounds.y >= hit.y - 0.01 and bounds.height > 0 and bounds.width < hit.width) return bounds;
    }
    return error.NoThumb;
}

fn thumbAlpha(frame: anytype, area: zui.Id) !u8 {
    const thumb = try thumbRectangle(frame, area);
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and std.meta.eql(command.bounds, thumb)) return command.payload.rectangle.color.a;
    }
    return error.NoThumb;
}

const Cards = struct {
    const ids = zui.ids(.{ "plain", "open" });

    opened: u32 = 0,
    plain_clicks: u32 = 0,

    fn declare(app: *Cards, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .padding = .all(10), .child_gap = 10 } });
        if (widgets.card(ui, ids.plain, .{})) app.plain_clicks += 1;
        widgets.cardTitle(ui, "Storage");
        widgets.cardBody(ui, "12 GB used");
        ui.close();
        if (widgets.card(ui, ids.open, .{ .interactive = true, .label = "Release notes" })) app.opened += 1;
        widgets.cardTitle(ui, "Release notes");
        ui.close();
        ui.close();
    }
};

test "a card stands at the raised elevation, and an interactive one is a button that lifts while hovered" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Cards = .{};
    var frame = try driver.frame(&app, Cards.declare, &.{});

    const raised = tokens.elevations.get(.raised);
    try testing.expectEqual(tokens.colors.get(.idle).get(raised.surface), rectangleOf(frame, Cards.ids.plain).?.color);
    try expectShadow(raised.shadow, shadowOf(frame, Cards.ids.plain));
    const plain = frame.rectOf(Cards.ids.plain).?;
    const title = textBounds(frame, "Storage").?;
    try testing.expectApproxEqAbs(plain.x + tokens.space(.l), title.x, 0.5);
    try testing.expectApproxEqAbs(plain.y + tokens.space(.l), title.y, 0.5);
    try testing.expectApproxEqAbs(title.y + title.height + tokens.space(.m), textBounds(frame, "12 GB used").?.y, 0.5);
    try testing.expectError(error.NotListed, nodeOf(frame, Cards.ids.plain));
    const open = try nodeOf(frame, Cards.ids.open);
    try testing.expectEqual(zui.SemanticRole.button, open.role);
    try testing.expectEqualStrings("Release notes", open.label);

    frame = try driver.hover(&app, Cards.declare, Cards.ids.open);
    try expectShadow(tokens.elevations.get(.floating).shadow, shadowOf(frame, Cards.ids.open));
    try expectShadow(raised.shadow, shadowOf(frame, Cards.ids.plain));

    _ = try driver.click(&app, Cards.declare, Cards.ids.plain);
    _ = try driver.click(&app, Cards.declare, Cards.ids.open);
    try testing.expectEqual(@as(u32, 1), app.opened);
    _ = try driver.focus(&app, Cards.declare, Cards.ids.open);
    _ = try driver.pressKeys(&app, Cards.declare, &.{.enter});
    _ = try driver.action(&app, Cards.declare, Cards.ids.open, .invoke);
    try testing.expectEqual(@as(u32, 3), app.opened);
    try testing.expectEqual(@as(u32, 0), app.plain_clicks);
}

const PressedCard = struct {
    const id: zui.Id = .of("card");

    fn declare(_: *PressedCard, ui: *DrawingUi) void {
        _ = drawing_widgets.card(ui, id, .{ .interactive = true, .width = .fixed(200) });
        ui.text("Open", drawing_widgets.style(ui, .card_title, .idle).text);
        ui.close();
    }

    fn scale(frame: *const DrawingUi.Frame) ?f32 {
        for (frame.commands()) |command| {
            if (command.payload == .transform_begin) return command.payload.transform_begin.scale[0];
        }
        return null;
    }
};

test "a pressed card scales down through the press motion, and at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: PressedCard = .{};
    _ = try driver.frame(&app, PressedCard.declare, &.{});
    const center = try driver.pointOn(PressedCard.id, .{ 0.5, 0.5 });
    const mouse: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = center, .at = driver.now };
    _ = try driver.frame(&app, PressedCard.declare, &.{ .{ .pointer_move = .{ .pointer = mouse } }, .{ .pointer_down = .{ .pointer = mouse } } });
    var frame = try driver.frame(&app, PressedCard.declare, &.{});
    const partway = PressedCard.scale(frame) orelse return error.NotScaled;
    try testing.expect(partway < 1 and partway > 0.985);
    for (0..20) |_| frame = try driver.frame(&app, PressedCard.declare, &.{});
    try testing.expectApproxEqAbs(@as(f32, 0.985), PressedCard.scale(frame).?, 1e-4);
    _ = try driver.frame(&app, PressedCard.declare, &.{.{ .pointer_up = .{ .pointer = mouse } }});
    for (0..20) |_| frame = try driver.frame(&app, PressedCard.declare, &.{});
    try testing.expectEqual(@as(?f32, null), PressedCard.scale(frame));

    _ = try driver.frame(&app, PressedCard.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .pointer_down = .{ .pointer = mouse } } });
    frame = try driver.frame(&app, PressedCard.declare, &.{});
    try testing.expectApproxEqAbs(@as(f32, 0.985), PressedCard.scale(frame).?, 1e-4);
}

const Dividers = struct {
    const ids = zui.ids(.{ "plain", "inset", "both", "labeled", "column" });
    fn declare(_: *Dividers, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .child_gap = 10 } });
        inline for (.{ .{ ids.plain, zui_widgets.DividerInset.none }, .{ ids.inset, .leading }, .{ ids.both, .both } }) |each| {
            ui.open(.{ .id = each[0], .layout = .{ .sizing = .{ .width = .grow } } });
            widgets.divider(ui, .{ .inset = each[1] });
            ui.close();
        }
        ui.open(.{ .id = ids.labeled, .layout = .{ .sizing = .{ .width = .grow } } });
        widgets.divider(ui, .{ .label = "or" });
        ui.close();
        ui.open(.{ .id = ids.column, .layout = .{ .sizing = .{ .height = .fixed(50) } } });
        widgets.divider(ui, .{ .axis = .vertical });
        ui.close();
        ui.close();
    }

    fn lines(frame: *const Ui.Frame, within: zui.Rect, found: []zui.Rect) []zui.Rect {
        var count: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload != .rectangle or !command.payload.rectangle.color.eql(tokens.colors.get(.idle).get(.outline_muted))) continue;
            const bounds = command.bounds;
            if (bounds.y < within.y or bounds.y >= within.y + within.height + 0.01 or bounds.x < within.x - 0.01 or bounds.x >= within.x + within.width) continue;
            found[count] = bounds;
            count += 1;
        }
        return found[0..count];
    }
};

test "a divider is a one-unit line in outline_muted, inset at its leading edge or both, broken by a label, or upright" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Dividers = .{};
    const frame = try fixture.driver.frame(&app, Dividers.declare, &.{});
    const inset = tokens.space(.l);
    var room: [4]zui.Rect = undefined;

    const plain = Dividers.lines(frame, frame.rectOf(Dividers.ids.plain).?, &room);
    try testing.expectEqual(1, plain.len);
    try testing.expectEqual(zui.Rect{ .x = 0, .y = plain[0].y, .width = 400, .height = 1 }, plain[0]);
    const leading = Dividers.lines(frame, frame.rectOf(Dividers.ids.inset).?, &room)[0];
    try testing.expectEqual(inset, leading.x);
    try testing.expectEqual(400 - inset, leading.width);
    const both = Dividers.lines(frame, frame.rectOf(Dividers.ids.both).?, &room)[0];
    try testing.expectEqual(400 - 2 * inset, both.width);

    const labeled = Dividers.lines(frame, frame.rectOf(Dividers.ids.labeled).?, &room);
    try testing.expectEqual(2, labeled.len);
    const label_width = textBounds(frame, "or").?.width;
    try testing.expectApproxEqAbs(400 - label_width - 2 * tokens.space(.m), labeled[0].width + labeled[1].width, 1);
    try testing.expectApproxEqAbs(labeled[0].width, labeled[1].width, 1);

    const upright = Dividers.lines(frame, frame.rectOf(Dividers.ids.column).?, &room)[0];
    try testing.expectEqual(1, upright.width);
    try testing.expectEqual(50, upright.height);
}

const Inbox = struct {
    const area: zui.Id = .of("inbox");
    const track = area.child("vertical_track");
    const thumb = track.child("thumb");

    const label = track.child("label");
    const resting_thickness = 4;
    const thickness_in_use = 8;

    rows: usize = 40,
    left: f32 = 0,
    used: Widgets = widgets,
    scrollbar: Widgets.ScrollbarOptions = .{},
    clicked_rows: usize = 0,

    fn declare(app: *Inbox, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300 + app.left) }, .padding = .{ .left = app.left } } });
        const scrolled = app.used.scrollArea(ui, area, .{ .height = .fixed(200), .label = "Inbox", .scrollbar = app.scrollbar });
        for (0..app.rows) |index| {
            const row: zui.Id = .indexed("row", index);
            if (ui.clicked(row)) app.clicked_rows += 1;
            ui.box(.{ .id = row, .interactive = true, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } } });
        }
        scrolled.end(ui);
        ui.close();
    }

    fn offset(fixture: *Fixture(Ui)) f32 {
        return fixture.ui.scrollOffset(area)[1];
    }
};

fn startInbox(fixture: *Fixture(Ui), app: *Inbox) !*const Ui.Frame {
    try fixture.init();
    _ = try fixture.driver.frame(app, Inbox.declare, &.{});
    return fixture.driver.frame(app, Inbox.declare, &.{});
}

test "a scroll area scrolls with the wheel, and its thumb shows where and how much" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{};
    var frame = try startInbox(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    const track_width = tokens.target_floors.get(.pointer);
    const track = frame.rectOf(Inbox.track).?;
    try testing.expectEqual(zui.Rect{ .x = 300 - track_width, .y = 0, .width = track_width, .height = 200 }, track);
    try testing.expectEqual(@as(f32, 300), frame.rectOf(.indexed("row", 0)).?.width);
    const at_top = try thumbRectangle(frame, Inbox.area);
    try testing.expectEqual(@as(f32, 2), at_top.y);
    try testing.expectApproxEqAbs((200 - 4) * 200.0 / 800.0, at_top.height, 0.5);
    try testing.expectEqual(@as(f32, Inbox.resting_thickness), at_top.width);
    try testing.expectEqual(@as(f32, 300 - 2), at_top.x + at_top.width);

    const middle = try driver.pointOn(Inbox.area, .{ 0.5, 0.5 });
    frame = try driver.frame(&app, Inbox.declare, &.{.{ .wheel = .{ .position = middle, .delta = .{ 0, 300 }, .at = driver.now } }});
    try testing.expectEqual(@as(f32, 300), Inbox.offset(&fixture));
    const moved = try thumbRectangle(frame, Inbox.area);
    try testing.expectApproxEqAbs(2 + (196 - at_top.height) * 300.0 / 600.0, moved.y, 0.5);
    try testing.expectEqual(zui.SemanticScroll{ .offset = .{ 0, 300 }, .content = .{ 300, 800 }, .viewport = .{ 300, 200 }, .axes = .{ false, true } }, (try nodeOf(frame, Inbox.area)).scroll.?);
}

test "the thumb is as thick and as far from the edge wherever the area lands, in whole pixels" {
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| for ([_]f32{ 0, 0.3, 0.5, 0.7 }) |left| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.driver.scale = @splat(scale);
        var app: Inbox = .{ .left = left };
        _ = try fixture.driver.frame(&app, Inbox.declare, &.{});
        const frame = try fixture.driver.frame(&app, Inbox.declare, &.{});

        const thumb = try thumbRectangle(frame, Inbox.area);
        try testing.expectApproxEqAbs(@round(Inbox.resting_thickness * scale), thumb.width * scale, 1e-3);
        const area_right_in_pixels = @round((left + 300) * scale);
        try testing.expectApproxEqAbs(@round(2 * scale), area_right_in_pixels - (thumb.x + thumb.width) * scale, 1e-3);
    };
}

test "at every density the thumb is thin at rest, wider and darker while the pointer is over its strip, darker still while dragged, and no track is drawn" {
    for (std.enums.values(zui.design.Density)) |density| {
        var dense_tokens: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, .{ .theme = .dark, .factors = .{ .spacing = switch (density) {
            inline else => |known| @field(zui.design.Spacing, @tagName(known)),
        } } }, &dense_tokens);
        var fixture: Fixture(Ui) = .{};
        var app: Inbox = .{ .used = .{ .skin = .{ .tokens = &dense_tokens } } };
        var frame = try startInbox(&fixture, &app);
        defer fixture.deinit();
        const driver = &fixture.driver;
        try testing.expectEqual(Inbox.resting_thickness, (try thumbRectangle(frame, Inbox.area)).width);
        const at_rest_alpha = try thumbAlpha(frame, Inbox.area);

        frame = try driver.hover(&app, Inbox.declare, Inbox.track);
        for (0..30) |_| frame = try driver.frame(&app, Inbox.declare, &.{});
        try testing.expectEqual(Inbox.thickness_in_use, (try thumbRectangle(frame, Inbox.area)).width);
        const hovered_alpha = try thumbAlpha(frame, Inbox.area);
        try testing.expect(hovered_alpha > at_rest_alpha);
        try testing.expectEqual(null, rectangleOf(frame, Inbox.track));

        const thumb_center = try driver.pointOn(Inbox.thumb, .{ 0.5, 0.5 });
        frame = try pressMouse(&fixture, &app, thumb_center);
        for (0..30) |_| frame = try driver.frame(&app, Inbox.declare, &.{});
        try testing.expectEqual(Inbox.thickness_in_use, (try thumbRectangle(frame, Inbox.area)).width);
        try testing.expect(try thumbAlpha(frame, Inbox.area) > hovered_alpha);
        try testing.expectEqual(null, rectangleOf(frame, Inbox.track));
        try testing.expectEqual(24, frame.rectOf(Inbox.track).?.width);
    }
}

fn mouseAt(fixture: *Fixture(Ui), position: [2]f32, held: bool) zui.Pointer {
    return .{ .id = .mouse, .kind = .mouse, .position = position, .at = fixture.driver.now, .buttons = if (held) .of(&.{.primary}) else .{} };
}

fn pressMouse(fixture: *Fixture(Ui), app: *Inbox, position: [2]f32) !*const Ui.Frame {
    _ = try fixture.driver.frame(app, Inbox.declare, &.{.{ .pointer_move = .{ .pointer = mouseAt(fixture, position, false) } }});
    return fixture.driver.frame(app, Inbox.declare, &.{.{ .pointer_down = .{ .pointer = mouseAt(fixture, position, true) } }});
}

fn moveMouse(fixture: *Fixture(Ui), app: *Inbox, position: [2]f32) !*const Ui.Frame {
    _ = try fixture.driver.frame(app, Inbox.declare, &.{.{ .pointer_move = .{ .pointer = mouseAt(fixture, position, true) } }});
    return fixture.driver.frame(app, Inbox.declare, &.{});
}

fn releaseMouse(fixture: *Fixture(Ui), app: *Inbox, position: [2]f32) !*const Ui.Frame {
    _ = try fixture.driver.frame(app, Inbox.declare, &.{.{ .pointer_up = .{ .pointer = mouseAt(fixture, position, false) } }});
    return fixture.driver.frame(app, Inbox.declare, &.{});
}

fn waitSeconds(fixture: *Fixture(Ui), app: *Inbox, seconds: f32) !*const Ui.Frame {
    for (0..@intFromFloat(seconds * 60)) |_| _ = try fixture.driver.frame(app, Inbox.declare, &.{});
    return fixture.driver.frame(app, Inbox.declare, &.{});
}

fn startInboxWithHiddenBar(fixture: *Fixture(Ui), app: *Inbox) !void {
    _ = try startInbox(fixture, app);
    const frame = try waitSeconds(fixture, app, 2.5);
    try testing.expectEqual(0, try thumbAlpha(frame, Inbox.area));
}

test "a click on the strip pages while no bar is drawn, and never reaches the row beneath" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{};
    try startInboxWithHiddenBar(&fixture, &app);
    defer fixture.deinit();
    const at_edge: [2]f32 = .{ 280, 150 };
    _ = try pressMouse(&fixture, &app, at_edge);
    const frame = try releaseMouse(&fixture, &app, at_edge);
    try testing.expectEqual(180, Inbox.offset(&fixture));
    try testing.expectEqual(0, app.clicked_rows);
    try testing.expect(try thumbAlpha(frame, Inbox.area) > 0);

    _ = try pressMouse(&fixture, &app, .{ 270, 150 });
    _ = try releaseMouse(&fixture, &app, .{ 270, 150 });
    try testing.expectEqual(1, app.clicked_rows);
}

test "the thumb is grabbed anywhere across the strip while no bar is drawn, and its release does not page" {
    for ([_]f32{ 277, 288, 299 }) |across| {
        var fixture: Fixture(Ui) = .{};
        var app: Inbox = .{};
        try startInboxWithHiddenBar(&fixture, &app);
        defer fixture.deinit();
        _ = try pressMouse(&fixture, &app, .{ across, 20 });
        _ = try moveMouse(&fixture, &app, .{ 150, 20 + 147.0 / 2.0 });
        try testing.expectApproxEqAbs(@as(f32, 300), Inbox.offset(&fixture), 1);
        _ = try moveMouse(&fixture, &app, .{ 150, 400 });
        try testing.expectEqual(600, Inbox.offset(&fixture));
        _ = try releaseMouse(&fixture, &app, .{ 150, 400 });
        try testing.expectEqual(600, Inbox.offset(&fixture));
    }
}

test "a press held on the strip pages until the thumb is under the pointer, and its release pages no further" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .rows = 200 };
    try startInboxWithHiddenBar(&fixture, &app);
    defer fixture.deinit();
    const at: [2]f32 = .{ 290, 100 };
    _ = try pressMouse(&fixture, &app, at);
    _ = try waitSeconds(&fixture, &app, 0.3);
    try testing.expectEqual(0, Inbox.offset(&fixture));
    const frame = try waitSeconds(&fixture, &app, 3);
    const thumb = try thumbRectangle(frame, Inbox.area);
    try testing.expect(thumb.y <= at[1] and at[1] <= thumb.y + thumb.height);
    const reached = Inbox.offset(&fixture);
    try testing.expect(reached > 180 and reached < 3800);
    _ = try releaseMouse(&fixture, &app, at);
    try testing.expectEqual(reached, Inbox.offset(&fixture));
}

test "a strip that jumps puts the thumb under the pointer at the press and drags it from there" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .scrollbar = .{ .strip_click = .jumps } };
    try startInboxWithHiddenBar(&fixture, &app);
    defer fixture.deinit();
    _ = try pressMouse(&fixture, &app, .{ 290, 100 });
    try testing.expectApproxEqAbs(@as(f32, 300), Inbox.offset(&fixture), 1);
    _ = try moveMouse(&fixture, &app, .{ 290, 100 + 147.0 / 4.0 });
    try testing.expectApproxEqAbs(@as(f32, 450), Inbox.offset(&fixture), 1);
}

const Finger = struct {
    fixture: *Fixture(Ui),
    app: *Inbox,

    fn at(finger: Finger, position: [2]f32, held: bool) zui.Pointer {
        return .{ .id = @enumFromInt(1), .kind = .touch, .position = position, .at = finger.fixture.driver.now, .buttons = if (held) .of(&.{.primary}) else .{} };
    }

    fn down(finger: Finger, position: [2]f32) !void {
        _ = try finger.fixture.driver.frame(finger.app, Inbox.declare, &.{.{ .pointer_down = .{ .pointer = finger.at(position, true) } }});
        _ = try finger.fixture.driver.frame(finger.app, Inbox.declare, &.{});
    }

    fn move(finger: Finger, position: [2]f32) !void {
        _ = try finger.fixture.driver.frame(finger.app, Inbox.declare, &.{.{ .pointer_move = .{ .pointer = finger.at(position, true) } }});
        _ = try finger.fixture.driver.frame(finger.app, Inbox.declare, &.{});
    }

    fn up(finger: Finger, position: [2]f32) !void {
        _ = try finger.fixture.driver.frame(finger.app, Inbox.declare, &.{.{ .pointer_up = .{ .pointer = finger.at(position, false) } }});
        _ = try finger.fixture.driver.frame(finger.app, Inbox.declare, &.{});
    }

    fn flickUp(finger: Finger) !void {
        const driver = &finger.fixture.driver;
        _ = try driver.frame(finger.app, Inbox.declare, &.{.{ .pointer_down = .{ .pointer = finger.at(.{ 100, 180 }, true) } }});
        for (1..7) |step| _ = try driver.frame(finger.app, Inbox.declare, &.{.{ .pointer_move = .{ .pointer = finger.at(.{ 100, 180 - 20 * @as(f32, @floatFromInt(step)) }, true) } }});
        _ = try driver.frame(finger.app, Inbox.declare, &.{.{ .pointer_up = .{ .pointer = finger.at(.{ 100, 60 }, false) } }});
        for (0..3) |_| _ = try driver.frame(finger.app, Inbox.declare, &.{});
    }
};

const handle_size: [2]f32 = .{ 22, 38 };

test "a finger's thumb turns into the handle after two flicks, one element growing there and shrinking back before it fades" {
    for ([_]bool{ false, true }) |reduced_motion| {
        var fixture: Fixture(Ui) = .{};
        var app: Inbox = .{ .rows = 400 };
        _ = try startInbox(&fixture, &app);
        defer fixture.deinit();
        const driver = &fixture.driver;
        if (reduced_motion) _ = try driver.frame(&app, Inbox.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
        const finger: Finger = .{ .fixture = &fixture, .app = &app };

        try finger.flickUp();
        var frame = try waitSeconds(&fixture, &app, 0.4);
        try testing.expectEqual(Inbox.resting_thickness, (try thumbRectangle(frame, Inbox.area)).width);
        try finger.flickUp();
        var widths_between: usize = 0;
        var width: f32 = 0;
        for (0..60) |_| {
            frame = try driver.frame(&app, Inbox.declare, &.{});
            const drawn = try thumbRectangle(frame, Inbox.area);
            try testing.expect(drawn.width >= width);
            width = drawn.width;
            if (width > Inbox.resting_thickness and width < handle_size[0]) widths_between += 1;
        }
        const drawn = try thumbRectangle(frame, Inbox.area);
        try testing.expectApproxEqAbs(handle_size[0], drawn.width, 0.01);
        try testing.expectApproxEqAbs(handle_size[1], drawn.height, 0.01);
        const target = frame.rectOf(Inbox.thumb).?;
        try testing.expectEqual([2]f32{ 44, 44 }, [2]f32{ target.width, target.height });

        var was_resting_while_drawn = false;
        for (0..260) |_| {
            frame = try driver.frame(&app, Inbox.declare, &.{});
            const back = try thumbRectangle(frame, Inbox.area);
            const alpha = try thumbAlpha(frame, Inbox.area);
            if (back.width > Inbox.resting_thickness) {
                if (back.width < handle_size[0]) widths_between += 1;
                try testing.expect(alpha > 60);
            } else if (alpha > 60) was_resting_while_drawn = true;
        }
        try testing.expect(was_resting_while_drawn);
        try testing.expectEqual(0, try thumbAlpha(frame, Inbox.area));
        try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
        if (reduced_motion) try testing.expectEqual(0, widths_between) else try testing.expect(widths_between > 8);
    }
}

test "the handle is dragged from anywhere in its target to the end, and the bar alone is not" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .rows = 400 };
    try startInboxWithHiddenBar(&fixture, &app);
    defer fixture.deinit();
    const finger: Finger = .{ .fixture = &fixture, .app = &app };

    try finger.down(.{ 290, 150 });
    for (1..5) |step| try finger.move(.{ 290, 150 - 20 * @as(f32, @floatFromInt(step)) });
    const swiped = Inbox.offset(&fixture);
    try testing.expect(swiped > 40 and swiped <= 80);
    try finger.up(.{ 290, 70 });
    _ = try waitSeconds(&fixture, &app, 3);

    try finger.flickUp();
    try finger.flickUp();
    const frame = try waitSeconds(&fixture, &app, 0.6);
    const target = frame.rectOf(Inbox.thumb).?;
    try finger.down(.{ target.x + 2, target.y + 40 });
    try finger.move(.{ target.x, 300 });
    try testing.expectEqual(7800, Inbox.offset(&fixture));
    try finger.move(.{ target.x, target.y - 300 });
    try testing.expectEqual(0, Inbox.offset(&fixture));
    try finger.up(.{ target.x, target.y - 300 });
    try testing.expectEqual(0, app.clicked_rows);
}

test "a finger's tap on the strip pages, and the handle follows its rule" {
    const Case = struct { rows: usize, handle: Widgets.ScrollHandle, after: ?usize };
    for ([_]Case{
        .{ .rows = 400, .handle = .{ .after_flicks = 1 }, .after = 1 },
        .{ .rows = 400, .handle = .{ .after_flicks = 3 }, .after = 3 },
        .{ .rows = 19, .handle = .{ .after_flicks = 1 }, .after = null },
        .{ .rows = 400, .handle = .{ .beyond_flicks = 2 }, .after = 1 },
        .{ .rows = 40, .handle = .{ .beyond_flicks = 2 }, .after = null },
        .{ .rows = 400, .handle = .never, .after = null },
    }) |case| {
        var fixture: Fixture(Ui) = .{};
        var app: Inbox = .{ .rows = case.rows, .scrollbar = .{ .handle = case.handle } };
        try startInboxWithHiddenBar(&fixture, &app);
        defer fixture.deinit();
        const finger: Finger = .{ .fixture = &fixture, .app = &app };
        try finger.down(.{ 290, 190 });
        try finger.up(.{ 290, 190 });
        try testing.expectEqual(180, Inbox.offset(&fixture));
        fixture.ui.setScrollOffset(Inbox.area, .{ 0, 0 });
        _ = try waitSeconds(&fixture, &app, 3);

        var turned_after: ?usize = null;
        for (1..5) |flick| {
            try finger.flickUp();
            const frame = try waitSeconds(&fixture, &app, 0.4);
            if (turned_after == null and (try thumbRectangle(frame, Inbox.area)).width > Inbox.thickness_in_use) turned_after = flick;
        }
        try testing.expectEqual(case.after, turned_after);
    }
}

test "a scrollbar's label shows only while dragged, beside a mouse's thumb and above a finger's handle unless placed, beside either where above has no room, and inside the view at both ends" {
    const Case = struct { by_finger: bool, place: ?Widgets.ScrollLabelPlace, expected: Widgets.ScrollLabelPlace };
    for ([_]Case{
        .{ .by_finger = false, .place = null, .expected = .beside },
        .{ .by_finger = true, .place = null, .expected = .above },
        .{ .by_finger = false, .place = .above, .expected = .above },
        .{ .by_finger = true, .place = .beside, .expected = .beside },
        .{ .by_finger = false, .place = .below, .expected = .below },
    }) |case| {
        var fixture: Fixture(Ui) = .{};
        var app: Inbox = .{ .rows = 400, .scrollbar = .{ .handle = .{ .beyond_flicks = 1 }, .position_label = .{ .place = case.place } } };
        _ = try startInbox(&fixture, &app);
        defer fixture.deinit();
        const finger: Finger = .{ .fixture = &fixture, .app = &app };
        if (case.by_finger) {
            try finger.flickUp();
            fixture.ui.setScrollOffset(Inbox.area, .{ 0, 0 });
        }
        var frame = try waitSeconds(&fixture, &app, 0.5);
        try testing.expectEqual(null, frame.rectOf(Inbox.label));
        const from = try fixture.driver.pointOn(Inbox.thumb, .{ 0.5, 0.5 });
        if (case.by_finger) try finger.down(from) else _ = try pressMouse(&fixture, &app, from);
        for ([_]f32{ from[1] + 5, 100, 400 }) |along| {
            if (case.by_finger) try finger.move(.{ from[0], along }) else _ = try moveMouse(&fixture, &app, .{ from[0], along });
            frame = try waitSeconds(&fixture, &app, 0.3);
            const label = frame.rectOf(Inbox.label).?;
            try testing.expect(label.x >= 0 and label.y >= 0 and label.x + label.width <= 300 and label.y + label.height <= 200);
            const thumb = try thumbRectangle(frame, Inbox.area);
            if (along < 100 and case.expected == .above) try testing.expect(label.x + label.width < thumb.x);
            if (along != 100) continue;
            try testing.expect(textBounds(frame, "50%") != null);
            switch (case.expected) {
                .beside => try testing.expect(label.x + label.width < thumb.x),
                .above => try testing.expect(label.y + label.height < thumb.y),
                .below => try testing.expect(label.y > thumb.y + thumb.height),
            }
        }
        if (case.by_finger) try finger.up(.{ from[0], 400 }) else _ = try releaseMouse(&fixture, &app, .{ from[0], 400 });
        frame = try waitSeconds(&fixture, &app, 0.5);
        try testing.expectEqual(null, frame.rectOf(Inbox.label));
    }
}

test "a click on a tick goes to it, one of several drawn together to each in turn, and ticks that take no clicks page" {
    const ticks = [_]Widgets.ScrollTick{ .{ .at = 0.3, .name = "May" }, .{ .at = 0.7, .name = "June" }, .{ .at = 0.71, .name = "July" } };
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .rows = 400, .scrollbar = .{ .ticks = &ticks, .ticks_clickable = true } };
    try startInboxWithHiddenBar(&fixture, &app);
    defer fixture.deinit();

    const on_may: [2]f32 = .{ 282, 60 };
    _ = try pressMouse(&fixture, &app, on_may);
    var frame = try releaseMouse(&fixture, &app, on_may);
    try testing.expect(Inbox.offset(&fixture) < 2350);
    frame = try waitSeconds(&fixture, &app, 0.4);
    try testing.expectApproxEqAbs(8000 * 0.3 - 50, Inbox.offset(&fixture), 0.01);
    try testing.expect(textBounds(frame, "May") != null);
    try testing.expectEqualStrings("May", (try nodeOf(frame, Inbox.track.indexedChild("tick", 0))).label);

    const on_both: [2]f32 = .{ 282, 141 };
    for ([_]f32{ 0.7, 0.71, 0.7 }) |at| {
        _ = try pressMouse(&fixture, &app, on_both);
        _ = try releaseMouse(&fixture, &app, on_both);
        frame = try waitSeconds(&fixture, &app, 0.4);
        try testing.expectApproxEqAbs(8000 * at - 50, Inbox.offset(&fixture), 0.01);
    }

    app.scrollbar.ticks_clickable = false;
    fixture.ui.setScrollOffset(Inbox.area, .{ 0, 0 });
    _ = try waitSeconds(&fixture, &app, 0.2);
    _ = try pressMouse(&fixture, &app, on_may);
    _ = try releaseMouse(&fixture, &app, on_may);
    try testing.expectEqual(180, Inbox.offset(&fixture));
}

test "with reduced motion a tick is gone to at once" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .rows = 400, .scrollbar = .{ .ticks = &.{.{ .at = 0.3 }}, .ticks_clickable = true } };
    try startInboxWithHiddenBar(&fixture, &app);
    defer fixture.deinit();
    _ = try fixture.driver.frame(&app, Inbox.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try pressMouse(&fixture, &app, .{ 282, 60 });
    _ = try fixture.driver.frame(&app, Inbox.declare, &.{.{ .pointer_up = .{ .pointer = mouseAt(&fixture, .{ 282, 60 }, false) } }});
    try testing.expectApproxEqAbs(8000 * 0.3 - 50, Inbox.offset(&fixture), 0.01);
}

test "right to left the bar lies at the edge where it is drawn, its strip under it and its label inside the view" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .scrollbar = .{ .position_label = .{} } };
    _ = try startInbox(&fixture, &app);
    defer fixture.deinit();
    _ = try fixture.driver.frame(&app, Inbox.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    _ = try fixture.driver.frame(&app, Inbox.declare, &.{});
    const middle = try fixture.driver.pointOn(Inbox.thumb, .{ 0.5, 0.5 });
    _ = try pressMouse(&fixture, &app, middle);
    _ = try moveMouse(&fixture, &app, .{ middle[0], middle[1] + 60 });
    const frame = try waitSeconds(&fixture, &app, 0.3);
    const strip = frame.rectOf(Inbox.track).?;
    const thumb = try thumbRectangle(frame, Inbox.area);
    const label = frame.rectOf(Inbox.label).?;
    const area = frame.rectOf(Inbox.area).?;
    try testing.expect(strip.x <= thumb.x and thumb.x + thumb.width <= strip.x + strip.width);
    try testing.expect(label.x >= area.x and label.x + label.width <= area.x + area.width);
    try testing.expect(label.x + label.width < thumb.x or label.x > thumb.x + thumb.width);
}

const Chart = struct {
    const area: zui.Id = .of("chart");

    fn declare(_: *Chart, ui: *Ui) void {
        const scrolled = widgets.scrollArea(ui, area, .{ .axis = .both, .width = .fixed(300), .height = .fixed(200) });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(900), .height = .fixed(900) } } });
        scrolled.end(ui);
    }
};

test "bars that cross each end where the other is drawn" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Chart = .{};
    _ = try fixture.driver.frame(&app, Chart.declare, &.{});
    const frame = try fixture.driver.frame(&app, Chart.declare, &.{});
    const room = widgets.scrollbarRoom(&fixture.ui);
    try testing.expectEqual(12, room);
    try testing.expectEqual(200 - room, frame.rectOf(Chart.area.child("vertical_track")).?.height);
    try testing.expectEqual(300 - room, frame.rectOf(Chart.area.child("horizontal_track")).?.width);
}

test "the handle's chevrons stand out from it, and it from the surface, in every theme and contrast" {
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| for (std.enums.values(zui.Environment.Contrast)) |contrast| {
        var themed: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, .{ .theme = theme, .contrast = zui_design.contrastDialOf(contrast) }, &themed);
        const skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &themed };
        for ([_]zui.WidgetState{ .idle, .pressed }) |state| {
            const handle = skin.zuiStyle(.scroll_handle, state, &.{});
            try testing.expect(zui_design.Contrast.of(handle.text.color, handle.background.?).ratio >= 3);
            try testing.expect(zui_design.Contrast.of(themed.colors.get(.idle).get(.surface), handle.background.?).ratio >= 3);
        }
    };
}

test "dragging the thumb scrolls in proportion, and a click on the track beside it pages" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{};
    _ = try startInbox(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    const thumb = fixture.ui.rectOf(Inbox.thumb).?;
    const travel = 196 - thumb.height;
    _ = try driver.drag(&app, Inbox.declare, Inbox.thumb, .{ 0.5, 0.5 }, .{ 0.5, 0.5 + travel / 2 / thumb.height });
    try testing.expectApproxEqAbs(@as(f32, 300), Inbox.offset(&fixture), 1);
    _ = try driver.drag(&app, Inbox.declare, Inbox.thumb, .{ 0.5, 0.5 }, .{ 0.5, 20 });
    try testing.expectEqual(@as(f32, 600), Inbox.offset(&fixture));

    _ = try driver.clickAt(&app, Inbox.declare, Inbox.track, .{ 0.5, 0.02 });
    try testing.expectApproxEqAbs(@as(f32, 600 - 180), Inbox.offset(&fixture), 0.01);
    _ = try driver.frame(&app, Inbox.declare, &.{});
    _ = try driver.clickAt(&app, Inbox.declare, Inbox.track, .{ 0.5, 0.99 });
    try testing.expectEqual(@as(f32, 600), Inbox.offset(&fixture));
}

test "a focused scroll area scrolls with the arrow keys, Page Up and Down, Home and End" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{};
    _ = try startInbox(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.pressKeys(&app, Inbox.declare, &.{.down});
    try testing.expectEqual(@as(f32, 0), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{.tab});
    try testing.expect(fixture.ui.focused(Inbox.area));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{ .down, .down });
    try testing.expectEqual(@as(f32, 80), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{.up});
    try testing.expectEqual(@as(f32, 40), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{.page_down});
    try testing.expectEqual(@as(f32, 220), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{.end});
    try testing.expectEqual(@as(f32, 600), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{ .down, .page_down });
    try testing.expectEqual(@as(f32, 600), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{.page_up});
    try testing.expectEqual(@as(f32, 420), Inbox.offset(&fixture));
    _ = try driver.pressKeys(&app, Inbox.declare, &.{.home});
    try testing.expectEqual(@as(f32, 0), Inbox.offset(&fixture));
}

test "the thumb is shown for 1.6 s once scrolling has stopped and then fades, unless the pointer is over its strip" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{};
    var frame = try startInbox(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;
    try testing.expect(try thumbAlpha(frame, Inbox.area) > 0);
    try testing.expect(fixture.ui.nextFrame() != .on_event);

    const resting_alpha = try thumbAlpha(frame, Inbox.area);
    frame = try waitSeconds(&fixture, &app, 1.5);
    try testing.expectEqual(resting_alpha, try thumbAlpha(frame, Inbox.area));
    frame = try waitSeconds(&fixture, &app, 0.4);
    try testing.expectEqual(@as(u8, 0), try thumbAlpha(frame, Inbox.area));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    const middle = try driver.pointOn(Inbox.area, .{ 0.3, 0.5 });
    _ = try driver.frame(&app, Inbox.declare, &.{.{ .wheel = .{ .position = middle, .delta = .{ 0, 40 }, .at = driver.now } }});
    for (0..20) |_| frame = try driver.frame(&app, Inbox.declare, &.{});
    try testing.expect(try thumbAlpha(frame, Inbox.area) > 0);

    _ = try driver.hover(&app, Inbox.declare, Inbox.track);
    driver.now = driver.now.addSeconds(2);
    for (0..20) |_| frame = try driver.frame(&app, Inbox.declare, &.{});
    try testing.expect(try thumbAlpha(frame, Inbox.area) > 0);
}

test "where the user keeps scroll bars shown the thumb stays, asking for no frame, and fades again once they overlay" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{};
    _ = try startInbox(&fixture, &app);
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.now = driver.now.addSeconds(2);
    var frame = try driver.frame(&app, Inbox.declare, &.{.{ .environment = .{ .scroll_bars = .always } }});
    for (0..20) |_| frame = try driver.frame(&app, Inbox.declare, &.{});
    try testing.expect(try thumbAlpha(frame, Inbox.area) > 0);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.frame(&app, Inbox.declare, &.{.{ .environment = .{ .scroll_bars = .overlay } }});
    for (0..20) |_| frame = try driver.frame(&app, Inbox.declare, &.{});
    try testing.expectEqual(@as(u8, 0), try thumbAlpha(frame, Inbox.area));
}

const AlwaysShownList = struct {
    const list: zui.Id = .of("list");
    const rows = list.child("rows");

    fn declare(_: *AlwaysShownList, ui: *Ui) void {
        ui.open(.{ .id = list, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300), .height = .fixed(200) } } });
        ui.open(.{ .id = rows, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
        for (0..40) |index| ui.box(.{ .id = .indexed("row", index), .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } } });
        ui.close();
        widgets.scrollbar(ui, list, rows, .y, .{ .shown = .always });
        ui.close();
    }
};

test "a scrollbar shown always stays once scrolling has stopped, and asks for no frame to fade" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: AlwaysShownList = .{};
    const driver = &fixture.driver;
    _ = try driver.frame(&app, AlwaysShownList.declare, &.{});
    driver.now = driver.now.addSeconds(2);
    var frame = try driver.frame(&app, AlwaysShownList.declare, &.{});
    for (0..20) |_| frame = try driver.frame(&app, AlwaysShownList.declare, &.{});
    try testing.expect(try thumbAlpha(frame, AlwaysShownList.list) > 0);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "content that fits draws no scrollbar and takes no Tab stop" {
    var fixture: Fixture(Ui) = .{};
    var app: Inbox = .{ .rows = 5 };
    const frame = try startInbox(&fixture, &app);
    defer fixture.deinit();
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Inbox.track));
    try testing.expectEqual(@as(f32, 300), frame.rectOf(Inbox.area.child("content")).?.width);
    _ = try fixture.driver.pressKeys(&app, Inbox.declare, &.{.tab});
    try testing.expect(!fixture.ui.focused(Inbox.area));
    const node = try nodeOf(frame, Inbox.area);
    try testing.expectEqual(zui.SemanticRole.scroll_area, node.role);
    try testing.expectEqualStrings("Inbox", node.label);
}

const FadingInbox = struct {
    const area: zui.Id = .of("inbox");

    fade: zui_widgets.EdgeFade = .page,

    fn declare(app: *FadingInbox, ui: *DrawingUi) void {
        const scrolled = drawing_widgets.scrollArea(ui, area, .{ .width = .fixed(300), .height = .fixed(200), .edge_fade = app.fade });
        for (0..40) |_| ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } } });
        scrolled.end(ui);
    }

    fn fades(frame: *const DrawingUi.Frame, found: []zui.Rect) []zui.Rect {
        var count: usize = 0;
        for (frame.commands()) |command| if (command.payload == .gradient) {
            found[count] = command.bounds;
            count += 1;
        };
        return found[0..count];
    }
};

test "an edge with more content beyond it fades into the surface beneath the area" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FadingInbox = .{};
    _ = try driver.frame(&app, FadingInbox.declare, &.{});
    var frame = try driver.frame(&app, FadingInbox.declare, &.{});
    var room: [4]zui.Rect = undefined;
    var found = FadingInbox.fades(frame, &room);
    try testing.expectEqual(1, found.len);
    try testing.expectEqual(zui.Rect{ .x = 0, .y = 184, .width = 300, .height = 16 }, found[0]);

    fixture.ui.setScrollOffset(FadingInbox.area, .{ 0, 100 });
    _ = try driver.frame(&app, FadingInbox.declare, &.{});
    frame = try driver.frame(&app, FadingInbox.declare, &.{});
    found = FadingInbox.fades(frame, &room);
    try testing.expectEqual(2, found.len);
    for (frame.commands()) |command| if (command.payload == .gradient) {
        const gradient = command.payload.gradient;
        const surface = drawing_tokens.colors.get(.idle).get(.surface);
        try testing.expect(gradient.from.eql(surface) or gradient.to.eql(surface));
    };

    app.fade = .card;
    frame = try driver.frame(&app, FadingInbox.declare, &.{});
    for (frame.commands()) |command| if (command.payload == .gradient) {
        const gradient = command.payload.gradient;
        const raised = drawing_tokens.colors.get(.idle).get(.surface_raised);
        try testing.expect(gradient.from.eql(raised) or gradient.to.eql(raised));
    };

    app.fade = .none;
    try testing.expectEqual(0, FadingInbox.fades(try driver.frame(&app, FadingInbox.declare, &.{}), &room).len);
}

const Account = struct {
    const id: zui.Id = .of("account");
    fn declare(_: *Account, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) } } });
        const group = widgets.groupBox(ui, id, "Account", .{ .description = "Your team sees your name." });
        ui.box(.{ .id = .of("row"), .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(40) } } });
        group.end(ui);
        ui.close();
    }
};

test "a group box titles a raised box of rows, with its description below" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Account = .{};
    const frame = try fixture.driver.frame(&app, Account.declare, &.{});
    const row = frame.rectOf(.of("row")).?;
    const title = textBounds(frame, "Account").?;
    const description = textBounds(frame, "Your team sees your name.").?;
    const body_padding = tokens.space(.m);
    try testing.expectApproxEqAbs(tokens.space(.l), title.x, 0.5);
    try testing.expectApproxEqAbs(title.y + title.height + tokens.space(.s) + body_padding, row.y, 0.5);
    try testing.expectEqual(tokens.space(.l), row.x);
    try testing.expectEqual(400 - 2 * tokens.space(.l), row.width);
    try testing.expectApproxEqAbs(row.y + row.height + body_padding + tokens.space(.s), description.y, 0.5);
    try testing.expectApproxEqAbs(tokens.space(.l), description.x, 0.5);

    var raised_fill = false;
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and command.payload.rectangle.color.eql(tokens.colors.get(.idle).get(.surface_raised))) raised_fill = true;
    }
    try testing.expect(raised_fill);
    const node = try nodeOf(frame, Account.id);
    try testing.expectEqual(zui.SemanticRole.group, node.role);
    try testing.expectEqualStrings("Account", node.label);
}

const Project = struct {
    const Tab = enum { overview, activity, settings };
    const id: zui.Id = .of("project");

    tab: Tab = .overview,
    changes: u32 = 0,
    style: zui_widgets.TabsStyle = .underline,

    fn declare(app: *Project, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(500) }, .padding = .all(10) } });
        if (widgets.tabs(ui, id, &app.tab, .{ .style = app.style, .label = "Project" })) app.changes += 1;
        ui.close();
    }

    fn tabId(index: usize) zui.Id {
        return id.indexedChild("tab", index);
    }

    /// The indicator, the one rectangle in the accent's color, or the
    /// raised thumb in a groove.
    fn indicator(frame: *const Ui.Frame, color: zui.Color) ?zui.Rect {
        for (frame.commands()) |command| {
            if (command.payload == .rectangle and command.payload.rectangle.color.eql(color)) return command.bounds;
        }
        return null;
    }
};

test "tabs select by click, and the arrow keys, Home and End move the selection and the focus with it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Project = .{};
    var frame = try driver.frame(&app, Project.declare, &.{});

    _ = try driver.click(&app, Project.declare, Project.tabId(2));
    try testing.expectEqual(.settings, app.tab);
    try testing.expectEqual(@as(u32, 1), app.changes);
    frame = try driver.frame(&app, Project.declare, &.{});
    try testing.expect(fixture.ui.focused(Project.tabId(2)));

    _ = try driver.pressKeys(&app, Project.declare, &.{.right});
    try testing.expectEqual(.overview, app.tab);
    _ = try driver.pressKeys(&app, Project.declare, &.{.left});
    try testing.expectEqual(.settings, app.tab);
    _ = try driver.pressKeys(&app, Project.declare, &.{.home});
    try testing.expectEqual(.overview, app.tab);
    _ = try driver.pressKeys(&app, Project.declare, &.{.end});
    try testing.expectEqual(.settings, app.tab);
    _ = try driver.pressKeys(&app, Project.declare, &.{.left});
    try testing.expectEqual(.activity, app.tab);
    frame = try driver.frame(&app, Project.declare, &.{});
    try testing.expect(fixture.ui.focused(Project.tabId(1)));
    try testing.expectEqual(@as(u32, 6), app.changes);

    _ = try driver.pressKeys(&app, Project.declare, &.{ .enter, .space });
    try testing.expectEqual(.activity, app.tab);
    try testing.expectEqual(@as(u32, 6), app.changes);

    _ = try driver.frame(&app, Project.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    _ = try driver.pressKeys(&app, Project.declare, &.{.left});
    try testing.expectEqual(.settings, app.tab);
}

test "only the selected tab is in the Tab order, and each tab says whether it is selected" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Project = .{ .tab = .activity };
    var frame = try driver.frame(&app, Project.declare, &.{});
    frame = try driver.pressKeys(&app, Project.declare, &.{.tab});
    try testing.expect(fixture.ui.focused(Project.tabId(1)));
    frame = try driver.pressKeys(&app, Project.declare, &.{.tab});
    try testing.expect(!fixture.ui.focused(Project.tabId(2)));

    const bar = try nodeOf(frame, Project.id);
    try testing.expectEqual(zui.SemanticRole.group, bar.role);
    try testing.expectEqualStrings("Project", bar.label);
    const activity = try nodeOf(frame, Project.tabId(1));
    try testing.expectEqual(zui.SemanticRole.radio, activity.role);
    try testing.expectEqualStrings("Activity", activity.label);
    try testing.expect(activity.state.selected);
    try testing.expect(!(try nodeOf(frame, Project.tabId(0))).state.selected);

    _ = try driver.action(&app, Project.declare, Project.tabId(0), .invoke);
    try testing.expectEqual(.overview, app.tab);
}

test "the underline slides to the selected tab through the toggle spring, and lands at once under reduced motion" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Project = .{};
    const accent = tokens.colors.get(.idle).get(.accent);
    var frame = try driver.frame(&app, Project.declare, &.{});
    const opened = Project.indicator(frame, accent).?;
    try testing.expect(fixture.ui.nextFrame() != .on_event);
    frame = try driver.frame(&app, Project.declare, &.{});
    try testing.expectEqual(opened, Project.indicator(frame, accent).?);

    const padding = tokens.space(.m);
    const first = frame.rectOf(Project.tabId(0)).?;
    const under_first = Project.indicator(frame, accent).?;
    try expectNear(.{ .x = first.x + padding, .y = first.y + first.height - 2, .width = first.width - 2 * padding, .height = 2 }, under_first);

    _ = try driver.click(&app, Project.declare, Project.tabId(2));
    frame = try driver.frame(&app, Project.declare, &.{});
    const sliding = Project.indicator(frame, accent).?;
    const third = frame.rectOf(Project.tabId(2)).?;
    try testing.expect(sliding.x > under_first.x and sliding.x < third.x + padding);
    for (0..60) |_| frame = try driver.frame(&app, Project.declare, &.{});
    try testing.expectApproxEqAbs(third.x + padding, Project.indicator(frame, accent).?.x, 0.5);

    _ = try driver.frame(&app, Project.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.click(&app, Project.declare, Project.tabId(0));
    frame = try driver.frame(&app, Project.declare, &.{});
    try testing.expectEqual(under_first.x, Project.indicator(frame, accent).?.x);
}

test "pill tabs sit in a groove, the raised thumb behind the selected one" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Project = .{ .style = .pill, .tab = .activity };
    _ = try driver.frame(&app, Project.declare, &.{});
    const frame = try driver.frame(&app, Project.declare, &.{});
    const groove = frame.rectOf(Project.id).?;
    try testing.expectEqual(tokens.control_heights.get(.medium), groove.height);
    try testing.expectEqual(tokens.colors.get(.idle).get(.surface_sunken), rectangleOf(frame, Project.id).?.color);
    const thumb = Project.indicator(frame, tokens.colors.get(.idle).get(tokens.elevations.get(.raised).surface)).?;
    try expectNear(frame.rectOf(Project.tabId(1)).?, thumb);
    var drew_shadow = false;
    for (frame.commands()) |command| {
        if (command.payload == .shadow and sameShadow(tokens.elevations.get(.raised).shadow, command.payload.shadow)) drew_shadow = true;
    }
    try testing.expect(drew_shadow);
}

const Mail = struct {
    const id: zui.Id = .of("places");
    const items = [_]zui_widgets.NavigationItem{
        .{ .label = "Mail", .heading = true },
        .{ .label = "Inbox", .count = "12" },
        .{ .label = "Drafts" },
        .{ .label = "Labels", .heading = true },
        .{ .label = "Receipts" },
    };

    place: usize = 1,
    changes: u32 = 0,

    fn declare(app: *Mail, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(240) } } });
        if (widgets.navigationList(ui, id, &items, &app.place, .{ .label = "Places" })) app.changes += 1;
        ui.close();
    }

    fn row(index: usize) zui.Id {
        return id.indexedChild("item", index);
    }
};

test "a navigation list selects by click, and Up, Down, Home and End move past its headings" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Mail = .{};
    _ = try driver.frame(&app, Mail.declare, &.{});

    _ = try driver.click(&app, Mail.declare, Mail.row(4));
    try testing.expectEqual(@as(usize, 4), app.place);
    _ = try driver.frame(&app, Mail.declare, &.{});
    try testing.expect(fixture.ui.focused(Mail.row(4)));
    _ = try driver.pressKeys(&app, Mail.declare, &.{.up});
    try testing.expectEqual(@as(usize, 2), app.place);
    _ = try driver.pressKeys(&app, Mail.declare, &.{.home});
    try testing.expectEqual(@as(usize, 1), app.place);
    _ = try driver.pressKeys(&app, Mail.declare, &.{.up});
    try testing.expectEqual(@as(usize, 1), app.place);
    _ = try driver.pressKeys(&app, Mail.declare, &.{.down});
    try testing.expectEqual(@as(usize, 2), app.place);
    _ = try driver.pressKeys(&app, Mail.declare, &.{.end});
    try testing.expectEqual(@as(usize, 4), app.place);
    _ = try driver.pressKeys(&app, Mail.declare, &.{.down});
    try testing.expectEqual(@as(usize, 4), app.place);
    try testing.expectEqual(@as(u32, 5), app.changes);
}

test "a navigation row hovers in secondary_container and is selected in accent_container, listed as an option" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Mail = .{};
    _ = try driver.frame(&app, Mail.declare, &.{});
    const frame = try driver.hover(&app, Mail.declare, Mail.row(2));
    try testing.expectEqual(tokens.colors.get(.idle).get(.accent_container), rectangleOf(frame, Mail.row(1)).?.color);
    try testing.expectEqual(tokens.colors.get(.hovered).get(.secondary_container), rectangleOf(frame, Mail.row(2)).?.color);
    try testing.expectEqual(@as(?@TypeOf(rectangleOf(frame, Mail.row(4)).?), null), rectangleOf(frame, Mail.row(4)));
    try testing.expectEqual(tokens.control_heights.get(.medium), frame.rectOf(Mail.row(1)).?.height);

    const list = try nodeOf(frame, Mail.id);
    try testing.expectEqual(zui.SemanticRole.list_box, list.role);
    const inbox = try nodeOf(frame, Mail.row(1));
    try testing.expectEqual(zui.SemanticRole.option, inbox.role);
    try testing.expect(inbox.state.selected);
    try testing.expectError(error.NotListed, nodeOf(frame, Mail.row(0)));
    _ = try driver.action(&app, Mail.declare, Mail.row(2), .invoke);
    try testing.expectEqual(@as(usize, 2), app.place);
}

test "a navigation list's rows stand the xs tier apart, which grows with the density" {
    const Spaced = struct {
        widgets: Widgets,
        place: usize = 1,

        fn declare(app: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(240) } } });
            _ = app.widgets.navigationList(ui, Mail.id, &Mail.items, &app.place, .{ .label = "Places" });
            ui.close();
        }
    };
    const expected_gaps = std.EnumArray(zui.design.Density, f32).init(.{ .compact = 2, .comfortable = 4, .roomy = 6 });
    for (std.enums.values(zui.design.Density)) |density| {
        var density_tokens: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, (zui_design.Axes{ .theme = .dark, .spacing = density }).preferences(zui_design.default.factors, .{}), &density_tokens);
        try testing.expectEqual(expected_gaps.get(density), density_tokens.space(.xs));

        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: Spaced = .{ .widgets = .{ .skin = .{ .tokens = &density_tokens } } };
        const frame = try fixture.driver.frame(&app, Spaced.declare, &.{});
        const inbox = frame.rectOf(Mail.row(1)).?;
        const drafts = frame.rectOf(Mail.row(2)).?;
        try testing.expectApproxEqAbs(expected_gaps.get(density), drafts.y - (inbox.y + inbox.height), 0.01);
    }
}

test "a navigation row shows its shortcut at its end, after its count" {
    const Shortcuts = struct {
        const items = [_]zui_widgets.NavigationItem{
            .{ .label = "Inbox", .count = "12", .shortcut = "Ctrl+1" },
            .{ .label = "Drafts", .shortcut = "Ctrl+2" },
        };
        place: usize = 0,

        fn declare(app: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(240) } } });
            _ = widgets.navigationList(ui, Mail.id, &items, &app.place, .{ .label = "Places" });
            ui.close();
        }
    };
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Shortcuts = .{};
    const frame = try fixture.driver.frame(&app, Shortcuts.declare, &.{});
    const inbox = frame.rectOf(Mail.row(0)).?;
    const count = textBounds(frame, "12").?;
    const first_shortcut = textBounds(frame, "Ctrl+1").?;
    const second_shortcut = textBounds(frame, "Ctrl+2").?;
    try testing.expect(first_shortcut.x > count.x + count.width);
    const padding = tokens.space(.m);
    try testing.expectApproxEqAbs(inbox.x + inbox.width - padding, first_shortcut.x + first_shortcut.width, 0.5);
    try testing.expectApproxEqAbs(first_shortcut.x + first_shortcut.width, second_shortcut.x + second_shortcut.width, 0.5);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_accent_container), textColor(frame, "Ctrl+1").?);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_surface_muted), textColor(frame, "Ctrl+2").?);
}

const Path = struct {
    const id: zui.Id = .of("path");

    crumbs: []const []const u8 = &.{ "Home", "Projects", "Harbor" },
    chosen: ?usize = null,

    fn declare(app: *Path, ui: *Ui) void {
        if (widgets.breadcrumbs(ui, id, app.crumbs, .{ .label = "Location" })) |depth| app.chosen = depth;
    }

    fn crumb(index: usize) zui.Id {
        return id.indexedChild("crumb", index);
    }
};

test "breadcrumbs return the crumb chosen by click or by Enter, and the current page is not a link" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Path = .{};
    var frame = try driver.frame(&app, Path.declare, &.{});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Path.crumb(2)));
    try testing.expectEqual(tokens.control_heights.get(.small), frame.rectOf(Path.crumb(0)).?.height);

    _ = try driver.click(&app, Path.declare, Path.crumb(1));
    try testing.expectEqual(@as(?usize, 1), app.chosen);
    app.chosen = null;
    _ = try driver.pressKeys(&app, Path.declare, &.{.tab});
    frame = try driver.pressKeys(&app, Path.declare, &.{.enter});
    try testing.expectEqual(@as(?usize, 0), app.chosen);

    const home = try nodeOf(frame, Path.crumb(0));
    try testing.expectEqual(zui.SemanticRole.link, home.role);
    try testing.expectEqualStrings("Home", home.label);
    var current_found = false;
    for (frame.semantics()) |node| {
        if (node.role == .label and std.mem.eql(u8, node.label, "Harbor")) current_found = node.state.selected;
    }
    try testing.expect(current_found);
    try testing.expectEqual(zui.SemanticRole.group, (try nodeOf(frame, Path.id)).role);
}

test "past four crumbs the middle ones fold into a menu of them" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Path = .{ .crumbs = &.{ "Home", "Projects", "Harbor", "Services", "Orders", "Settings" } };
    const more = Path.id.child("more");
    const folded = Path.id.child("folded");
    var frame = try driver.frame(&app, Path.declare, &.{});
    try testing.expect(frame.rectOf(Path.crumb(0)) != null);
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Path.crumb(1)));
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Path.crumb(3)));
    try testing.expect(frame.rectOf(Path.crumb(4)) != null);
    try testing.expect(frame.rectOf(more).?.width >= tokens.target_floors.get(.pointer));
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(folded.child("panel")));

    _ = try driver.click(&app, Path.declare, more);
    frame = try driver.frame(&app, Path.declare, &.{});
    try testing.expectEqual(zui.SemanticRole.menu, (try nodeOf(frame, folded.child("panel"))).role);
    for (0..3, [_][]const u8{ "Projects", "Harbor", "Services" }) |index, label| {
        const item = try nodeOf(frame, folded.indexedChild("item", index));
        try testing.expectEqual(zui.SemanticRole.menu_item, item.role);
        try testing.expectEqualStrings(label, item.label);
    }
    try testing.expect(frame.rectOf(folded.indexedChild("item", 3)) == null);
    try testing.expect(fixture.ui.focused(folded.indexedChild("item", 0)));

    _ = try driver.pressKeys(&app, Path.declare, &.{.down});
    _ = try driver.pressKeys(&app, Path.declare, &.{.enter});
    try testing.expectEqual(@as(?usize, 2), app.chosen);
    frame = try driver.frame(&app, Path.declare, &.{});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(folded.child("panel")));
    try testing.expect(fixture.ui.focused(more));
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

test "every container and navigation component's glance permutations audit clean" {
    inline for (zui_widgets.previews.containers) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            try auditGlance(Component, permutation, Glance.preview(permutation));
        }
    }
}

test "every container and navigation component audits clean in every scheme and density" {
    inline for (zui_widgets.previews.containers) |Component| {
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

pub fn EveryContainer(comptime SkinnedWidgets: type) type {
    return struct {
        const Self = @This();
        pub const ids = struct {
            pub const card: zui.Id = .of("container.card");
            pub const area: zui.Id = .of("container.area");
            pub const track = area.child("vertical_track");
            pub const tabs: zui.Id = .of("container.tabs");
            pub const pills: zui.Id = .of("container.pills");
            pub const places: zui.Id = .of("container.places");
            pub const path: zui.Id = .of("container.path");
        };
        const Section = enum { one, two };

        widgets: SkinnedWidgets,
        tab: Section = .one,
        pill: Section = .two,
        place: usize = 1,

        pub fn declare(form: *Self, ui: anytype) void {
            const used = form.widgets;
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(360) }, .padding = .all(10), .child_gap = 10 } });
            _ = used.card(ui, ids.card, .{ .interactive = true, .label = "card" });
            used.cardTitle(ui, "title");
            used.cardBody(ui, "body");
            ui.close();
            used.divider(ui, .{ .label = "or" });
            const area = used.scrollArea(ui, ids.area, .{ .height = .fixed(60) });
            for (0..8) |_| used.label(ui, "row");
            area.end(ui);
            const group = used.groupBox(ui, .of("container.group"), "group", .{ .description = "described" });
            used.label(ui, "row");
            group.end(ui);
            _ = used.tabs(ui, ids.tabs, &form.tab, .{});
            _ = used.tabs(ui, ids.pills, &form.pill, .{ .style = .pill });
            _ = used.navigationList(ui, ids.places, &.{ .{ .label = "heading", .heading = true }, .{ .label = "one", .count = "1" }, .{ .label = "two", .count = "2", .shortcut = "Ctrl+2" } }, &form.place, .{});
            _ = used.breadcrumbs(ui, ids.path, &.{ "a", "b", "c", "d", "e" }, .{});
            ui.close();
        }
    };
}

const ExtendedUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Color = zui.ExtendedColor });

/// A white card is reached only by an opaque white, so a translucent one stays
/// this many of 255 short.
const nearest_translucent_white: f32 = 3;

test "on the window's material a card composites over the page to its own surface, or its nearest" {
    inline for (.{ Ui, ExtendedUi }) |Context| {
        inline for (.{ zui.Environment.Theme.light, zui.Environment.Theme.dark }) |theme| {
            const themed = TokensIn(Context, .{ .theme = theme });
            const opaque_skin: zui_widgets.DesignSkin(Context) = .{ .tokens = &themed };
            const material_skin: zui_widgets.DesignSkin(Context) = .{ .tokens = &themed, .on_window_material = true };
            const colors = themed.colors.getPtrConst(.idle);
            const surface = opaque_skin.cardSurface(.surface);
            try testing.expectEqual(colors.get(.surface), surface);
            const translucent = material_skin.cardSurface(.surface);
            if (Context == ExtendedUi) {
                try expectCompositesTo(surface.toColor(), translucent.toColor(), colors.get(.background).toColor());
            } else {
                try expectCompositesTo(surface, translucent, colors.get(.background));
            }
        }
    }
}

fn expectCompositesTo(expected: zui.Color, translucent: zui.Color, page: zui.Color) !void {
    try testing.expect(translucent.a < 255);
    var solid = translucent;
    solid.a = 255;
    const composited = page.mix(solid, @as(f32, @floatFromInt(translucent.a)) / 255);
    inline for (.{ "r", "g", "b" }) |channel| {
        try testing.expectApproxEqAbs(@as(f32, @floatFromInt(@field(expected, channel))), @as(f32, @floatFromInt(@field(composited, channel))), if (@field(expected, channel) == 255) nearest_translucent_white else 1);
    }
}

test "on the window's material a card casts no shadow, and a toolbar and a status bar draw no surface of their own" {
    const environment: zui.Environment = .{};
    const material_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &tokens, .on_window_material = true };
    try testing.expect(widgets.skin.zuiStyle(.card, .idle, &environment).shadow != null);
    try testing.expectEqual(null, material_skin.zuiStyle(.card, .idle, &environment).shadow);
    for ([_]zui_widgets.Part{ .toolbar, .status_bar }) |bar| {
        const drawn = widgets.skin.zuiStyle(bar, .idle, &environment);
        try testing.expect(drawn.background != null and drawn.border != null);
        const bare = material_skin.zuiStyle(bar, .idle, &environment);
        try testing.expectEqual(null, bare.background);
        try testing.expectEqual(null, bare.border);
    }
}

test "folded crumbs open in their first frame where they stay, at each edge of the window, in both directions and at text scales 1 and 2" {
    const Edged = struct {
        widgets: Widgets,
        at: zui.Alignment2,

        fn declare(app: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = app.at } });
            _ = app.widgets.breadcrumbs(ui, Path.id, &.{ "Home", "Projects", "Harbor", "Services", "Orders", "Settings" }, .{ .label = "Location" });
            ui.close();
        }
    };
    for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (std.enums.values(zui.Alignment)) |across| for (std.enums.values(zui.Alignment)) |down| {
            errdefer std.debug.print("{d} {t} {t} {t}\n", .{ text_scale, direction, across, down });
            var fixture: Fixture(Ui) = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            var app: Edged = .{ .widgets = .{ .skin = .{ .tokens = &scaled_tokens } }, .at = .{ .x = across, .y = down } };
            _ = try driver.frame(&app, Edged.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            const panel = Path.id.child("folded").child("panel");
            const opened = (try driver.click(&app, Edged.declare, Path.id.child("more"))).rectOf(panel) orelse return error.NotOpened;
            for (0..3) |_| try testing.expectEqual(opened, (try driver.frame(&app, Edged.declare, &.{})).rectOf(panel).?);
        };
    }
}
