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
const ghost_limits: zui.Limits = .{
    .max_elements = 512,
    .max_text_bytes = 8192,
    .max_depth = 24,
    .max_render_commands = 1024,
    .state_slots = 512,
    .measure_cache_entries = 1024,
    .exit_ghost_commands = 256,
};
const Ui = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initOne(.shadow) });
const BlurringUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initMany(&.{ .shadow, .backdrop_blur }) });
const DrawingUi = zui.Context(.{ .limits = limits, .Text = Text, .commands = .initMany(&.{ .transform, .shadow }) });
const GhostUi = zui.Context(.{ .limits = ghost_limits, .Text = Text, .commands = .initOne(.shadow) });

fn TokensIn(comptime ContextType: type, preferences: zui_design.Preferences) zui.design.Tokens(ContextType, void) {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(zui_design.default, preferences, &resolved);
    return resolved;
}

const tokens = TokensIn(Ui, .{ .theme = .dark });
const drawing_tokens = TokensIn(DrawingUi, .{ .theme = .dark });
const ghost_tokens = TokensIn(GhostUi, .{ .theme = .dark });
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const widgets: Widgets = .{ .skin = .{ .tokens = &tokens } };
const drawing_widgets: zui_widgets.Widgets(DrawingUi, zui_widgets.DesignSkin(DrawingUi)) = .{ .skin = .{ .tokens = &drawing_tokens } };
const ghost_widgets: zui_widgets.Widgets(GhostUi, zui_widgets.DesignSkin(GhostUi)) = .{ .skin = .{ .tokens = &ghost_tokens } };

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

const textCommand = zui_testing.frame_queries.textCommand;

const rectangles = zui_testing.frame_queries.rectanglesOf;

fn color(role: zui.design.ColorRole) zui.Color {
    return tokens.colors.get(.idle).get(role);
}

const mouse = zui_testing.frame_queries.mouse;

fn moveTo(driver: anytype, app: anytype, comptime declare: anytype, position: [2]f32) !*const @TypeOf(driver.ui.*).Frame {
    return driver.frame(app, declare, &.{.{ .pointer_move = .{ .pointer = mouse(driver, position) } }});
}

fn rightClick(driver: anytype, app: anytype, comptime declare: anytype, position: [2]f32) !*const @TypeOf(driver.ui.*).Frame {
    const pointer = mouse(driver, position);
    return driver.frame(app, declare, &.{
        .{ .pointer_move = .{ .pointer = pointer } },
        .{ .pointer_down = .{ .pointer = pointer, .button = .secondary } },
        .{ .pointer_up = .{ .pointer = pointer, .button = .secondary } },
    });
}

fn reducedMotion(driver: anytype, app: anytype, comptime declare: anytype) !void {
    _ = try driver.frame(app, declare, &.{.{ .environment = .{ .reduced_motion = true } }});
}

const waitFor = zui_testing.frame_queries.waitFor;

fn expectFrameAt(ui: anytype, instant: zui.Instant) !void {
    switch (ui.nextFrame()) {
        .at => |due| try testing.expectEqual(instant.nanoseconds, due.nanoseconds),
        else => |other| {
            std.debug.print("expected a frame at an instant, got {any}\n", .{other});
            return error.TestUnexpectedResult;
        },
    }
}

const Toolbar = struct {
    const share: zui.Id = .of("share");
    const pin: zui.Id = .of("pin");
    const close: zui.Id = .of("close");

    fn declare(_: *Toolbar, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(40), .child_gap = 40 } });
        _ = widgets.button(ui, share, "Share", .{});
        widgets.tooltip(ui, share, "Copy a link", .{ .shortcut = "Ctrl+L" });
        _ = widgets.button(ui, pin, "Pin", .{});
        widgets.tooltip(ui, pin, "Keep it on top", .{});
        _ = widgets.iconButton(ui, close, .close, .{ .label = "Close the board" });
        ui.close();
    }

    fn bubble(anchor: zui.Id) zui.Id {
        return anchor.child("tooltip");
    }
};

test "a tooltip shows after half a second of hover, asking an idle app only for a frame then" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Toolbar = .{};
    _ = try driver.frame(&app, Toolbar.declare, &.{});
    var frame = try driver.hover(&app, Toolbar.declare, Toolbar.share);
    const hovered_at = driver.now;
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Toolbar.bubble(Toolbar.share)));
    try expectFrameAt(&fixture.ui, hovered_at.addSeconds(0.5));

    frame = try waitFor(driver, &app, Toolbar.declare, 0.3);
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Toolbar.bubble(Toolbar.share)));
    frame = try waitFor(driver, &app, Toolbar.declare, 0.2);
    try testing.expect(frame.rectOf(Toolbar.bubble(Toolbar.share)) != null);
    frame = try waitFor(driver, &app, Toolbar.declare, tokens.motion.popover_enter.duration);
    const bubble = frame.rectOf(Toolbar.bubble(Toolbar.share)).?;
    const anchor = frame.rectOf(Toolbar.share).?;
    try testing.expect(bubble.y >= anchor.y + anchor.height);
    const node = try nodeOf(frame, Toolbar.bubble(Toolbar.share));
    try testing.expectEqual(zui.SemanticRole.tooltip, node.role);
    try testing.expectEqualStrings("Copy a link", node.label);
    try testing.expectEqual(color(.on_surface_inverse), textCommand(frame, "Copy a link").?.payload.text.style.color);
    const shortcut = textCommand(frame, "Ctrl+L").?.bounds;
    try testing.expect(shortcut.x > textCommand(frame, "Copy a link").?.bounds.x);
    try testing.expectEqual(1, rectangles(frame, color(.surface_inverse)));
}

test "within 0.3 s of one tooltip closing the next shows at once, and later it waits again" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Toolbar = .{};
    _ = try driver.frame(&app, Toolbar.declare, &.{});
    _ = try driver.hover(&app, Toolbar.declare, Toolbar.share);
    _ = try waitFor(driver, &app, Toolbar.declare, 0.6);
    var frame = try driver.hover(&app, Toolbar.declare, Toolbar.pin);
    try testing.expect(frame.rectOf(Toolbar.bubble(Toolbar.pin)) != null);
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Toolbar.bubble(Toolbar.share)));

    _ = try moveTo(driver, &app, Toolbar.declare, .{ 790, 590 });
    _ = try waitFor(driver, &app, Toolbar.declare, 0.5);
    frame = try driver.hover(&app, Toolbar.declare, Toolbar.share);
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Toolbar.bubble(Toolbar.share)));
}

test "a tooltip shows at once on keyboard focus but not after a click, and Escape hides it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Toolbar = .{};
    _ = try driver.frame(&app, Toolbar.declare, &.{});
    var frame = try driver.pressKeys(&app, Toolbar.declare, &.{.tab});
    try testing.expect(fixture.ui.focused(Toolbar.share));
    try testing.expect(frame.rectOf(Toolbar.bubble(Toolbar.share)) != null);
    frame = try driver.pressKeys(&app, Toolbar.declare, &.{.escape});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Toolbar.bubble(Toolbar.share)));
    frame = try driver.pressKeys(&app, Toolbar.declare, &.{.tab});
    try testing.expect(frame.rectOf(Toolbar.bubble(Toolbar.pin)) != null);

    _ = try driver.click(&app, Toolbar.declare, Toolbar.share);
    _ = try moveTo(driver, &app, Toolbar.declare, .{ 790, 590 });
    frame = try waitFor(driver, &app, Toolbar.declare, 1);
    try testing.expect(fixture.ui.focused(Toolbar.share));
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Toolbar.bubble(Toolbar.share)));
}

test "an icon button's label is its tooltip" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Toolbar = .{};
    _ = try driver.frame(&app, Toolbar.declare, &.{});
    const frame = try driver.tabTo(&app, Toolbar.declare, Toolbar.close);
    try testing.expectEqualStrings("Close the board", (try nodeOf(frame, Toolbar.bubble(Toolbar.close))).label);
}

const EdgeTip = struct {
    const anchor: zui.Id = .of("edge");
    position: [2]f32,

    fn declare(app: *EdgeTip, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        ui.box(.{ .id = anchor, .focusable = true, .floating = .{ .attach_to = .root, .offset = app.position }, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(30) } } });
        widgets.tooltip(ui, anchor, "Shares the board with everyone in the workspace", .{});
        ui.close();
    }
};

test "a tooltip flips above an anchor at the window's bottom and stays inside it at a side" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: EdgeTip = .{ .position = .{ 770, 560 } };
    try reducedMotion(driver, &app, EdgeTip.declare);
    _ = try driver.tabTo(&app, EdgeTip.declare, EdgeTip.anchor);
    for (0..2) |_| {
        const frame = try driver.frame(&app, EdgeTip.declare, &.{});
        const bubble = frame.rectOf(EdgeTip.anchor.child("tooltip")).?;
        try testing.expect(bubble.y + bubble.height <= 560);
        try testing.expect(bubble.x + bubble.width <= 800);
        try testing.expect(bubble.width <= 240);
    }
}

const FileMenu = struct {
    const anchor: zui.Id = .of("file");
    const id: zui.Id = .of("file.menu");

    open: bool = false,
    autosave: bool = true,
    chosen: [5]u32 = @splat(0),

    fn declare(app: *FileMenu, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(40), .child_gap = 20 } });
        _ = widgets.button(ui, anchor, "File", .{ .variant = .tertiary });
        _ = widgets.button(ui, .of("after"), "After", .{});
        if (widgets.menu(ui, id, anchor, &app.open, .{ .label = "File" })) |file| {
            file.section(ui, "Document");
            if (file.item(ui, "Open", .{ .shortcut = "Ctrl+O", .icon = .arrow_up })) app.chosen[0] += 1;
            if (file.item(ui, "Autosave", .{ .checked = app.autosave })) {
                app.chosen[1] += 1;
                app.autosave = !app.autosave;
            }
            if (file.item(ui, "Print", .{ .disabled = true })) app.chosen[2] += 1;
            if (file.item(ui, "Publish", .{})) app.chosen[3] += 1;
            file.separator(ui);
            if (file.item(ui, "Delete", .{ .danger = true, .shortcut = "Del" })) app.chosen[4] += 1;
            file.end(ui);
        }
        ui.close();
    }

    fn item(index: usize) zui.Id {
        return id.indexedChild("item", index);
    }
};

const CheckableMenu = struct {
    const anchor: zui.Id = .of("view");
    const id: zui.Id = .of("view.menu");

    widgets: Widgets,
    open: bool = false,

    fn declare(app: *CheckableMenu, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(40), .child_gap = 20 } });
        _ = app.widgets.button(ui, anchor, "View", .{});
        if (app.widgets.menu(ui, id, anchor, &app.open, .{ .label = "View" })) |view| {
            _ = view.item(ui, "Ruler", .{ .checked = true });
            _ = view.item(ui, "Grid", .{ .checked = false });
            view.end(ui);
        }
        ui.close();
    }
};

test "a checked menu item draws its check at least as tall as its text's x-height at every text scale, and an unchecked one draws none" {
    for ([_]f32{ 0.75, 1, 1.5, 2 }) |text_scale| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: CheckableMenu = .{ .widgets = .{ .skin = .{ .tokens = &scaled_tokens } } };
        _ = try driver.frame(&app, CheckableMenu.declare, &.{});
        _ = try driver.click(&app, CheckableMenu.declare, CheckableMenu.anchor);
        const frame = try waitFor(driver, &app, CheckableMenu.declare, scaled_tokens.motion.popover_enter.duration);

        const label = zui_testing.frame_queries.textCommand(frame, "Ruler").?;
        const x_height = label.payload.text.style.size * @as(f32, 6) / 15;
        const check_content = if (scaled_tokens.icon(.check)) |glyph| glyph.utf8() else "•";
        var marks: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload != .text or !std.mem.eql(u8, command.payload.text.content, check_content)) continue;
            marks += 1;
            errdefer std.debug.print("at a text scale of {d}\n", .{text_scale});
            try testing.expect(command.payload.text.style.size >= x_height);
            try testing.expect(command.payload.text.style.size >= label.payload.text.style.size);
        }
        try testing.expectEqual(@as(usize, 1), marks);

        const ruler = frame.rectOf(CheckableMenu.id.indexedChild("item", 0)).?;
        const grid = frame.rectOf(CheckableMenu.id.indexedChild("item", 1)).?;
        const ruler_label = zui_testing.frame_queries.textCommand(frame, "Ruler").?;
        const grid_label = zui_testing.frame_queries.textCommand(frame, "Grid").?;
        try testing.expectEqual(ruler_label.bounds.x - ruler.x, grid_label.bounds.x - grid.x);
    }
}

test "a menu opens from its anchor focusing its first item, and the arrows, Home and End skip the disabled one" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FileMenu = .{};
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
    var frame = try waitFor(driver, &app, FileMenu.declare, tokens.motion.popover_enter.duration);
    try testing.expect(app.open);
    const panel = frame.rectOf(FileMenu.id.child("panel")).?;
    const anchor = frame.rectOf(FileMenu.anchor).?;
    try testing.expect(panel.y >= anchor.y + anchor.height);
    try testing.expect(panel.width >= 200);
    try testing.expect(fixture.ui.focused(FileMenu.item(0)));

    const steps = [_]struct { key: zui.Key, focused: usize }{
        .{ .key = .down, .focused = 1 },
        .{ .key = .down, .focused = 3 },
        .{ .key = .down, .focused = 4 },
        .{ .key = .down, .focused = 0 },
        .{ .key = .up, .focused = 4 },
        .{ .key = .home, .focused = 0 },
        .{ .key = .end, .focused = 4 },
    };
    for (steps) |step| {
        _ = try driver.pressKeys(&app, FileMenu.declare, &.{step.key});
        frame = try driver.frame(&app, FileMenu.declare, &.{});
        try testing.expect(fixture.ui.focused(FileMenu.item(step.focused)));
    }
    for (0..5) |_| {
        _ = try driver.pressKeys(&app, FileMenu.declare, &.{.tab});
        const focus = fixture.ui.focusedId();
        try testing.expect(focus.eql(FileMenu.item(0)) or focus.eql(FileMenu.item(1)) or focus.eql(FileMenu.item(3)) or focus.eql(FileMenu.item(4)));
    }
}

test "a letter jumps to the next item that starts with it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FileMenu = .{};
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.typeText(&app, FileMenu.declare, "p");
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    try testing.expect(fixture.ui.focused(FileMenu.item(3)));
    _ = try driver.typeText(&app, FileMenu.declare, "D");
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    try testing.expect(fixture.ui.focused(FileMenu.item(4)));
    _ = try driver.typeText(&app, FileMenu.declare, "o");
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    try testing.expect(fixture.ui.focused(FileMenu.item(0)));
}

test "choosing an item by click, Enter or Space closes the menu and gives focus back to its anchor" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FileMenu = .{};
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    for ([_]?zui.Key{ null, .enter, .space }, 1..) |key, times| {
        _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
        _ = try driver.frame(&app, FileMenu.declare, &.{});
        if (key) |pressed| {
            _ = try driver.pressKeys(&app, FileMenu.declare, &.{pressed});
        } else _ = try driver.click(&app, FileMenu.declare, FileMenu.item(0));
        try testing.expectEqual(@as(u32, @intCast(times)), app.chosen[0]);
        try testing.expect(!app.open);
        const frame = try driver.frame(&app, FileMenu.declare, &.{});
        try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(FileMenu.id.child("panel")));
        try testing.expect(fixture.ui.focused(FileMenu.anchor));
    }
    _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.click(&app, FileMenu.declare, FileMenu.item(2));
    try testing.expectEqual(@as(u32, 0), app.chosen[2]);
    try testing.expect(app.open);
}

test "Escape, a click outside and a dismiss action close a menu without choosing" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FileMenu = .{};
    _ = try driver.frame(&app, FileMenu.declare, &.{});

    _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.pressKeys(&app, FileMenu.declare, &.{.escape});
    try testing.expect(!app.open);
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    try testing.expect(fixture.ui.focused(FileMenu.anchor));

    _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.clickAt(&app, FileMenu.declare, FileMenu.id.child("backdrop"), .{ 0.95, 0.95 });
    try testing.expect(!app.open);

    _ = try driver.click(&app, FileMenu.declare, FileMenu.anchor);
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.action(&app, FileMenu.declare, FileMenu.id.child("panel"), .dismiss);
    try testing.expect(!app.open);
    try testing.expectEqual([_]u32{ 0, 0, 0, 0, 0 }, app.chosen);
}

test "a menu's items list what they are, a checked one its check, and a danger one in the danger colors" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FileMenu = .{ .open = true };
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    const frame = try driver.frame(&app, FileMenu.declare, &.{});
    const panel = try nodeOf(frame, FileMenu.id.child("panel"));
    try testing.expectEqual(zui.SemanticRole.menu, panel.role);
    try testing.expect(panel.actions.contains(.dismiss));
    const autosave = try nodeOf(frame, FileMenu.item(1));
    try testing.expectEqual(zui.SemanticRole.menu_item, autosave.role);
    try testing.expectEqual(zui.SemanticChecked.checked, autosave.state.checked);
    try testing.expectEqual(zui.SemanticChecked.none, (try nodeOf(frame, FileMenu.item(0))).state.checked);
    try testing.expect((try nodeOf(frame, FileMenu.item(2))).state.disabled);
    try testing.expect(textCommand(frame, "•") != null);
    try testing.expectEqual(color(.on_danger_container), textCommand(frame, "Delete").?.payload.text.style.color);
    try testing.expectEqual(color(.on_danger_container), textCommand(frame, "Del").?.payload.text.style.color);
    try testing.expectEqual(tokens.colors.get(.focused).get(.on_surface_muted), textCommand(frame, "Ctrl+O").?.payload.text.style.color);
    try testing.expectEqual(color(.on_surface_muted), textCommand(frame, "Document").?.payload.text.style.color);
    const open_label = textCommand(frame, "Open").?.bounds;
    const print_label = textCommand(frame, "Print").?.bounds;
    try testing.expectEqual(open_label.x, print_label.x);
    const shortcut = textCommand(frame, "Ctrl+O").?.bounds;
    const item = frame.rectOf(FileMenu.item(0)).?;
    try testing.expect(shortcut.x + shortcut.width > item.x + item.width - tokens.space(.s) - 1);
    try testing.expectEqual(tokens.control_heights.get(.medium), item.height);
    try testing.expect(frame.diagnostics.missing_icons > 0);
}

test "hovering a menu item fills it in secondary_container, and a danger item in danger_container" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: FileMenu = .{ .open = true };
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    _ = try driver.frame(&app, FileMenu.declare, &.{});
    var frame = try driver.hover(&app, FileMenu.declare, FileMenu.item(3));
    frame = try driver.frame(&app, FileMenu.declare, &.{});
    try testing.expectEqual(1, rectangles(frame, tokens.colors.get(.hovered).get(.secondary_container)));
    frame = try driver.hover(&app, FileMenu.declare, FileMenu.item(4));
    frame = try driver.frame(&app, FileMenu.declare, &.{});
    try testing.expectEqual(1, rectangles(frame, tokens.colors.get(.hovered).get(.danger_container)));
}

const Board = struct {
    const region: zui.Id = .of("board");
    const id: zui.Id = .of("board.menu");
    open: bool = false,
    renamed: u32 = 0,

    fn declare(app: *Board, ui: *Ui) void {
        ui.open(.{ .id = region, .focusable = true, .layout = .{ .sizing = .grow_both } });
        ui.close();
        if (widgets.contextMenu(ui, id, region, &app.open, .{ .label = "Board" })) |board| {
            if (board.item(ui, "Rename", .{ .shortcut = "F2" })) app.renamed += 1;
            _ = board.item(ui, "Duplicate", .{});
            _ = board.item(ui, "Archive", .{});
            board.end(ui);
        }
    }
};

test "a context menu opens at the pointer on a right click, flipped to fit the window, and at the region on the menu key" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Board = .{};
    try reducedMotion(driver, &app, Board.declare);
    _ = try rightClick(driver, &app, Board.declare, .{ 100, 120 });
    try testing.expect(app.open);
    var frame = try driver.frame(&app, Board.declare, &.{});
    var panel = frame.rectOf(Board.id.child("panel")).?;
    try testing.expectEqual(@as(f32, 100), panel.x);
    try testing.expectEqual(@as(f32, 120), panel.y);
    try testing.expect(fixture.ui.focused(Board.id.indexedChild("item", 0)));
    _ = try driver.pressKeys(&app, Board.declare, &.{.escape});
    try testing.expect(!app.open);

    _ = try rightClick(driver, &app, Board.declare, .{ 780, 590 });
    for (0..2) |_| {
        frame = try driver.frame(&app, Board.declare, &.{});
        panel = frame.rectOf(Board.id.child("panel")).?;
        try testing.expectEqual(@as(f32, 780), panel.x + panel.width);
        try testing.expectEqual(@as(f32, 590), panel.y + panel.height);
    }
    _ = try driver.pressKeys(&app, Board.declare, &.{.escape});

    _ = try driver.focus(&app, Board.declare, Board.region);
    _ = try driver.pressKeys(&app, Board.declare, &.{.menu});
    frame = try driver.frame(&app, Board.declare, &.{});
    panel = frame.rectOf(Board.id.child("panel")).?;
    try testing.expectEqual(@as(f32, 400), panel.x);
    try testing.expectEqual(@as(f32, 300), panel.y);
    _ = try driver.pressKeys(&app, Board.declare, &.{.enter});
    try testing.expectEqual(@as(u32, 1), app.renamed);
    _ = try driver.frame(&app, Board.declare, &.{});
    try testing.expect(fixture.ui.focused(Board.region));
}

const DrawnMenu = struct {
    const anchor: zui.Id = .of("drawn");
    const id: zui.Id = .of("drawn.menu");
    open: bool = false,

    fn declare(app: *DrawnMenu, ui: *DrawingUi) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(40) } });
        _ = drawing_widgets.button(ui, anchor, "Drawn", .{});
        if (drawing_widgets.menu(ui, id, anchor, &app.open, .{})) |drawn| {
            _ = drawn.item(ui, "One", .{});
            drawn.end(ui);
        }
        ui.close();
    }
};

fn scaleOf(frame: anytype) ?f32 {
    for (frame.commands()) |command| {
        if (command.payload == .transform_begin) return command.payload.transform_begin.scale[0];
    }
    return null;
}

test "a menu slides and grows in through popover_enter, and at once under reduced motion" {
    var fixture: Fixture(DrawingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: DrawnMenu = .{};
    _ = try driver.frame(&app, DrawnMenu.declare, &.{});
    _ = try driver.click(&app, DrawnMenu.declare, DrawnMenu.anchor);
    var frame = try driver.frame(&app, DrawnMenu.declare, &.{});
    const entering = frame.rectOf(DrawnMenu.id.child("panel")).?;
    try testing.expect(scaleOf(frame).? < 1);
    frame = try waitFor(driver, &app, DrawnMenu.declare, drawing_tokens.motion.popover_enter.duration + 0.1);
    frame = try driver.frame(&app, DrawnMenu.declare, &.{});
    const entered = frame.rectOf(DrawnMenu.id.child("panel")).?;
    try testing.expect(entering.y < entered.y);
    try testing.expectEqual(@as(?f32, null), scaleOf(frame));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.pressKeys(&app, DrawnMenu.declare, &.{.escape});
    _ = try driver.frame(&app, DrawnMenu.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = try driver.click(&app, DrawnMenu.declare, DrawnMenu.anchor);
    frame = try driver.frame(&app, DrawnMenu.declare, &.{});
    try testing.expectEqual(entered, frame.rectOf(DrawnMenu.id.child("panel")).?);
    try testing.expectEqual(@as(?f32, null), scaleOf(frame));
}

const Pinnable = struct {
    const anchor: zui.Id = .of("filters");
    const id: zui.Id = .of("filters.panel");
    const inside: zui.Id = .of("filters.unread");
    const page: zui.Id = .of("page_button");

    open: bool = false,
    pinned: bool = false,
    position: [2]f32 = .{ 300, 200 },
    placement: zui_widgets.Placement = .below,
    unread: bool = false,
    page_clicks: u32 = 0,

    fn declare(app: *Pinnable, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        if (widgets.button(ui, page, "Page", .{})) app.page_clicks += 1;
        ui.open(.{ .id = anchor, .focusable = true, .floating = .{ .attach_to = .root, .offset = app.position }, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(30) } } });
        ui.close();
        if (widgets.popover(ui, id, anchor, &app.open, .{ .placement = app.placement, .pinned = app.pinned, .label = "Filters" })) |panel| {
            _ = widgets.checkbox(ui, inside, "Unread only", &app.unread, .{});
            ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(200), .height = .fixed(100) } } });
            panel.end(ui);
        }
        ui.close();
    }
};

test "a popover opens on its side of the anchor and flips to the opposite one at each edge of the window" {
    const Case = struct { position: [2]f32, placement: zui_widgets.Placement, expect: enum { below, above, left, right } };
    const cases = [_]Case{
        .{ .position = .{ 300, 200 }, .placement = .below, .expect = .below },
        .{ .position = .{ 300, 540 }, .placement = .below, .expect = .above },
        .{ .position = .{ 300, 20 }, .placement = .above, .expect = .below },
        .{ .position = .{ 680, 200 }, .placement = .trailing, .expect = .left },
        .{ .position = .{ 20, 200 }, .placement = .leading, .expect = .right },
    };
    for (cases) |case| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Pinnable = .{ .position = case.position, .placement = case.placement, .open = true };
        try reducedMotion(driver, &app, Pinnable.declare);
        for (0..2) |_| {
            const frame = try driver.frame(&app, Pinnable.declare, &.{});
            const panel = frame.rectOf(Pinnable.id.child("panel")).?;
            const anchor = frame.rectOf(Pinnable.anchor).?;
            switch (case.expect) {
                .below => try testing.expect(panel.y >= anchor.y + anchor.height),
                .above => try testing.expect(panel.y + panel.height <= anchor.y),
                .left => try testing.expect(panel.x + panel.width <= anchor.x),
                .right => try testing.expect(panel.x >= anchor.x + anchor.width),
            }
            try testing.expect(panel.x >= 0 and panel.y >= 0 and panel.x + panel.width <= 800 and panel.y + panel.height <= 600);
        }
    }
}

test "a popover near the window's side moves along it to stay inside" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Pinnable = .{ .position = .{ 740, 200 }, .open = true };
    try reducedMotion(driver, &app, Pinnable.declare);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    const frame = try driver.frame(&app, Pinnable.declare, &.{});
    const panel = frame.rectOf(Pinnable.id.child("panel")).?;
    try testing.expect(panel.x + panel.width <= 800 - 8 + 0.01);
    try testing.expect(panel.y >= 230);
    try testing.expect(panel.width <= 360);
}

test "Escape, a click outside and a dismiss action close a popover and give focus back to its anchor" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Pinnable = .{};
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    _ = try driver.click(&app, Pinnable.declare, Pinnable.anchor);
    try testing.expect(app.open);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    _ = try driver.click(&app, Pinnable.declare, Pinnable.inside);
    try testing.expect(app.unread);
    _ = try driver.pressKeys(&app, Pinnable.declare, &.{.escape});
    try testing.expect(!app.open);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    try testing.expect(fixture.ui.focused(Pinnable.anchor));

    _ = try driver.click(&app, Pinnable.declare, Pinnable.anchor);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    _ = try driver.click(&app, Pinnable.declare, Pinnable.page);
    try testing.expect(!app.open);
    try testing.expectEqual(@as(u32, 0), app.page_clicks);

    _ = try driver.click(&app, Pinnable.declare, Pinnable.anchor);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    const frame = try driver.frame(&app, Pinnable.declare, &.{});
    const node = try nodeOf(frame, Pinnable.id.child("panel"));
    try testing.expectEqual(zui.SemanticRole.dialog, node.role);
    try testing.expectEqualStrings("Filters", node.label);
    _ = try driver.action(&app, Pinnable.declare, Pinnable.id.child("panel"), .dismiss);
    try testing.expect(!app.open);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    try testing.expect(fixture.ui.focused(Pinnable.anchor));
}

test "a pinned popover stays open while the page beneath it takes clicks, and its anchor closes it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Pinnable = .{ .pinned = true };
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    _ = try driver.click(&app, Pinnable.declare, Pinnable.anchor);
    _ = try driver.frame(&app, Pinnable.declare, &.{});
    _ = try driver.click(&app, Pinnable.declare, Pinnable.page);
    try testing.expect(app.open);
    try testing.expectEqual(@as(u32, 1), app.page_clicks);
    _ = try driver.click(&app, Pinnable.declare, Pinnable.anchor);
    try testing.expect(!app.open);
}

const Booking = struct {
    const book: zui.Id = .of("book");
    const id: zui.Id = .of("confirm");
    const cancel: zui.Id = .of("confirm.cancel");
    const confirm: zui.Id = .of("confirm.book");

    open: bool = false,
    dismissible: bool = true,
    booked: u32 = 0,

    fn declare(app: *Booking, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(40), .child_gap = 20 } });
        _ = widgets.button(ui, .of("before"), "Before", .{});
        if (widgets.button(ui, book, "Book", .{})) app.open = true;
        if (widgets.dialog(ui, id, &app.open, .{ .title = "Book this cabin?", .description = "Three nights from Friday.", .dismissible = app.dismissible, .initial_focus = confirm })) |dialog| {
            dialog.actions(ui);
            if (widgets.button(ui, cancel, "Cancel", .{ .variant = .secondary })) app.open = false;
            if (widgets.button(ui, confirm, "Book", .{})) {
                app.booked += 1;
                app.open = false;
            }
            ui.close();
            dialog.end(ui);
        }
        ui.close();
    }
};

test "a dialog over the scrim focuses its initial element, keeps Tab inside, and gives focus back to its opener" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Booking = .{};
    _ = try driver.frame(&app, Booking.declare, &.{});
    _ = try driver.focus(&app, Booking.declare, Booking.book);
    _ = try driver.pressKeys(&app, Booking.declare, &.{.enter});
    try testing.expect(app.open);
    var frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expect(fixture.ui.focused(Booking.confirm));
    const node = try nodeOf(frame, Booking.id.child("panel"));
    try testing.expectEqual(zui.SemanticRole.dialog, node.role);
    try testing.expectEqualStrings("Book this cabin?", node.label);
    const scrim = frame.rectOf(Booking.id.child("scrim")).?;
    try testing.expectEqual(zui.Rect{ .x = 0, .y = 0, .width = 800, .height = 600 }, scrim);
    const panel = frame.rectOf(Booking.id.child("panel")).?;
    try testing.expectEqual(@as(f32, 480), panel.width);
    try testing.expectEqual(tokens.text_styles.get(.headline).size, textCommand(frame, "Book this cabin?").?.payload.text.style.size);
    try testing.expectEqual(color(.on_surface_muted), textCommand(frame, "Three nights from Friday.").?.payload.text.style.color);
    const cancel = frame.rectOf(Booking.cancel).?;
    const confirm = frame.rectOf(Booking.confirm).?;
    try testing.expect(cancel.x < confirm.x);
    try testing.expect(confirm.x + confirm.width > panel.x + panel.width - tokens.space(.xl) - 1);

    for (0..6) |_| {
        _ = try driver.pressKeys(&app, Booking.declare, &.{.tab});
        const focus = fixture.ui.focusedId();
        try testing.expect(focus.eql(Booking.cancel) or focus.eql(Booking.confirm) or focus.eql(Booking.id.child("close")));
    }
    _ = try driver.click(&app, Booking.declare, Booking.confirm);
    try testing.expectEqual(@as(u32, 1), app.booked);
    frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Booking.id.child("panel")));
    _ = try driver.frame(&app, Booking.declare, &.{});
    try testing.expect(fixture.ui.focused(Booking.book));
}

test "a dismissible dialog closes by Escape, its scrim, its close button and a dismiss action; one that is not stays" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Booking = .{};
    _ = try driver.frame(&app, Booking.declare, &.{});
    const closers = [_]enum { escape, scrim, close, dismiss }{ .escape, .scrim, .close, .dismiss };
    for (closers) |closer| {
        _ = try driver.click(&app, Booking.declare, Booking.book);
        _ = try driver.frame(&app, Booking.declare, &.{});
        switch (closer) {
            .escape => _ = try driver.pressKeys(&app, Booking.declare, &.{.escape}),
            .scrim => _ = try driver.clickAt(&app, Booking.declare, Booking.id.child("scrim"), .{ 0.02, 0.02 }),
            .close => _ = try driver.click(&app, Booking.declare, Booking.id.child("close")),
            .dismiss => _ = try driver.action(&app, Booking.declare, Booking.id.child("panel"), .dismiss),
        }
        try testing.expect(!app.open);
        _ = try driver.frame(&app, Booking.declare, &.{});
        try testing.expect(fixture.ui.focused(Booking.book));
    }
    try testing.expectEqual(@as(u32, 0), app.booked);

    app.dismissible = false;
    _ = try driver.click(&app, Booking.declare, Booking.book);
    var frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Booking.id.child("close")));
    try testing.expect(!(try nodeOf(frame, Booking.id.child("panel"))).actions.contains(.dismiss));
    _ = try driver.pressKeys(&app, Booking.declare, &.{.escape});
    _ = try driver.clickAt(&app, Booking.declare, Booking.id.child("scrim"), .{ 0.02, 0.02 });
    frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expect(app.open);
    try testing.expect(frame.rectOf(Booking.id.child("panel")) != null);
}

const Opener = enum { nothing, mouse, key, touch };

fn openBooking(driver: anytype, app: *Booking, opener: Opener) !void {
    switch (opener) {
        .nothing => app.open = true,
        .mouse => _ = try driver.click(app, Booking.declare, Booking.book),
        .key => {
            _ = try driver.focus(app, Booking.declare, Booking.book);
            _ = try driver.pressKeys(app, Booking.declare, &.{.enter});
        },
        .touch => _ = try driver.tap(app, Booking.declare, Booking.book),
    }
    try testing.expect(app.open);
}

fn expectCentredAndFitting(frame: anytype, window: [2]f32) !void {
    const panel = frame.rectOf(Booking.id.child("panel")).?;
    try testing.expectEqual(@min(480, window[0] - 2 * tokens.space(.xl)), panel.width);
    try testing.expectApproxEqAbs(window[0] / 2, panel.x + panel.width / 2, 0.5);
    try testing.expectApproxEqAbs(window[1] / 2, panel.y + panel.height / 2, 0.5);
}

fn expectSheet(frame: anytype, window: [2]f32) !void {
    const panel = frame.rectOf(Booking.id.child("panel")).?;
    try testing.expectEqual(window[0], panel.width);
    try testing.expectEqual(window[1], panel.y + panel.height);
}

test "a dialog in a 360 unit window is centred and fits when a mouse, a key or nothing opened it, and a sheet when a touch did" {
    for ([_]Opener{ .nothing, .mouse, .key, .touch }) |opener| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.viewport = .{ 360, 640 };
        var app: Booking = .{};
        try reducedMotion(driver, &app, Booking.declare);
        try openBooking(driver, &app, opener);
        const frame = try driver.frame(&app, Booking.declare, &.{});
        if (opener == .touch) try expectSheet(frame, driver.viewport) else try expectCentredAndFitting(frame, driver.viewport);
    }
}

test "a touch in a wide window opens a centred dialog, and the next one opens by the window it finds" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Booking = .{};
    try reducedMotion(driver, &app, Booking.declare);
    try openBooking(driver, &app, .touch);
    try expectCentredAndFitting(try driver.frame(&app, Booking.declare, &.{}), driver.viewport);

    _ = try driver.pressKeys(&app, Booking.declare, &.{.escape});
    try testing.expect(!app.open);
    _ = try driver.frame(&app, Booking.declare, &.{});
    driver.viewport = .{ 360, 640 };
    try openBooking(driver, &app, .touch);
    try expectSheet(try driver.frame(&app, Booking.declare, &.{}), driver.viewport);
}

test "a dialog keeps its form while its window is resized across 600 units, in both directions" {
    const crossings = [_]struct { opener: Opener, opened_at: f32, crosses_to: f32 }{
        .{ .opener = .touch, .opened_at = 360, .crosses_to = 800 },
        .{ .opener = .mouse, .opened_at = 800, .crosses_to = 360 },
        .{ .opener = .mouse, .opened_at = 360, .crosses_to = 800 },
        .{ .opener = .touch, .opened_at = 800, .crosses_to = 360 },
    };
    for (crossings) |crossing| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        const is_sheet = crossing.opener == .touch and crossing.opened_at < 600;
        driver.viewport = .{ crossing.opened_at, 640 };
        var app: Booking = .{};
        try reducedMotion(driver, &app, Booking.declare);
        try openBooking(driver, &app, crossing.opener);
        for ([_]f32{ crossing.opened_at, crossing.crosses_to, crossing.opened_at, crossing.crosses_to }) |width| {
            driver.viewport = .{ width, 640 };
            _ = try driver.frame(&app, Booking.declare, &.{});
            const frame = try driver.frame(&app, Booking.declare, &.{});
            if (is_sheet) try expectSheet(frame, driver.viewport) else try expectCentredAndFitting(frame, driver.viewport);
        }
    }
}

test "a dismissed dialog fades out in the form it had, even where the window was resized as it closed" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.viewport = .{ 360, 640 };
    var app: Booking = .{};
    try reducedMotion(driver, &app, Booking.declare);
    try openBooking(driver, &app, .touch);
    _ = try driver.frame(&app, Booking.declare, &.{});
    driver.viewport = .{ 800, 640 };
    const closing = try driver.action(&app, Booking.declare, Booking.id.child("panel"), .dismiss);
    try testing.expect(!app.open);
    try expectSheet(closing, driver.viewport);
}

test "a dialog's scrim fades in through dialog_enter, and at once under reduced motion" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Booking = .{};
    _ = try driver.frame(&app, Booking.declare, &.{});
    const scrim = color(.scrim);
    _ = try driver.click(&app, Booking.declare, Booking.book);
    var frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expectEqual(0, rectangles(frame, scrim));
    frame = try waitFor(driver, &app, Booking.declare, tokens.motion.dialog_enter.duration + 0.1);
    frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expectEqual(1, rectangles(frame, scrim));

    _ = try driver.pressKeys(&app, Booking.declare, &.{.escape});
    try reducedMotion(driver, &app, Booking.declare);
    _ = try driver.click(&app, Booking.declare, Booking.book);
    frame = try driver.frame(&app, Booking.declare, &.{});
    try testing.expectEqual(1, rectangles(frame, scrim));
}

const Notices = struct {
    const id: zui.Id = .of("notices");
    storage: [4]zui_widgets.ToastEntry = undefined,
    queue: zui_widgets.ToastQueue = undefined,
    undone: ?u32 = null,

    fn init(app: *Notices) void {
        app.queue = .init(&app.storage);
    }

    fn declare(app: *Notices, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        _ = widgets.button(ui, .of("page"), "Page", .{});
        ui.close();
        if (widgets.toasts(ui, id, &app.queue)) |tag| app.undone = tag;
    }

    fn toast(key: u32) zui.Id {
        return id.indexedChild("toast", key);
    }
};

test "toasts show the oldest three, the newest in front, each leaving after five seconds, and an idle app asks for a frame only then" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Notices = .{};
    app.init();
    for ([_][]const u8{ "One", "Two", "Three", "Four" }) |message| try testing.expect(app.queue.push(.{ .message = message }));
    try testing.expect(!app.queue.push(.{ .message = "Five" }));
    try testing.expectEqual(4, app.queue.waiting().len);

    try reducedMotion(driver, &app, Notices.declare);
    const shown_at = driver.now;
    var frame = try driver.frame(&app, Notices.declare, &.{});
    for (0..3) |key| try testing.expect(frame.rectOf(Notices.toast(@intCast(key))) != null);
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Notices.toast(3)));
    const newest = frame.rectOf(Notices.toast(2)).?;
    const oldest = frame.rectOf(Notices.toast(0)).?;
    try testing.expect(oldest.y < newest.y);
    try testing.expect(newest.y + newest.height <= 600 - tokens.space(.xl) + 0.01);
    try testing.expectEqual(3, rectangles(frame, color(.surface_inverse)));
    try testing.expectEqual(color(.on_surface_inverse), textCommand(frame, "Three").?.payload.text.style.color);
    const node = try nodeOf(frame, Notices.toast(2));
    try testing.expectEqual(zui.SemanticRole.status, node.role);
    try testing.expectEqualStrings("Three", node.label);
    try expectFrameAt(&fixture.ui, shown_at.addSeconds(5));

    frame = try waitFor(driver, &app, Notices.declare, 4.5);
    try testing.expect(frame.rectOf(Notices.toast(0)) != null);
    _ = try waitFor(driver, &app, Notices.declare, 0.6);
    frame = try driver.frame(&app, Notices.declare, &.{});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Notices.toast(0)));
    try testing.expect(frame.rectOf(Notices.toast(3)) != null);
    try testing.expectEqual(1, app.queue.waiting().len);
}

test "a toast waits while the pointer is over it, and its action returns its tag and takes it away" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Notices = .{};
    app.init();
    _ = app.queue.push(.{ .message = "Booking confirmed", .action = "Undo", .tone = .success, .tag = 42 });
    try reducedMotion(driver, &app, Notices.declare);
    _ = try driver.frame(&app, Notices.declare, &.{});
    _ = try driver.hover(&app, Notices.declare, Notices.toast(0));
    var frame = try waitFor(driver, &app, Notices.declare, 6);
    try testing.expect(frame.rectOf(Notices.toast(0)) != null);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    _ = try moveTo(driver, &app, Notices.declare, .{ 10, 10 });
    frame = try waitFor(driver, &app, Notices.declare, 4);
    try testing.expect(frame.rectOf(Notices.toast(0)) != null);

    _ = try driver.click(&app, Notices.declare, Notices.toast(0).child("action"));
    try testing.expectEqual(@as(?u32, 42), app.undone);
    frame = try driver.frame(&app, Notices.declare, &.{});
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(Notices.toast(0)));
    try testing.expectEqual(0, app.queue.waiting().len);
}

test "Escape on a toast's action or a dismiss action takes it away, and a long message is cut at a character" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Notices = .{};
    app.init();
    _ = app.queue.push(.{ .message = "Saved", .action = "View" });
    _ = app.queue.push(.{ .message = "é" ** 100 });
    try testing.expectEqual(160, app.queue.waiting()[1].message().len);
    _ = try driver.frame(&app, Notices.declare, &.{});
    _ = try driver.focus(&app, Notices.declare, Notices.toast(0).child("action"));
    _ = try driver.pressKeys(&app, Notices.declare, &.{.escape});
    _ = try driver.frame(&app, Notices.declare, &.{});
    try testing.expectEqual(1, app.queue.waiting().len);
    _ = try driver.action(&app, Notices.declare, Notices.toast(1), .dismiss);
    _ = try driver.frame(&app, Notices.declare, &.{});
    try testing.expectEqual(0, app.queue.waiting().len);
    try testing.expectEqual(@as(?u32, null), app.undone);
}

const GhostNotices = struct {
    storage: [2]zui_widgets.ToastEntry = undefined,
    queue: zui_widgets.ToastQueue = undefined,

    fn declare(app: *GhostNotices, ui: *GhostUi) void {
        _ = ghost_widgets.toasts(ui, .of("ghosts"), &app.queue);
    }
};

test "a toast that leaves fades out through toast_exit where the context keeps ghosts, and at once under reduced motion" {
    var fixture: Fixture(GhostUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: GhostNotices = .{};
    app.queue = .init(&app.storage);
    const panel = ghost_tokens.colors.get(.idle).get(.surface_inverse);
    _ = app.queue.push(.{ .message = "Leaving" });
    _ = try driver.frame(&app, GhostNotices.declare, &.{});
    _ = try waitFor(driver, &app, GhostNotices.declare, 5.1);
    var frame = try driver.frame(&app, GhostNotices.declare, &.{});
    try testing.expectEqual(0, app.queue.waiting().len);
    var ghosts: usize = 0;
    for (frame.commands()) |command| {
        const drawn = if (command.payload == .rectangle) command.payload.rectangle.color else continue;
        if (drawn.r == panel.r and drawn.g == panel.g and drawn.b == panel.b) ghosts += 1;
    }
    try testing.expectEqual(1, ghosts);
    frame = try waitFor(driver, &app, GhostNotices.declare, ghost_tokens.motion.toast_exit.duration + 0.1);
    try testing.expectEqual(0, frame.commands().len);

    _ = try driver.frame(&app, GhostNotices.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    _ = app.queue.push(.{ .message = "Leaving at once" });
    _ = try driver.frame(&app, GhostNotices.declare, &.{});
    _ = try waitFor(driver, &app, GhostNotices.declare, 5.1);
    frame = try driver.frame(&app, GhostNotices.declare, &.{});
    try testing.expectEqual(0, frame.commands().len);
}

const Preferences = struct {
    const Inner = enum { dropdowns, menu, context_menu, popover, tooltip, dialog, slider, controls };
    const anchor: zui.Id = .of("preferences");
    const id: zui.Id = .of("preferences.popover");
    const panel: zui.Id = id.child("panel");
    const theme: zui.Id = .of("preferences.theme");
    const density: zui.Id = .of("preferences.density");
    const opener: zui.Id = .of("preferences.opener");
    const inner_id: zui.Id = .of("preferences.inner");

    inner: Inner = .dropdowns,
    open: bool = true,
    inner_open: bool = false,
    theme_choice: usize = 0,
    density_choice: usize = 0,
    volume: f32 = 0.5,

    fn declare(app: *Preferences, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(40) } });
        _ = widgets.button(ui, anchor, "Preferences", .{});
        if (widgets.popover(ui, id, anchor, &app.open, .{ .label = "Preferences" })) |preferences| {
            _ = widgets.dropdown(ui, theme, &app.theme_choice, &.{ "Dark", "Light", "System" }, .{ .label = "Theme" });
            _ = widgets.dropdown(ui, density, &app.density_choice, &.{ "Compact", "Comfortable" }, .{ .label = "Density" });
            app.declareInner(ui);
            preferences.end(ui);
        }
        ui.close();
    }

    fn declareInner(app: *Preferences, ui: *Ui) void {
        switch (app.inner) {
            .dropdowns => {},
            .menu, .context_menu => {
                _ = widgets.button(ui, opener, "More", .{});
                const opened = if (app.inner == .menu)
                    widgets.menu(ui, inner_id, opener, &app.inner_open, .{ .label = "More" })
                else
                    widgets.contextMenu(ui, inner_id, opener, &app.inner_open, .{ .label = "More" });
                if (opened) |more| {
                    _ = more.item(ui, "Reset", .{});
                    more.end(ui);
                }
            },
            .popover => {
                _ = widgets.button(ui, opener, "Advanced", .{});
                if (widgets.popover(ui, inner_id, opener, &app.inner_open, .{ .label = "Advanced" })) |advanced| {
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(40) } } });
                    advanced.end(ui);
                }
            },
            .tooltip => {
                _ = widgets.button(ui, opener, "Reset", .{});
                widgets.tooltip(ui, opener, "Reset every preference", .{});
            },
            .dialog => {
                if (widgets.button(ui, opener, "Reset", .{})) app.inner_open = true;
                if (widgets.dialog(ui, inner_id, &app.inner_open, .{ .title = "Reset every preference?" })) |confirm| confirm.end(ui);
            },
            .slider => _ = widgets.slider(ui, opener, &app.volume, .{ .label = "Volume" }),
            .controls => {
                _ = widgets.toggle(ui, opener, "Keep open", &app.inner_open, .{});
                _ = widgets.slider(ui, .of("preferences.steps"), &app.volume, .{ .step = 0.25, .ticks = true, .label = "Steps" });
                widgets.spinner(ui, .of("preferences.saving"), .{});
                widgets.avatar(ui, .of("preferences.owner"), .{ .name = "Ana Ribeiro", .presence = .online });
            },
        }
    }

    fn option(dropdown_id: zui.Id, index: usize) zui.Id {
        return dropdown_id.indexedChild("option", index);
    }
};

fn firstPaintOf(frame: anytype, element_id: zui.Id) ?usize {
    for (frame.commands(), 0..) |command, index| {
        if (command.id == element_id.hash) return index;
    }
    return null;
}

fn lastPaintOf(frame: anytype, element_id: zui.Id) ?usize {
    var last: ?usize = null;
    for (frame.commands(), 0..) |command, index| {
        if (command.id == element_id.hash) last = index;
    }
    return last;
}

fn indexOfText(frame: anytype, content: []const u8) ?usize {
    for (frame.commands(), 0..) |command, index| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return index;
    }
    return null;
}

fn lastTextPaint(frame: anytype) usize {
    var last: usize = 0;
    for (frame.commands(), 0..) |command, index| {
        if (command.payload == .text) last = index;
    }
    return last;
}

test "a dropdown opened inside a popover paints its list above the triggers after it, and a click on one closes the list" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Preferences = .{};
    try reducedMotion(driver, &app, Preferences.declare);
    _ = try driver.frame(&app, Preferences.declare, &.{});
    _ = try driver.click(&app, Preferences.declare, Preferences.theme);
    const frame = try driver.frame(&app, Preferences.declare, &.{});
    try testing.expect(frame.rectOf(Preferences.option(Preferences.theme, 1)) != null);
    try testing.expect(indexOfText(frame, "Light").? > indexOfText(frame, "Compact").?);
    try testing.expect(firstPaintOf(frame, Preferences.theme.child("popup")).? > lastPaintOf(frame, Preferences.panel).?);

    _ = try driver.click(&app, Preferences.declare, Preferences.density);
    const closed = try driver.frame(&app, Preferences.declare, &.{});
    try testing.expect(app.open);
    try testing.expectEqual(null, closed.rectOf(Preferences.option(Preferences.theme, 1)));
    try testing.expectEqual(null, closed.rectOf(Preferences.option(Preferences.density, 1)));
    try testing.expectEqual(0, app.density_choice);
}

test "every overlay opened inside a popover floats above it, and a click on the popover beneath closes it" {
    const cases = [_]Preferences.Inner{ .menu, .context_menu, .popover, .tooltip, .dialog, .slider };
    for (cases) |inner| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Preferences = .{ .inner = inner };
        try reducedMotion(driver, &app, Preferences.declare);
        _ = try driver.frame(&app, Preferences.declare, &.{});
        const opener = (try driver.frame(&app, Preferences.declare, &.{})).rectOf(Preferences.opener).?;
        const center: [2]f32 = .{ opener.x + opener.width / 2, opener.y + opener.height / 2 };
        switch (inner) {
            .context_menu => _ = try rightClick(driver, &app, Preferences.declare, center),
            .tooltip => {
                _ = try moveTo(driver, &app, Preferences.declare, center);
                _ = try waitFor(driver, &app, Preferences.declare, 0.6);
            },
            .slider => _ = try driver.frame(&app, Preferences.declare, &.{
                .{ .pointer_move = .{ .pointer = mouse(driver, center) } },
                .{ .pointer_down = .{ .pointer = mouse(driver, center) } },
            }),
            else => _ = try driver.click(&app, Preferences.declare, Preferences.opener),
        }
        const frame = try driver.frame(&app, Preferences.declare, &.{});
        const beneath = lastPaintOf(frame, Preferences.panel).?;
        const above = switch (inner) {
            .menu, .context_menu, .popover, .dialog => firstPaintOf(frame, Preferences.inner_id.child("panel")).?,
            .tooltip => firstPaintOf(frame, Preferences.opener.child("tooltip")).?,
            .slider => lastTextPaint(frame),
            .dropdowns, .controls => unreachable,
        };
        if (above <= beneath) {
            std.debug.print("{t} paints at command {d}, before the end of the popover it opened in at {d}\n", .{ inner, above, beneath });
            return error.TestUnexpectedResult;
        }
        if (inner == .tooltip or inner == .slider) continue;
        try testing.expect(app.inner_open);
        _ = try driver.click(&app, Preferences.declare, Preferences.theme);
        const closed = try driver.frame(&app, Preferences.declare, &.{});
        try testing.expect(!app.inner_open);
        try testing.expect(app.open);
        try testing.expectEqual(null, closed.rectOf(Preferences.option(Preferences.theme, 1)));
    }
}

const IsolatedCard = struct {
    const delete: zui.Id = .of("card.delete");
    const dialog_id: zui.Id = .of("card.confirm");
    const sibling: zui.Id = .of("card.sibling");

    open: bool = false,
    sibling_clicks: u32 = 0,

    fn declare(app: *IsolatedCard, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(40), .child_gap = 20 } });
        ui.open(.{ .isolate = true, .layout = .{ .padding = .all(8) } });
        if (widgets.button(ui, delete, "Delete", .{})) app.open = true;
        if (widgets.dialog(ui, dialog_id, &app.open, .{ .title = "Delete this photo?" })) |confirm| confirm.end(ui);
        ui.close();
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .grow } } });
        if (widgets.button(ui, sibling, "Next photo", .{})) app.sibling_clicks += 1;
        ui.close();
        ui.close();
    }
};

test "a dialog declared inside an isolated card paints and is hit above the card's siblings" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: IsolatedCard = .{};
    try reducedMotion(driver, &app, IsolatedCard.declare);
    _ = try driver.click(&app, IsolatedCard.declare, IsolatedCard.delete);
    try testing.expect(app.open);
    const frame = try driver.frame(&app, IsolatedCard.declare, &.{});
    try testing.expect(firstPaintOf(frame, IsolatedCard.dialog_id.child("scrim")).? > lastPaintOf(frame, IsolatedCard.sibling).?);
    try testing.expect(firstPaintOf(frame, IsolatedCard.dialog_id.child("panel")).? > lastPaintOf(frame, IsolatedCard.sibling).?);

    _ = try driver.click(&app, IsolatedCard.declare, IsolatedCard.sibling);
    try testing.expect(!app.open);
    try testing.expectEqual(0, app.sibling_clicks);
}

const NestedDialogs = struct {
    const outer_id: zui.Id = .of("discard");
    const inner_id: zui.Id = .of("discard.why");
    const explain: zui.Id = .of("discard.explain");
    const keep: zui.Id = .of("discard.keep");

    outer_open: bool = true,
    inner_open: bool = false,
    kept: u32 = 0,

    fn declare(app: *NestedDialogs, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        if (widgets.dialog(ui, outer_id, &app.outer_open, .{ .title = "Discard the draft?" })) |outer| {
            ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(120) } } });
            outer.actions(ui);
            if (widgets.button(ui, explain, "Why?", .{ .variant = .secondary })) app.inner_open = true;
            if (widgets.button(ui, keep, "Keep", .{})) app.kept += 1;
            ui.close();
            if (widgets.dialog(ui, inner_id, &app.inner_open, .{ .title = "Drafts older than a week are discarded." })) |inner| inner.end(ui);
            outer.end(ui);
        }
        ui.close();
    }
};

test "a dialog opened from a dialog paints and is hit above it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: NestedDialogs = .{};
    try reducedMotion(driver, &app, NestedDialogs.declare);
    _ = try driver.frame(&app, NestedDialogs.declare, &.{});
    _ = try driver.click(&app, NestedDialogs.declare, NestedDialogs.explain);
    try testing.expect(app.inner_open);
    const frame = try driver.frame(&app, NestedDialogs.declare, &.{});
    const outer_end = lastPaintOf(frame, NestedDialogs.keep).?;
    try testing.expect(firstPaintOf(frame, NestedDialogs.inner_id.child("scrim")).? > outer_end);
    try testing.expect(firstPaintOf(frame, NestedDialogs.inner_id.child("panel")).? > outer_end);
    const inner_panel = frame.rectOf(NestedDialogs.inner_id.child("panel")).?;
    const keep = frame.rectOf(NestedDialogs.keep).?;
    try testing.expect(keep.y + keep.height / 2 > inner_panel.y + inner_panel.height);

    _ = try driver.click(&app, NestedDialogs.declare, NestedDialogs.keep);
    try testing.expect(!app.inner_open);
    try testing.expect(app.outer_open);
    try testing.expectEqual(0, app.kept);
}

test "the parts floating within the controls inside a popover paint above it" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Preferences = .{ .inner = .controls };
    try reducedMotion(driver, &app, Preferences.declare);
    const frame = try driver.frame(&app, Preferences.declare, &.{});
    const panel = frame.rectOf(Preferences.panel).?;
    const beneath = firstPaintOf(frame, Preferences.panel).?;
    for (frame.commands()[0..beneath]) |command| {
        if (command.payload == .clip_begin or command.payload == .clip_end) continue;
        const bounds = command.bounds;
        const overlaps = bounds.x < panel.x + panel.width and panel.x < bounds.x + bounds.width and bounds.y < panel.y + panel.height and panel.y < bounds.y + bounds.height;
        if (overlaps) {
            std.debug.print("a {t} at {any} paints before the popover's first command, {d}\n", .{ command.payload, bounds, beneath });
            return error.TestUnexpectedResult;
        }
    }
}

test "a dialog's close button sits at its trailing top corner, the left one right to left" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Booking = .{ .open = true };
    try reducedMotion(driver, &app, Booking.declare);
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        _ = try driver.frame(&app, Booking.declare, &.{.{ .environment = .{ .direction = direction } }});
        const frame = try driver.frame(&app, Booking.declare, &.{});
        const panel = frame.rectOf(Booking.id.child("panel")).?;
        const close = frame.rectOf(Booking.id.child("close")).?;
        try testing.expect(close.y < panel.y + panel.height / 4);
        const middle = panel.x + panel.width / 2;
        switch (direction) {
            .left_to_right => try testing.expect(close.x > middle),
            .right_to_left => try testing.expect(close.x + close.width < middle),
        }
    }
}

const Opened = struct {
    const opener: zui.Id = .of("opener");
    const id: zui.Id = .of("opened");
    const Kind = enum { menu, dropdown, popover };

    kind: Kind,
    /// From the start side, so right to left it is from the right.
    position: [2]f32,
    placement: zui_widgets.Placement = .below,
    open: bool = true,
    choice: usize = 0,

    fn declare(app: *Opened, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        switch (app.kind) {
            .menu => {
                app.declareOpener(ui);
                if (widgets.menu(ui, id, opener, &app.open, .{ .label = "File" })) |file| {
                    _ = file.item(ui, "Open", .{});
                    _ = file.item(ui, "Publish", .{});
                    file.end(ui);
                }
            },
            .popover => {
                app.declareOpener(ui);
                if (widgets.popover(ui, id, opener, &app.open, .{ .placement = app.placement, .label = "Filters" })) |filters| {
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(200), .height = .fixed(100) } } });
                    filters.end(ui);
                }
            },
            .dropdown => {
                ui.open(.{ .floating = .{ .attach_to = .root, .offset = app.position } });
                _ = widgets.dropdown(ui, opener, &app.choice, &.{ "Short", "A much longer option than the field" }, .{ .label = "Density", .width = .fixed(60) });
                ui.close();
            },
        }
        ui.close();
    }

    fn declareOpener(app: *Opened, ui: *Ui) void {
        ui.open(.{ .id = opener, .focusable = true, .floating = .{ .attach_to = .root, .offset = app.position }, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(30) } } });
        ui.close();
    }

    fn panel(kind: Kind) zui.Id {
        return switch (kind) {
            .menu, .popover => id.child("panel"),
            .dropdown => opener.child("popup"),
        };
    }

    fn opened(driver: anytype, app: *Opened, direction: zui.ReadingDirection) !*const Ui.Frame {
        _ = try driver.frame(app, declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
        if (app.kind == .dropdown) _ = try driver.click(app, declare, opener);
        _ = try driver.frame(app, declare, &.{});
        return driver.frame(app, declare, &.{});
    }
};

test "a menu, a dropdown's list and a popover open below their opener from its left corner, and right to left from its right" {
    for (std.enums.values(Opened.Kind)) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        errdefer std.debug.print("{t} {t}\n", .{ kind, direction });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: Opened = .{ .kind = kind, .position = .{ 300, 200 } };
        const frame = try Opened.opened(&fixture.driver, &app, direction);
        const panel = frame.rectOf(Opened.panel(kind)).?;
        const opener = frame.rectOf(Opened.opener).?;
        try testing.expect(panel.y >= opener.y + opener.height);
        try testing.expect(panel.width > opener.width);
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(opener.x, panel.x, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(opener.x + opener.width, panel.x + panel.width, 0.01),
        }
    };
}

test "a menu, a dropdown's list and a popover that would run off the window's side move along it to stay inside, in both directions" {
    for (std.enums.values(Opened.Kind)) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        errdefer std.debug.print("{t} {t}\n", .{ kind, direction });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: Opened = .{ .kind = kind, .position = .{ 750, 200 } };
        const frame = try Opened.opened(&fixture.driver, &app, direction);
        const panel = frame.rectOf(Opened.panel(kind)).?;
        const opener = frame.rectOf(Opened.opener).?;
        try testing.expect(panel.y >= opener.y + opener.height);
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(800 - 8, panel.x + panel.width, 0.01),
            .right_to_left => try testing.expectApproxEqAbs(8, panel.x, 0.01),
        }
    };
}

test "right to left, a popover's leading side is the right and its trailing side the left" {
    const cases = [_]struct { placement: zui_widgets.Placement, opens_right: bool }{
        .{ .placement = .leading, .opens_right = true },
        .{ .placement = .trailing, .opens_right = false },
    };
    for (cases) |case| {
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: Opened = .{ .kind = .popover, .position = .{ 360, 200 }, .placement = case.placement };
        const frame = try Opened.opened(&fixture.driver, &app, .right_to_left);
        const panel = frame.rectOf(Opened.panel(.popover)).?;
        const opener = frame.rectOf(Opened.opener).?;
        if (case.opens_right) {
            try testing.expect(panel.x >= opener.x + opener.width);
        } else {
            try testing.expect(panel.x + panel.width <= opener.x);
        }
    }
}

test "right to left, a context menu opens leftward from the pointer, and rightward where the left has no room" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Board = .{};
    _ = try driver.frame(&app, Board.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = .right_to_left } } });
    const cases = [_]struct { point: [2]f32, leftward: bool }{
        .{ .point = .{ 600, 120 }, .leftward = true },
        .{ .point = .{ 40, 120 }, .leftward = false },
    };
    for (cases) |case| {
        _ = try rightClick(driver, &app, Board.declare, case.point);
        for (0..2) |_| {
            const frame = try driver.frame(&app, Board.declare, &.{});
            const panel = frame.rectOf(Board.id.child("panel")).?;
            try testing.expectEqual(case.point[1], panel.y);
            try testing.expectEqual(case.point[0], if (case.leftward) panel.x + panel.width else panel.x);
        }
        _ = try driver.pressKeys(&app, Board.declare, &.{.escape});
    }
}

const MotionUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initMany(&.{ .transform, .shadow }) });
const motion_tokens = TokensIn(MotionUi, .{ .theme = .dark });
const motion_widgets: zui_widgets.Widgets(MotionUi, zui_widgets.DesignSkin(MotionUi)) = .{ .skin = .{ .tokens = &motion_tokens } };

const Growing = struct {
    const opener: zui.Id = .of("grower");
    const id: zui.Id = .of("grown");
    const Kind = enum { menu, popover, tooltip, dropdown, context_menu };

    kind: Kind,
    position: [2]f32 = .{ 360, 285 },
    placement: zui_widgets.Placement = .below,
    open: bool = false,
    choice: usize = 0,

    fn declare(app: *Growing, ui: *MotionUi) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        switch (app.kind) {
            .menu => {
                declareOpener(app, ui);
                if (motion_widgets.menu(ui, id, opener, &app.open, .{ .label = "File", .placement = app.placement })) |file| {
                    _ = file.item(ui, "Open", .{});
                    _ = file.item(ui, "Publish", .{});
                    file.end(ui);
                }
            },
            .popover => {
                declareOpener(app, ui);
                if (motion_widgets.popover(ui, id, opener, &app.open, .{ .placement = app.placement, .label = "Filters" })) |filters| {
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(200), .height = .fixed(100) } } });
                    filters.end(ui);
                }
            },
            .tooltip => {
                declareOpener(app, ui);
                motion_widgets.tooltip(ui, opener, "Copy a link", .{ .placement = app.placement });
            },
            .dropdown => {
                ui.open(.{ .floating = .{ .attach_to = .root, .offset = app.position } });
                _ = motion_widgets.dropdown(ui, opener, &app.choice, &.{ "Short", "A much longer option than the field" }, .{ .label = "Density", .width = .fixed(60) });
                ui.close();
            },
            .context_menu => {
                ui.open(.{ .id = opener, .focusable = true, .layout = .{ .sizing = .grow_both } });
                ui.close();
                if (motion_widgets.contextMenu(ui, id, opener, &app.open, .{ .label = "Board" })) |board| {
                    _ = board.item(ui, "Rename", .{});
                    _ = board.item(ui, "Duplicate", .{});
                    board.end(ui);
                }
            },
        }
        ui.close();
    }

    fn declareOpener(app: *Growing, ui: *MotionUi) void {
        ui.open(.{ .id = opener, .focusable = true, .floating = .{ .attach_to = .root, .offset = app.position }, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(30) } } });
        ui.close();
    }

    fn panel(kind: Kind) zui.Id {
        return switch (kind) {
            .menu, .popover, .context_menu => id.child("panel"),
            .tooltip => opener.child("tooltip"),
            .dropdown => opener.child("popup"),
        };
    }
};

const Growth = struct { bounds: zui.Rect, origin: [2]f32 };

fn growthOf(frame: *const MotionUi.Frame, panel: zui.Id) ?Growth {
    for (frame.commands()) |command| {
        if (command.id != panel.hash or command.payload != .transform_begin) continue;
        const transform = command.payload.transform_begin;
        if (transform.scale[0] == 1) continue;
        const bounds = command.bounds;
        return .{ .bounds = bounds, .origin = .{ bounds.x + transform.origin[0] * bounds.width, bounds.y + transform.origin[1] * bounds.height } };
    }
    return null;
}

/// The first frame that draws `panel` growing, and the frame once it has entered.
fn growthAndRest(driver: *zui_testing.Driver(MotionUi), app: *Growing, panel: zui.Id) !struct { growth: Growth, rest: zui.Rect } {
    var growth: ?Growth = null;
    for (0..4) |_| {
        growth = growthOf(try driver.frame(app, Growing.declare, &.{}), panel);
        if (growth != null) break;
    }
    _ = try waitFor(driver, app, Growing.declare, motion_tokens.motion.popover_enter.duration + 0.1);
    const rest = (try driver.frame(app, Growing.declare, &.{})).rectOf(panel).?;
    return .{ .growth = growth orelse return error.NeverGrew, .rest = rest };
}

const tolerance = 0.51;

/// The point on the panel's edge facing its anchor that the panel grows from:
/// `along` the anchor's side, where it starts in the reading direction or
/// at its middle.
fn expectGrowsFromEdgeFacing(anchor: zui.Rect, rest: zui.Rect, growth: Growth, direction: zui.ReadingDirection, centered: bool) !void {
    const bounds = growth.bounds;
    const origin = growth.origin;
    const vertical = rest.y >= anchor.y + anchor.height or rest.y + rest.height <= anchor.y;
    if (vertical) {
        const facing_edge = if (rest.y >= anchor.y + anchor.height) bounds.y else bounds.y + bounds.height;
        try testing.expectApproxEqAbs(facing_edge, origin[1], tolerance);
        const start_x = if (direction == .left_to_right) anchor.x else anchor.x + anchor.width;
        try testing.expectApproxEqAbs(if (centered) anchor.x + anchor.width / 2 else start_x, origin[0], tolerance);
    } else {
        const facing_edge = if (rest.x >= anchor.x + anchor.width) bounds.x else bounds.x + bounds.width;
        try testing.expectApproxEqAbs(facing_edge, origin[0], tolerance);
        try testing.expectApproxEqAbs(if (centered) anchor.y + anchor.height / 2 else anchor.y, origin[1], tolerance);
    }
}

test "a menu, a dropdown's list, a popover and a tooltip grow from the point of their edge that meets their opener, in every placement and direction" {
    for ([_]Growing.Kind{ .menu, .popover, .tooltip, .dropdown }) |kind| for (std.enums.values(zui_widgets.Placement)) |placement| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        if (kind == .dropdown and placement != .below) continue;
        errdefer std.debug.print("{t} {t} {t}\n", .{ kind, placement, direction });
        var fixture: Fixture(MotionUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Growing = .{ .kind = kind, .placement = placement };
        _ = try driver.frame(&app, Growing.declare, &.{.{ .environment = .{ .direction = direction } }});
        switch (kind) {
            .menu, .popover => app.open = true,
            .tooltip => _ = try driver.pressKeys(&app, Growing.declare, &.{.tab}),
            .dropdown => _ = try driver.click(&app, Growing.declare, Growing.opener),
            .context_menu => unreachable,
        }
        const panel = Growing.panel(kind);
        const grown = try growthAndRest(driver, &app, panel);
        const anchor = fixture.ui.rectOf(Growing.opener).?;
        try expectGrowsFromEdgeFacing(anchor, grown.rest, grown.growth, direction, kind == .tooltip);
    };
}

test "a context menu grows from its corner at the pointer, whichever way it opens, in both directions" {
    const points = [_][2]f32{ .{ 200, 150 }, .{ 600, 150 }, .{ 200, 450 }, .{ 600, 450 }, .{ 40, 120 }, .{ 780, 590 } };
    for (points) |point| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        errdefer std.debug.print("{any} {t}\n", .{ point, direction });
        var fixture: Fixture(MotionUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Growing = .{ .kind = .context_menu };
        _ = try driver.frame(&app, Growing.declare, &.{.{ .environment = .{ .direction = direction } }});
        _ = try rightClick(driver, &app, Growing.declare, point);
        const grown = try growthAndRest(driver, &app, Growing.panel(.context_menu));
        const bounds = grown.growth.bounds;
        try testing.expectApproxEqAbs(point[0], grown.growth.origin[0], tolerance);
        try testing.expectApproxEqAbs(point[0], if (grown.rest.x < point[0]) grown.rest.x + grown.rest.width else grown.rest.x, tolerance);
        const facing_edge = if (grown.rest.y >= point[1]) bounds.y else bounds.y + bounds.height;
        try testing.expectApproxEqAbs(facing_edge, grown.growth.origin[1], tolerance);
    };
}

const page_room = 16;

fn auditGlance(comptime Component: type, permutation: zui_design.Permutation, preview: anytype) !void {
    _ = try auditGlanceIn(Ui, &zui_design.default, Component, permutation, preview);
}

const DrawnBlurs = struct { commands: usize, lowered: bool };

fn auditGlanceIn(comptime ContextType: type, audited_design: *const zui.design.Design, comptime Component: type, permutation: zui_design.Permutation, preview: anytype) !DrawnBlurs {
    const SkinnedWidgets = zui_widgets.Widgets(ContextType, zui_widgets.DesignSkin(ContextType));
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(audited_design.*, permutation.axes.preferences(audited_design.factors, .{}), &resolved);
    const skinned: SkinnedWidgets = .{ .skin = .{ .tokens = &resolved } };
    var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
    for (permutation.axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };

    const Shown = struct {
        widgets: SkinnedWidgets,
        preview: @TypeOf(preview),

        fn declare(shown: *@This(), ui: *ContextType) void {
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(16) },
                .decoration = .{ .background = shown.widgets.skin.tokens.colors.get(.idle).get(.surface) },
            });
            Component.declare(shown.widgets, ui, shown.preview);
            ui.close();
        }
    };
    var shown: Shown = .{ .widgets = skinned, .preview = preview };
    var fixture: Fixture(ContextType) = .{};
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
    var blurs: usize = 0;
    for (frame.commands()) |command| blurs += @intFromBool(std.mem.eql(u8, @tagName(command.payload), "backdrop_blur"));
    return .{ .commands = blurs, .lowered = frame.diagnostics.lowered.contains(.backdrop_blur) };
}

test "overlays blur in their tint, and bars do unless the system's material lies beneath" {
    var blurring: zui.design.Tokens(BlurringUi, void) = .{};
    _ = zui_design.resolve(frosted, .{}, &blurring);
    const skin: zui_widgets.DesignSkin(BlurringUi) = .{ .tokens = &blurring };
    for ([_]zui_widgets.Part{ .menu, .popover, .dialog, .dropdown_popup, .toolbar, .status_bar, .command_palette }) |part| {
        const look = skin.zuiStyle(part, .idle, &.{});
        try testing.expectEqual(@as(f32, 24), look.backdropBlur().?.radius);
        try testing.expectEqual(look.background.?, look.backdropBlur().?.tint);
        try testing.expectEqual(null, look.backgroundOverBackdrop());
    }
    for ([_]zui_widgets.Part{ .toolbar, .status_bar }) |part| {
        const look = skin.zuiStyle(part, .idle, &.{ .system_material = true });
        try testing.expectEqual(null, look.backdropBlur());
        try testing.expectEqual(blurring.colors.get(.idle).get(.surface_chrome), look.backgroundOverBackdrop().?);
        try testing.expect(look.background.?.a < 255);
    }
    _ = zui_design.resolve(frosted, .{ .transparency = 0 }, &blurring);
    try testing.expectEqual(null, skin.zuiStyle(.menu, .idle, &.{}).backdropBlur());
}

test "a list's items take their own role's radius in the list's shape, and the list asks to enclose them" {
    const lists = [_]struct { list: zui_widgets.Part, items: []const zui_widgets.Part }{
        .{ .list = .menu, .items = &.{ .menu_item, .menu_item_danger } },
        .{ .list = .dropdown_popup, .items = &.{ .dropdown_option, .dropdown_option_selected } },
        .{ .list = .command_palette, .items = &.{ .command_palette_result, .command_palette_result_selected } },
    };
    for (std.enums.values(zui.design.CornerSize)) |size| for (std.enums.values(zui.CornerShape)) |shape| {
        errdefer std.debug.print("at corner size {t} and shape {t}\n", .{ size, shape });
        var factors = zui_design.default.factors;
        factors.corner_radius = size;
        factors.corner_shape = shape;
        var resolved: zui.design.Tokens(NestingUi, void) = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &resolved);
        const skin: zui_widgets.DesignSkin(NestingUi) = .{ .tokens = &resolved };
        for (lists) |kind| {
            const list = skin.zuiStyle(kind.list, .idle, &.{});
            try testing.expectEqual(zui.NestedCorners{ .lead = .children }, list.nested_corners.?);
            for (kind.items) |item_part| for ([_]zui.WidgetState{ .idle, .hovered, .pressed, .focused }) |state| {
                const item = skin.zuiStyle(item_part, state, &.{});
                try testing.expectEqual(resolved.corner_radii.get(.control), item.corner_radius);
                try testing.expectEqual(list.corner_shape, item.corner_shape);
                const expected: ?zui.NestedCorners = if (item_part == .command_palette_result_selected) null else .{ .lead = .itself, .painted_at_rest = false };
                try testing.expectEqual(expected, item.nested_corners);
            };
        }
    };
}

const NestingUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true, .nested_corners = true }, .commands = .initOne(.shadow), .corner_shapes = .initFull() });

const ConcentricScreen = struct {
    const anchor: zui.Id = .of("view");
    const menu: zui.Id = .of("view.menu");
    const card: zui.Id = .of("card");
    const first_button: zui.Id = .of("card.first");

    widgets: zui_widgets.Widgets(NestingUi, zui_widgets.DesignSkin(NestingUi)),
    open: bool = false,

    fn declare(screen: *ConcentricScreen, ui: *NestingUi) void {
        const widgets_now = screen.widgets;
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(40), .child_gap = 20 } });
        _ = widgets_now.button(ui, anchor, "View", .{ .variant = .tertiary });
        if (widgets_now.menu(ui, menu, anchor, &screen.open, .{ .label = "View" })) |view| {
            for ([_][]const u8{ "Sort", "Group", "Filter", "Columns" }) |label| _ = view.item(ui, label, .{});
            view.end(ui);
        }
        _ = widgets_now.card(ui, card, .{ .height = .fixed(400) });
        _ = widgets_now.button(ui, first_button, "First", .{});
        _ = widgets_now.button(ui, .of("card.second"), "Second", .{});
        ui.close();
        ui.close();
    }
};

fn drawnShapeOf(frame: *const NestingUi.Frame, index: NestingUi.Index, shape: zui.CornerShape) zui.CornerShape {
    return shape.drawnAt(frame.drawnCornerRadius(index), frame.inspect(index).rect);
}

fn commandOf(frame: *const NestingUi.Frame, id: zui.Id, comptime payload: std.meta.Tag(NestingUi.RenderCommand.Payload)) ?NestingUi.RenderCommand {
    for (frame.commands()) |command| if (command.id == id.hash and command.payload == payload) return command;
    return null;
}

/// The gap between two top-left corners at their 45° point, each in the
/// shape it is drawn in, which equals the gap along their sides when they
/// are concentric. A square inner corner has no curve to keep a gap along,
/// and leads nothing.
fn expectConcentricAtTopLeft(outer: zui.Rect, outer_radius: f32, outer_shape: zui.CornerShape, inner: zui.Rect, inner_radius: f32, inner_shape: zui.CornerShape) !void {
    const across = inner.x - outer.x;
    try testing.expectApproxEqAbs(across, inner.y - outer.y, 0.01);
    if (inner_radius == 0) return;
    const diagonal_gap = (across + inner_radius * inner_shape.insetAtDiagonal() - outer_radius * outer_shape.insetAtDiagonal()) * std.math.sqrt2;
    try testing.expectApproxEqAbs(across, diagonal_gap, 0.5);
}

test "each nested pair keeps the gap at its corner's 45° point that its sides keep, at every corner size and shape, spacing and text size: a container and its children, while a menu keeps its declared corners around its focused item" {
    var fixture: Fixture(NestingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var resolved: zui.design.Tokens(NestingUi, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &resolved);
    var screen: ConcentricScreen = .{ .widgets = .{ .skin = .{ .tokens = &resolved } } };
    _ = try driver.frame(&screen, ConcentricScreen.declare, &.{});
    _ = try driver.pressKeys(&screen, ConcentricScreen.declare, &.{.tab});
    _ = try driver.pressKeys(&screen, ConcentricScreen.declare, &.{.enter});
    _ = try waitFor(driver, &screen, ConcentricScreen.declare, resolved.motion.popover_enter.duration);
    try testing.expect(screen.open);
    const first_item = ConcentricScreen.menu.indexedChild("item", 0);
    for (std.enums.values(zui.design.CornerSize)) |size| for (std.enums.values(zui.CornerShape)) |shape| for (std.enums.values(zui.design.Spacing)) |spacing| for (std.enums.values(zui.design.TextSize)) |text_size| {
        errdefer std.debug.print("at corner size {t} and shape {t}, {t} spacing and {t} text\n", .{ size, shape, spacing, text_size });
        var factors = zui_design.default.factors;
        factors.corner_radius = size;
        factors.corner_shape = shape;
        factors.spacing = spacing;
        factors.text_size = text_size;
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &resolved);
        const frame = try driver.frame(&screen, ConcentricScreen.declare, &.{});
        try testing.expect(fixture.ui.focused(first_item));

        const panel = commandOf(frame, ConcentricScreen.menu.child("panel"), .rectangle).?;
        const panel_index = frame.lookup(ConcentricScreen.menu.child("panel").hash).?;
        const item_index = frame.lookup(first_item.hash).?;
        const panel_rect = frame.inspect(panel_index).rect;
        try testing.expectEqual(panel.payload.rectangle.corner_radius, frame.drawnCornerRadius(panel_index));
        const panel_shape = panel.payload.rectangle.corner_shape;
        try testing.expectEqual(shape.drawnAt(frame.drawnCornerRadius(panel_index), panel_rect), panel_shape);
        const item_rect = frame.inspect(item_index).rect;
        const held_clear = shape.radiusClearing(item_rect.x - panel_rect.x, item_rect.y - panel_rect.y);
        const declared = @min(resolved.corner_radii.get(.popup).top_left, held_clear);
        try testing.expectApproxEqAbs(shape.radiusIn(.all(declared), panel_rect).top_left, frame.drawnCornerRadius(panel_index).top_left, 0.01);

        const card_index = frame.lookup(ConcentricScreen.card.hash).?;
        const button_index = frame.lookup(ConcentricScreen.first_button.hash).?;
        try expectConcentricAtTopLeft(frame.inspect(card_index).rect, frame.drawnCornerRadius(card_index).top_left, drawnShapeOf(frame, card_index, shape), frame.inspect(button_index).rect, frame.drawnCornerRadius(button_index).top_left, drawnShapeOf(frame, button_index, shape));
    };
}

test "a panel's corners stay as they are while the selection moves to and from the row at them" {
    const Places = struct {
        const panel: zui.Id = .of("panel");
        widgets: zui_widgets.Widgets(NestingUi, zui_widgets.DesignSkin(NestingUi)),
        place: usize = 0,

        fn declare(places: *@This(), ui: *NestingUi) void {
            ui.open(.{ .id = panel, .decoration = .{ .background = .black, .corner_radius = .all(3), .nested_corners = .{ .lead = .children } }, .layout = .{ .direction = .top_to_bottom, .padding = .all(4), .sizing = .{ .width = .fixed(200) } } });
            _ = places.widgets.navigationList(ui, .of("places"), &.{ .{ .label = "Inbox" }, .{ .label = "Sent" }, .{ .label = "Drafts" } }, &places.place, .{ .label = "Places" });
            ui.close();
        }
    };
    var fixture: Fixture(NestingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    var resolved: zui.design.Tokens(NestingUi, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &resolved);
    var places: Places = .{ .widgets = .{ .skin = .{ .tokens = &resolved } } };
    for (0..3) |place| {
        places.place = place;
        const frame = try fixture.driver.frame(&places, Places.declare, &.{});
        try testing.expectEqual(zui.CornerRadius.all(3), frame.drawnCornerRadius(frame.lookup(Places.panel.hash).?));
    }
}

const frosted: zui.design.Design = frosted: {
    var frosted_design = zui_design.default;
    frosted_design.materials = .{ .chrome = .{ .blurred = .{ .alpha = 0.9, .radius = 24 } }, .overlay = .{ .blurred = .{ .alpha = 0.9, .radius = 24 } } };
    break :frosted frosted_design;
};

test "every overlay's glance permutations audit clean in a blurred material, drawn and lowered" {
    var drawn: usize = 0;
    var lowered: usize = 0;
    inline for (zui_widgets.previews.overlays) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            const on_blurring = try auditGlanceIn(BlurringUi, &frosted, Component, permutation, Glance.preview(permutation));
            const on_plain = try auditGlanceIn(Ui, &frosted, Component, permutation, Glance.preview(permutation));
            try testing.expect(!on_blurring.lowered);
            try testing.expectEqual(0, on_plain.commands);
            try testing.expectEqual(on_blurring.commands > 0, on_plain.lowered);
            drawn += on_blurring.commands;
            lowered += @intFromBool(on_plain.lowered);
        }
    }
    try testing.expect(drawn > 0 and lowered > 0);
}

test "every overlay's glance permutations audit clean" {
    inline for (zui_widgets.previews.overlays) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            try auditGlance(Component, permutation, Glance.preview(permutation));
        }
    }
}

test "every overlay audits clean in every scheme and density" {
    inline for (zui_widgets.previews.overlays) |Component| {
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

pub fn EveryOverlay(comptime SkinnedWidgets: type) type {
    return struct {
        const Self = @This();
        pub const ids = struct {
            pub const anchor: zui.Id = .of("overlay.anchor");
        };

        widgets: SkinnedWidgets,
        open: bool = false,
        menu_open: bool = true,
        popover_open: bool = true,
        dialog_open: bool = true,
        storage: [3]zui_widgets.ToastEntry = undefined,
        queue: zui_widgets.ToastQueue = undefined,

        pub fn init(form: *Self, skinned: SkinnedWidgets) void {
            form.* = .{ .widgets = skinned };
            form.queue = .init(&form.storage);
            _ = form.queue.push(.{ .message = "neutral" });
            _ = form.queue.push(.{ .message = "success", .tone = .success, .action = "Undo" });
            _ = form.queue.push(.{ .message = "danger", .tone = .danger });
        }

        pub fn declare(form: *Self, ui: anytype) void {
            const used = form.widgets;
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200) }, .child_gap = 10 } });
            _ = used.button(ui, ids.anchor, "anchor", .{});
            used.tooltip(ui, ids.anchor, "tooltip", .{ .shortcut = "Ctrl+T" });
            ui.close();
            if (!form.open) return;
            if (used.menu(ui, .of("overlay.menu"), ids.anchor, &form.menu_open, .{})) |shown| {
                shown.section(ui, "section");
                _ = shown.item(ui, "checked", .{ .checked = true, .shortcut = "Ctrl+1" });
                _ = shown.item(ui, "icon", .{ .icon = .info });
                shown.separator(ui);
                _ = shown.item(ui, "danger", .{ .danger = true });
                shown.end(ui);
            }
            if (used.popover(ui, .of("overlay.popover"), ids.anchor, &form.popover_open, .{})) |shown| {
                used.label(ui, "popover");
                shown.end(ui);
            }
            if (used.dialog(ui, .of("overlay.dialog"), &form.dialog_open, .{ .title = "title", .description = "description" })) |shown| {
                shown.actions(ui);
                ui.close();
                shown.end(ui);
            }
            _ = used.toasts(ui, .of("overlay.toasts"), &form.queue);
        }
    };
}

fn scrimAlphaAt(frame: anytype, scrim_id: zui.Id) ?@TypeOf(frame.commands()[0].payload.rectangle.color.a) {
    for (frame.commands()) |command| {
        if (command.id == scrim_id.hash and command.payload == .rectangle) return command.payload.rectangle.color.a;
    }
    return null;
}

test "a dialog's scrim fades in alike a command palette's, each quarter of dialog_enter, to the scrim's own alpha" {
    var fixture: Fixture(Ui) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Booking = .{};
    _ = try driver.frame(&app, Booking.declare, &.{});
    _ = try driver.click(&app, Booking.declare, Booking.book);
    driver.frame_interval_ns = @intFromFloat(tokens.motion.dialog_enter.duration * std.time.ns_per_s / 4);
    const scrim_id = Booking.id.child("scrim");
    try testing.expectEqual(158, color(.scrim).a);
    for ([_]u8{ 91, 138, 156, 158, 158 }) |expected_alpha| {
        const frame = try driver.frame(&app, Booking.declare, &.{});
        try testing.expectEqual(expected_alpha, scrimAlphaAt(frame, scrim_id).?);
    }
}

const margin = 8;
const placement_eps = 0.01;

fn insideStage(panel: zui.Rect, stage: [2]f32) bool {
    return panel.x >= margin - placement_eps and panel.y >= margin - placement_eps and
        panel.x + panel.width <= stage[0] - margin + placement_eps and panel.y + panel.height <= stage[1] - margin + placement_eps;
}

const Side = enum { below, above, left, right };

/// The sides an overlay tries in order, physical, as the spec lists them.
fn fallbackOrder(placement: zui_widgets.Placement, direction: zui.ReadingDirection) [4]Side {
    const leading: Side = if (direction == .right_to_left) .right else .left;
    const trailing: Side = if (direction == .right_to_left) .left else .right;
    return switch (placement) {
        .below => .{ .below, .above, trailing, leading },
        .above => .{ .above, .below, trailing, leading },
        .leading => .{ leading, trailing, .below, .above },
        .trailing => .{ trailing, leading, .below, .above },
    };
}

fn isVertical(side: Side) bool {
    return side == .below or side == .above;
}

/// How far the panel runs past the stage's margin on its own axis on `side`; zero or less fits.
fn overrunOn(side: Side, anchor: zui.Rect, panel: zui.Rect, stage: [2]f32, gap: f32) f32 {
    const room = switch (side) {
        .below => stage[1] - (anchor.y + anchor.height),
        .above => anchor.y,
        .right => stage[0] - (anchor.x + anchor.width),
        .left => anchor.x,
    } - gap - margin;
    return (if (isVertical(side)) panel.height else panel.width) - room;
}

fn fitsAcross(side: Side, panel: zui.Rect, stage: [2]f32) bool {
    return if (isVertical(side)) panel.width <= stage[0] - 2 * margin else panel.height <= stage[1] - 2 * margin;
}

fn expectedSide(order: [4]Side, anchor: zui.Rect, panel: zui.Rect, stage: [2]f32, gap: f32) ?Side {
    for (order) |side| if (overrunOn(side, anchor, panel, stage, gap) <= 0 and fitsAcross(side, panel, stage)) return side;
    for (order) |side| if (overrunOn(side, anchor, panel, stage, gap) <= 0) return side;
    return null;
}

fn expectOnSide(side: Side, anchor: zui.Rect, panel: zui.Rect, gap: f32) !void {
    const tolerance_of_side = 0.01;
    switch (side) {
        .below => try testing.expectApproxEqAbs(anchor.y + anchor.height + gap, panel.y, tolerance_of_side),
        .above => try testing.expectApproxEqAbs(anchor.y - gap, panel.y + panel.height, tolerance_of_side),
        .right => try testing.expectApproxEqAbs(anchor.x + anchor.width + gap, panel.x, tolerance_of_side),
        .left => try testing.expectApproxEqAbs(anchor.x - gap, panel.x + panel.width, tolerance_of_side),
    }
}

const Placed = struct {
    const opener: zui.Id = .of("placed.opener");
    const id: zui.Id = .of("placed");
    const Kind = enum { menu, popover, tooltip, dropdown };

    widgets: Widgets,
    kind: Kind,
    /// From the start side, so right to left it is from the right.
    position: [2]f32 = .{ 0, 0 },
    placement: zui_widgets.Placement = .below,
    open: bool = true,
    choice: usize = 0,

    fn declare(app: *Placed, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both } });
        switch (app.kind) {
            .menu => {
                declareOpener(app, ui);
                if (app.widgets.menu(ui, id, opener, &app.open, .{ .label = "File", .placement = app.placement })) |file| {
                    _ = file.item(ui, "Open", .{ .shortcut = "Ctrl+O" });
                    _ = file.item(ui, "Publish to the workspace", .{});
                    _ = file.item(ui, "Archive", .{});
                    file.end(ui);
                }
            },
            .popover => {
                declareOpener(app, ui);
                if (app.widgets.popover(ui, id, opener, &app.open, .{ .placement = app.placement, .label = "About this cabin" })) |about| {
                    app.widgets.labelWith(ui, "Sleeps four, with a wood stove and a view of the bay.", .{ .wrap = .words });
                    about.end(ui);
                }
            },
            .tooltip => {
                declareOpener(app, ui);
                app.widgets.tooltip(ui, opener, "Shares the board with everyone in the workspace", .{ .placement = app.placement });
            },
            .dropdown => {
                ui.open(.{ .floating = .{ .attach_to = .root, .offset = app.position } });
                _ = app.widgets.dropdown(ui, opener, &app.choice, &.{ "Short", "A much longer option than the field" }, .{ .label = "Density", .width = .fixed(80) });
                ui.close();
            },
        }
        ui.close();
    }

    fn declareOpener(app: *Placed, ui: *Ui) void {
        ui.open(.{ .id = opener, .focusable = true, .floating = .{ .attach_to = .root, .offset = app.position }, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(30) } } });
        ui.close();
    }

    fn panel(kind: Kind) zui.Id {
        return switch (kind) {
            .menu, .popover => id.child("panel"),
            .tooltip => opener.child("tooltip"),
            .dropdown => opener.child("popup"),
        };
    }

    fn gap(app: *const Placed, ui: *const Ui) f32 {
        const part: zui_widgets.Part = switch (app.kind) {
            .menu => .menu,
            .popover => .popover,
            .tooltip => .tooltip,
            .dropdown => .dropdown_popup,
        };
        return app.widgets.style(ui, part, .idle).gap;
    }
};

const stages = [_][2]f32{ .{ 560, 400 }, .{ 320, 200 } };

test "an overlay beside its opener takes the first side of its order where it fits, inside the stage, at every placement, alignment, direction and text scale" {
    var none_fit: usize = 0;
    for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        for (std.enums.values(Placed.Kind)) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (stages) |stage| {
            var fixture: Fixture(Ui) = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            driver.viewport = stage;
            var app: Placed = .{ .widgets = .{ .skin = .{ .tokens = &scaled_tokens } }, .kind = kind, .position = .{ stage[0] / 2 - 40, stage[1] / 2 - 15 } };
            _ = try driver.frame(&app, Placed.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            switch (kind) {
                .menu, .popover => {},
                .tooltip => _ = try driver.pressKeys(&app, Placed.declare, &.{.tab}),
                .dropdown => _ = try driver.click(&app, Placed.declare, Placed.opener),
            }
            const gap = app.gap(&fixture.ui);
            const placements: []const zui_widgets.Placement = if (kind == .dropdown) &.{.below} else std.enums.values(zui_widgets.Placement);
            for (placements) |placement| for ([_]f32{ 8, 0.5, 1 }) |across| for ([_]f32{ 8, 0.5, 1 }) |down| {
                const free: [2]f32 = .{ stage[0] - 80, stage[1] - 30 };
                app.placement = placement;
                app.position = .{ if (across > 1) across else across * free[0], if (down > 1) down else down * free[1] };
                errdefer std.debug.print("{d} {t} {t} {t} {any} {any}\n", .{ text_scale, kind, placement, direction, stage, app.position });
                var frame: *const Ui.Frame = undefined;
                for (0..3) |_| frame = try driver.frame(&app, Placed.declare, &.{});
                const panel = frame.rectOf(Placed.panel(kind)).?;
                const anchor = frame.rectOf(Placed.opener).?;
                const order = fallbackOrder(placement, direction);
                if (expectedSide(order, anchor, panel, stage, gap)) |side| {
                    try expectOnSide(side, anchor, panel, gap);
                    if (fitsAcross(side, panel, stage)) {
                        try testing.expect(insideStage(panel, stage));
                    } else {
                        none_fit += 1;
                        const reading_start = if (direction == .left_to_right) panel.x else stage[0] - panel.x - panel.width;
                        try testing.expectApproxEqAbs(@as(f32, margin), reading_start, placement_eps);
                    }
                } else {
                    none_fit += 1;
                    try testing.expect(panel.y >= margin - placement_eps);
                    const reading_start = if (direction == .left_to_right) panel.x else stage[0] - panel.x - panel.width;
                    try testing.expect(reading_start >= margin - placement_eps);
                }
            };
        };
    }
    try testing.expect(none_fit > 0);
}

test "an overlay lined up with its opener's start edge lines up with its end edge where only that keeps it whole, in both directions" {
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for ([_]Placed.Kind{ .menu, .popover, .dropdown }) |kind| {
        errdefer std.debug.print("{t} {t}\n", .{ kind, direction });
        var fixture: Fixture(Ui) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Placed = .{ .widgets = widgets, .kind = kind, .position = .{ 600, 200 } };
        _ = try driver.frame(&app, Placed.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
        if (kind == .dropdown) _ = try driver.click(&app, Placed.declare, Placed.opener);
        var frame: *const Ui.Frame = undefined;
        for (0..3) |_| frame = try driver.frame(&app, Placed.declare, &.{});
        const panel = frame.rectOf(Placed.panel(kind)).?;
        const anchor = frame.rectOf(Placed.opener).?;
        try testing.expect(panel.width > 200);
        try testing.expect(panel.y >= anchor.y + anchor.height);
        switch (direction) {
            .left_to_right => try testing.expectApproxEqAbs(anchor.x + anchor.width, panel.x + panel.width, placement_eps),
            .right_to_left => try testing.expectApproxEqAbs(anchor.x, panel.x, placement_eps),
        }
    };
}

fn ReviewStage(comptime Component: type) type {
    return struct {
        widgets: Widgets,
        content: Component.Content,

        fn declare(stage: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(16) } });
            Component.declare(stage.widgets, ui, stage.content);
            ui.close();
        }
    };
}

test "the review's menus and popovers stay on its stage in both directions at every text scale, its popover beside its opener right to left at 200% text too" {
    const review_stage: [2]f32 = .{ 560, 400 };
    for ([_]f32{ 1, 1.5, 2 }) |text_scale| inline for (.{ zui_widgets.previews.Menu, zui_widgets.previews.Popover }) |Component| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        const Stage = ReviewStage(Component);
        const panel_id: zui.Id = if (Component == zui_widgets.previews.Menu) zui.Id.of("preview.menu").child("panel") else zui.Id.of("preview.popover").child("panel");
        inline for (std.meta.fields(@TypeOf(Component.zuiPreviews))) |field| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
            errdefer std.debug.print("{d} {s} {t}\n", .{ text_scale, field.name, direction });
            var fixture: Fixture(Ui) = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            driver.viewport = review_stage;
            var stage: Stage = .{ .widgets = .{ .skin = .{ .tokens = &scaled_tokens } }, .content = @field(Component.zuiPreviews, field.name) };
            _ = try driver.frame(&stage, Stage.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            var frame: *const Ui.Frame = undefined;
            for (0..3) |_| frame = try driver.frame(&stage, Stage.declare, &.{});
            try testing.expect(insideStage(frame.rectOf(panel_id).?, review_stage));
        };
    };
}

const Region = struct {
    const region: zui.Id = .of("region");
    const id: zui.Id = .of("region.menu");

    widgets: Widgets,
    open: bool = false,

    fn declare(app: *Region, ui: *Ui) void {
        ui.open(.{ .id = region, .focusable = true, .layout = .{ .sizing = .grow_both } });
        ui.close();
        if (app.widgets.contextMenu(ui, id, region, &app.open, .{ .label = "Board" })) |board| {
            _ = board.item(ui, "Rename", .{ .shortcut = "F2" });
            _ = board.item(ui, "Duplicate to another board", .{});
            _ = board.item(ui, "Archive", .{});
            _ = board.item(ui, "Delete", .{ .danger = true });
            board.end(ui);
        }
    }
};

test "a context menu that fits on neither side of the pointer moves along the stage onto it, at every point, direction and text scale" {
    var moved_along: usize = 0;
    for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (stages) |stage| {
            var fixture: Fixture(Ui) = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            driver.viewport = stage;
            var app: Region = .{ .widgets = .{ .skin = .{ .tokens = &scaled_tokens } } };
            _ = try driver.frame(&app, Region.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            for ([_]f32{ 0.05, 0.5, 0.95 }) |across| for ([_]f32{ 0.05, 0.5, 0.95 }) |down| {
                const point: [2]f32 = .{ across * stage[0], down * stage[1] };
                errdefer std.debug.print("{d} {t} {any} {any}\n", .{ text_scale, direction, stage, point });
                _ = try rightClick(driver, &app, Region.declare, point);
                var frame: *const Ui.Frame = undefined;
                for (0..2) |_| frame = try driver.frame(&app, Region.declare, &.{});
                const panel = frame.rectOf(Region.id.child("panel")) orelse return error.MenuNotOpen;
                const size: [2]f32 = .{ panel.width, panel.height };
                const start: [2]f32 = .{ panel.x, panel.y };
                for (0..2) |axis| {
                    const room_after = stage[axis] - margin - point[axis];
                    const room_before = point[axis] - margin;
                    if (size[axis] <= room_after or size[axis] <= room_before) {
                        const touches = @abs(start[axis] - point[axis]) < placement_eps or @abs(start[axis] + size[axis] - point[axis]) < placement_eps;
                        try testing.expect(touches);
                    } else if (size[axis] <= stage[axis] - 2 * margin) {
                        moved_along += 1;
                        try testing.expect(start[axis] >= margin - placement_eps and start[axis] + size[axis] <= stage[axis] - margin + placement_eps);
                    }
                }
                _ = try driver.pressKeys(&app, Region.declare, &.{.escape});
                _ = try driver.frame(&app, Region.declare, &.{});
            };
        };
    }
    try testing.expect(moved_along > 0);
}

/// `first` is the frame that opened `panel`.
fn expectOpenedInPlace(driver: anytype, app: anytype, comptime declare: anytype, first: anytype, panel: zui.Id) !zui.Rect {
    const opened = first.rectOf(panel) orelse return error.NotOpened;
    var settled = opened;
    for (0..3) |_| settled = (try driver.frame(app, declare, &.{})).rectOf(panel) orelse return error.Closed;
    try testing.expectEqual(settled, opened);
    return opened;
}

test "every overlay beside its opener is in its first frame where it stays, at each edge of the stage, in both directions and at text scales 1 and 2" {
    for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        for (std.enums.values(Placed.Kind)) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (stages) |stage| {
            const placements: []const zui_widgets.Placement = if (kind == .dropdown) &.{.below} else std.enums.values(zui_widgets.Placement);
            for (placements) |placement| for ([_]f32{ 0, 0.5, 1 }) |across| for ([_]f32{ 0, 0.5, 1 }) |down| {
                var fixture: Fixture(Ui) = .{};
                try fixture.init();
                defer fixture.deinit();
                const driver = &fixture.driver;
                driver.viewport = stage;
                var app: Placed = .{
                    .widgets = .{ .skin = .{ .tokens = &scaled_tokens } },
                    .kind = kind,
                    .position = .{ across * (stage[0] - 80), down * (stage[1] - 30) },
                    .placement = placement,
                    .open = false,
                };
                errdefer std.debug.print("{d} {t} {t} {t} {any} {any}\n", .{ text_scale, kind, placement, direction, stage, app.position });
                _ = try driver.frame(&app, Placed.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
                app.open = true;
                const first = switch (kind) {
                    .menu, .popover => try driver.frame(&app, Placed.declare, &.{}),
                    .tooltip => try driver.tabTo(&app, Placed.declare, Placed.opener),
                    .dropdown => try driver.click(&app, Placed.declare, Placed.opener),
                };
                const panel = try expectOpenedInPlace(driver, &app, Placed.declare, first, Placed.panel(kind));
                const gap = app.gap(&fixture.ui);
                const anchor = fixture.ui.rectOf(Placed.opener).?;
                if (expectedSide(fallbackOrder(placement, direction), anchor, panel, stage, gap)) |side| try expectOnSide(side, anchor, panel, gap);
            };
        };
    }
}

test "a context menu is in its first frame where it stays, at each edge of the stage, in both directions and at text scales 1 and 2" {
    for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = TokensIn(Ui, .{ .theme = .dark, .text_scale = text_scale });
        for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (stages) |stage| {
            var fixture: Fixture(Ui) = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            driver.viewport = stage;
            var app: Region = .{ .widgets = .{ .skin = .{ .tokens = &scaled_tokens } } };
            _ = try driver.frame(&app, Region.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            for ([_]f32{ 0.01, 0.5, 0.99 }) |across| for ([_]f32{ 0.01, 0.5, 0.99 }) |down| {
                const point: [2]f32 = .{ across * stage[0], down * stage[1] };
                errdefer std.debug.print("{d} {t} {any} {any}\n", .{ text_scale, direction, stage, point });
                const first = try rightClick(driver, &app, Region.declare, point);
                _ = try expectOpenedInPlace(driver, &app, Region.declare, first, Region.id.child("panel"));
                _ = try driver.pressKeys(&app, Region.declare, &.{.escape});
                _ = try driver.frame(&app, Region.declare, &.{});
            };
        };
    }
}

test "an overlay's entrance runs from start to end from one point in one direction, at each edge of the window" {
    for ([_]Growing.Kind{ .menu, .popover, .tooltip, .dropdown }) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for ([_]f32{ 8, 360, 712 }) |x| for ([_]f32{ 8, 285, 562 }) |y| {
        errdefer std.debug.print("{t} {t} {d} {d}\n", .{ kind, direction, x, y });
        var fixture: Fixture(MotionUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Growing = .{ .kind = kind, .position = .{ x, y } };
        _ = try driver.frame(&app, Growing.declare, &.{.{ .environment = .{ .direction = direction } }});
        const panel = Growing.panel(kind);
        var frame = switch (kind) {
            .menu, .popover => opened: {
                app.open = true;
                break :opened try driver.frame(&app, Growing.declare, &.{});
            },
            .tooltip => try driver.tabTo(&app, Growing.declare, Growing.opener),
            .dropdown => try driver.click(&app, Growing.declare, Growing.opener),
            .context_menu => unreachable,
        };
        const start = growthOf(frame, panel) orelse return error.OpenedWithoutEntrance;
        const origin_within: [2]f32 = .{ start.origin[0] - start.bounds.x, start.origin[1] - start.bounds.y };
        const opener = frame.rectOf(Growing.opener).?;
        const opens_below = start.bounds.y > opener.y;
        var previous_y = start.bounds.y;
        var frames_growing: usize = 0;
        while (growthOf(frame, panel)) |growth| : (frame = try driver.frame(&app, Growing.declare, &.{})) {
            frames_growing += 1;
            try testing.expect(frames_growing < 120);
            try testing.expectApproxEqAbs(origin_within[0], growth.origin[0] - growth.bounds.x, 0.01);
            try testing.expectApproxEqAbs(origin_within[1], growth.origin[1] - growth.bounds.y, 0.01);
            try testing.expectEqual(start.bounds.x, growth.bounds.x);
            try testing.expect(if (opens_below) growth.bounds.y >= previous_y else growth.bounds.y <= previous_y);
            previous_y = growth.bounds.y;
        }
        try testing.expect(frames_growing > 3);
        const rest = frame.rectOf(panel).?;
        try testing.expectEqual(start.bounds.x, rest.x);
        try testing.expect(if (opens_below) rest.y > start.bounds.y else rest.y < start.bounds.y);
    };
}

test "overlays leave nothing a device pixel out of place at a scale of 1.25, in both directions, at each edge of the stage" {
    const scale = 1.25;
    const stage = stages[0];
    for (std.enums.values(Placed.Kind)) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for ([_]f32{ 0, 0.503, 1 }) |across| for ([_]f32{ 0, 0.503, 1 }) |down| {
        errdefer std.debug.print("{t} {t} {d} {d}\n", .{ kind, direction, across, down });
        var fixtures: [2]Fixture(Ui) = .{ .{}, .{} };
        for (&fixtures) |*fixture| try fixture.init();
        defer for (&fixtures) |*fixture| fixture.deinit();
        var frames: [2]*const Ui.Frame = undefined;
        for (&fixtures, &frames, [_]f32{ scale, scale * 1024 }) |*fixture, *frame, steps_per_unit| {
            const driver = &fixture.driver;
            driver.viewport = stage;
            driver.scale = @splat(steps_per_unit);
            var app: Placed = .{ .widgets = widgets, .kind = kind, .position = .{ across * (stage[0] - 80), down * (stage[1] - 30) } };
            _ = try driver.frame(&app, Placed.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            if (kind == .tooltip) _ = try driver.tabTo(&app, Placed.declare, Placed.opener);
            if (kind == .dropdown) _ = try driver.click(&app, Placed.declare, Placed.opener);
            frame.* = try driver.frame(&app, Placed.declare, &.{});
        }
        const found = try zui_testing.findMisplacements(testing.allocator, frames[0], frames[1], frames[0].semantics(), {});
        defer testing.allocator.free(found);
        for (found) |misplacement| std.debug.print("{any}\n", .{misplacement});
        try testing.expectEqual(0, found.len);
    };
}
