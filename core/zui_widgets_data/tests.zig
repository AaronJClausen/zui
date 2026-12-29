const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data.zig");
const zui_design = @import("zui_design");
const zui_color = @import("zui_color");

const testing = std.testing;
const KeySet = zui_widgets_data.KeySet;
const Text = zui_testing.FixedMetricsText(u16);
const limits: zui.Limits = .{
    .max_elements = 512,
    .max_text_bytes = 8192,
    .max_depth = 24,
    .max_render_commands = 1024,
    .state_slots = 512,
    .measure_cache_entries = 1024,
};
const Ui = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true } });

const BlurringUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initOne(.backdrop_blur) });

const TurningUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initOne(.transform) });

fn TokensIn(comptime preferences: zui_design.Preferences) zui.design.Tokens(Ui, void) {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(zui_design.default, preferences, &resolved);
    return resolved;
}

const tokens = TokensIn(.{ .theme = .dark });
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const widgets: Widgets = .{ .skin = .{ .tokens = &tokens } };
const data = zui_widgets_data.of(widgets);

const icon_font = 7;
const icon_codepoint_base: u21 = 0xe000;
const iconed_design = iconed: {
    var lettered = zui_design.default;
    lettered.type.fonts.icons = icon_font;
    var codepoints: std.EnumArray(zui.design.Icon, u21) = .initUndefined();
    for (std.enums.values(zui.design.Icon)) |name| codepoints.set(name, icon_codepoint_base + @as(u21, @intFromEnum(name)));
    lettered.icons = .{ .codepoints = codepoints };
    break :iconed lettered;
};

fn IconedTokensOf(comptime ContextType: type) zui.design.Tokens(ContextType, void) {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(iconed_design, .{ .theme = .dark }, &resolved);
    return resolved;
}

const iconed_tokens = IconedTokensOf(Ui);
const iconed_widgets: Widgets = .{ .skin = .{ .tokens = &iconed_tokens } };
const iconed_data = zui_widgets_data.of(iconed_widgets);

fn iconContent(name: zui.design.Icon, buffer: *[4]u8) []const u8 {
    const length = std.unicode.utf8Encode(icon_codepoint_base + @as(u21, @intFromEnum(name)), buffer) catch unreachable;
    return buffer[0..length];
}

const Fixture = FixtureOf(Ui);

fn FixtureOf(comptime ContextType: type) type {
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

fn textWithin(frame: anytype, rect: zui.Rect, content: []const u8) ?@TypeOf(frame.commands()[0]) {
    for (frame.commands()) |command| {
        const middle: [2]f32 = .{ command.bounds.x + command.bounds.width / 2, command.bounds.y + command.bounds.height / 2 };
        const inside = middle[0] >= rect.x and middle[1] >= rect.y and middle[0] < rect.x + rect.width and middle[1] < rect.y + rect.height;
        if (inside and command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return command;
    }
    return null;
}

const rectangleColorAt = zui_testing.frame_queries.rectangleColorAt;

fn skinColor(part: zui_widgets.Part, state: zui.WidgetState) zui.Color {
    return widgets.skin.zuiStyle(part, state, &.{}).background.?;
}

const waitFor = zui_testing.frame_queries.waitFor;

test "a key set keeps its keys in order and refuses one past its storage" {
    var storage: [3]u64 = undefined;
    var set: KeySet = .init(&storage);
    try testing.expect(set.insert(30));
    try testing.expect(set.insert(10));
    try testing.expect(set.insert(20));
    try testing.expect(set.insert(20));
    try testing.expectEqualSlices(u64, &.{ 10, 20, 30 }, set.keys());
    try testing.expect(!set.insert(40));
    try testing.expectEqual(1, set.refused);
    try testing.expect(!set.contains(40));
    set.remove(20);
    try testing.expectEqualSlices(u64, &.{ 10, 30 }, set.keys());
    try testing.expect(!set.toggle(10));
    try testing.expect(set.toggle(5));
    try testing.expectEqualSlices(u64, &.{ 5, 30 }, set.keys());
    set.only(7);
    try testing.expectEqualSlices(u64, &.{7}, set.keys());
}

const Ship = struct {
    number: u32,

    fn name(ship: *const Ship, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "Ship {d}", .{ship.number}) catch "";
    }

    fn port(ship: *const Ship, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return if (ship.number % 2 == 0) "Lisbon" else "Oslo";
    }

    fn tonnage(ship: *const Ship, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d}", .{ship.number * 10}) catch "";
    }

    fn key(ship: *const Ship) u64 {
        return 1000 + ship.number;
    }
};

const ship_columns = [_]zui_widgets_data.Column(Ship){
    .{ .title = "Name", .text = Ship.name },
    .{ .title = "Port", .text = Ship.port, .width = 120, .sortable = false },
    .{ .title = "Tonnage", .text = Ship.tonnage, .width = 100, .numeric = true },
};

const Fleet = struct {
    ships: usize,

    pub fn count(fleet: Fleet) usize {
        return fleet.ships;
    }

    pub fn row(_: Fleet, index: usize) Ship {
        return .{ .number = @intCast(index) };
    }
};

const table_id: zui.Id = .of("ships");

const Harbor = struct {
    fleet: Fleet,
    sort: zui_widgets_data.Sort = .{},
    selected_storage: [8]u64 = undefined,
    selection: KeySet = undefined,
    widths: [3]f32 = .{ 0, 0, 0 },
    shown: zui_widgets_data.Data(Ui, Widgets.Skin).TableResult = .{},
    sorts: u32 = 0,
    activated: ?usize = null,
    keyed: bool = false,
    alternate_rows: bool = false,

    fn init(harbor: *Harbor, ships: usize) void {
        harbor.* = .{ .fleet = .{ .ships = ships } };
        harbor.selection = .init(&harbor.selected_storage);
    }

    fn declare(harbor: *Harbor, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(600), .height = .fixed(400) } } });
        harbor.shown = data.table(ui, table_id, Ship, harbor.fleet, .{
            .columns = &ship_columns,
            .sort = &harbor.sort,
            .selection = &harbor.selection,
            .widths = &harbor.widths,
            .key = if (harbor.keyed) Ship.key else null,
            .alternate_rows = harbor.alternate_rows,
            .label = "Ships",
        });
        if (harbor.shown.sorted) harbor.sorts += 1;
        if (harbor.shown.activated) |index| harbor.activated = index;
        ui.close();
    }
};

fn rowId(index: usize) zui.Id {
    return table_id.indexedChild("row", index);
}

fn declaredOf(ships: usize) !struct { elements: usize, commands: usize } {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var harbor: Harbor = undefined;
    harbor.init(ships);
    _ = try fixture.driver.frame(&harbor, Harbor.declare, &.{});
    const frame = try fixture.driver.frame(&harbor, Harbor.declare, &.{});
    return .{ .elements = frame.elementCount(), .commands = frame.commands().len };
}

test "a table of a million rows declares as much as one of a hundred" {
    const hundred = try declaredOf(100);
    const million = try declaredOf(1_000_000);
    try testing.expectEqual(hundred.elements, million.elements);
    try testing.expectEqual(hundred.commands, million.commands);
}

test "a table declares only the rows in view, and the last at the end of a million" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(1_000_000);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    var frame = try driver.frame(&harbor, Harbor.declare, &.{});
    const header = frame.rectOf(table_id.child("header")).?;
    const row_height = frame.rectOf(rowId(0)).?.height;
    const in_view: usize = @intFromFloat(@ceil(frame.rectOf(table_id.child("body")).?.height / row_height));
    try testing.expect(frame.rectOf(rowId(in_view)) != null);
    try testing.expect(frame.rectOf(rowId(in_view + 2)) == null);
    try testing.expectEqual(1_000_000 * row_height, frame.rectOf(table_id.child("rows")).?.height);

    _ = try driver.focus(&harbor, Harbor.declare, table_id.child("body"));
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.end});
    frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expect(textCommand(frame, "Ship 999999") != null);
    try testing.expect(frame.rectOf(rowId(0)) == null);
    try testing.expectEqual(header.y, frame.rectOf(table_id.child("header")).?.y);
    try testing.expectEqualSlices(u64, &.{999_999}, harbor.selection.keys());
}

test "a table's rows and the space for the rest lie on whole device pixels at a fractional scale" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(1_000);
    for ([_]f32{ 1.1, 1.25, 1.3 }) |scale| {
        driver.scale = @splat(scale);
        _ = try driver.frame(&harbor, Harbor.declare, &.{});
        fixture.ui.setScrollOffset(table_id.child("body"), .{ 0, 10_000 });
        _ = try driver.frame(&harbor, Harbor.declare, &.{});
        const frame = try driver.frame(&harbor, Harbor.declare, &.{});
        const rows = frame.rectOf(table_id.child("rows")).?;
        const first = for (0..1_000) |index| {
            if (frame.rectOf(rowId(index)) != null) break index;
        } else return error.NoRowInView;
        const row = frame.rectOf(rowId(first)).?;
        const height_in_pixels = row.height * scale;
        try testing.expectApproxEqAbs(@round(height_in_pixels), height_in_pixels, 0.01);
        try testing.expectApproxEqAbs(1_000 * row.height, rows.height, 0.1);
        try testing.expectApproxEqAbs(rows.y + @as(f32, @floatFromInt(first)) * row.height, row.y, 0.1);
    }
}

test "a table's header draws the line beneath it and no fill" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try fixture.driver.frame(&harbor, Harbor.declare, &.{});
    const frame = try fixture.driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expectEqual(null, rectangleColorAt(frame, frame.rectOf(table_id.child("header")).?));
    const line = widgets.skin.zuiStyle(.table_header, .idle, &.{}).border.?;
    try testing.expect(line.widths.bottom > 0 and line.widths.top == 0);
}

test "a click on a sortable column's title sorts by it, and a second reverses the order" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    const name_column = table_id.indexedChild("column", 0);
    var frame = try driver.click(&harbor, Harbor.declare, name_column);
    try testing.expectEqual(@as(?usize, 0), harbor.sort.column);
    try testing.expect(!harbor.sort.descending);
    frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expectEqualStrings("Name, sorted ascending", (try nodeOf(frame, name_column)).label);
    try testing.expect((try nodeOf(frame, name_column)).state.selected);
    _ = try driver.click(&harbor, Harbor.declare, name_column);
    try testing.expect(harbor.sort.descending);
    _ = try driver.click(&harbor, Harbor.declare, table_id.indexedChild("column", 2));
    try testing.expectEqual(@as(?usize, 2), harbor.sort.column);
    try testing.expect(!harbor.sort.descending);
    try testing.expectEqual(3, harbor.sorts);

    _ = try driver.click(&harbor, Harbor.declare, table_id.indexedChild("column", 1));
    try testing.expectEqual(@as(?usize, 2), harbor.sort.column);
    frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expectEqual(zui.SemanticRole.label, (try nodeOf(frame, table_id.indexedChild("column", 1))).role);

    _ = try driver.tabTo(&harbor, Harbor.declare, name_column);
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.enter});
    try testing.expectEqual(@as(?usize, 0), harbor.sort.column);
}

test "a click selects one row, which draws in the selection's colors" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    harbor.keyed = true;
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.click(&harbor, Harbor.declare, rowId(3));
    try testing.expect(harbor.shown.selection_changed);
    _ = try driver.click(&harbor, Harbor.declare, rowId(5));
    try testing.expectEqualSlices(u64, &.{1005}, harbor.selection.keys());
    const frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expect(fixture.ui.focused(table_id.child("body")));
    try testing.expect((try nodeOf(frame, rowId(5))).state.selected);
    try testing.expect(!(try nodeOf(frame, rowId(3))).state.selected);
    try testing.expectEqual(zui.SemanticRole.option, (try nodeOf(frame, rowId(5))).role);
    try testing.expectEqual(zui.SemanticRole.list_box, (try nodeOf(frame, table_id.child("body"))).role);
    try testing.expectEqualStrings("Ship 5", (try nodeOf(frame, rowId(5))).label);
    try testing.expectEqual(skinColor(.table_row_selected, .hovered), rectangleColorAt(frame, frame.rectOf(rowId(5)).?).?);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_selection), textCommand(frame, "Ship 5").?.payload.text.style.color);
}

test "a table that asks for alternate rows draws every second row on the alternate rows' surface, and a selected one as selected" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    harbor.alternate_rows = true;
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.click(&harbor, Harbor.declare, rowId(5));
    const frame = try driver.frame(&harbor, Harbor.declare, &.{});
    const alternate = tokens.colors.get(.idle).get(.surface_alternate);
    try testing.expectEqual(alternate, skinColor(.table_row_alternate, .idle));
    try testing.expectEqual(alternate, rectangleColorAt(frame, frame.rectOf(rowId(1)).?).?);
    try testing.expectEqual(alternate, rectangleColorAt(frame, frame.rectOf(rowId(3)).?).?);
    try testing.expect(rectangleColorAt(frame, frame.rectOf(rowId(2)).?) == null or !rectangleColorAt(frame, frame.rectOf(rowId(2)).?).?.eql(alternate));
    try testing.expectEqual(skinColor(.table_row_selected, .hovered), rectangleColorAt(frame, frame.rectOf(rowId(5)).?).?);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_surface), textCommand(frame, "Ship 3").?.payload.text.style.color);
}

test "the pointer over a row tints it at half the hover's strength" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.hover(&harbor, Harbor.declare, rowId(2));
    const frame = try driver.frame(&harbor, Harbor.declare, &.{});
    const tint = rectangleColorAt(frame, frame.rectOf(rowId(2)).?).?;
    const hover = tokens.colors.get(.hovered).get(.secondary_container);
    try testing.expectEqual(hover.r, tint.r);
    try testing.expect(tint.a < hover.a and tint.a > 0);
}

test "the arrows move the selection, Ctrl moves only the keyboard's row, and Enter activates it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(200);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.tabTo(&harbor, Harbor.declare, table_id.child("body"));
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.down});
    try testing.expectEqualSlices(u64, &.{0}, harbor.selection.keys());
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{ .down, .down });
    try testing.expectEqualSlices(u64, &.{2}, harbor.selection.keys());
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.up});
    try testing.expectEqualSlices(u64, &.{1}, harbor.selection.keys());

    driver.modifiers = .{ .control = true };
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{ .down, .down, .space });
    driver.modifiers = .{};
    try testing.expectEqualSlices(u64, &.{ 1, 3 }, harbor.selection.keys());
    var frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expect(frame.rectOf(rowId(3)) != null);
    const ring = widgets.skin.zuiStyle(.table_row_selected, .idle, &.{}).focus_ring.?;
    var rings: usize = 0;
    for (frame.commands()) |command| if (command.payload == .border and command.payload.border.color.eql(ring.color)) {
        rings += 1;
        const row = frame.rectOf(rowId(3)).?;
        try testing.expect(command.bounds.y <= row.y and command.bounds.y + command.bounds.height >= row.y + row.height);
    };
    try testing.expectEqual(1, rings);

    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.space});
    try testing.expectEqualSlices(u64, &.{3}, harbor.selection.keys());
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.numpad_enter});
    try testing.expectEqual(@as(?usize, 3), harbor.activated);

    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.page_down});
    const page = harbor.selection.keys()[0];
    try testing.expect(page > 6);
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.home});
    try testing.expectEqualSlices(u64, &.{0}, harbor.selection.keys());
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.page_up});
    try testing.expectEqualSlices(u64, &.{0}, harbor.selection.keys());
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.end});
    frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expectEqualSlices(u64, &.{199}, harbor.selection.keys());
    try testing.expect(frame.rectOf(rowId(199)) != null);
    try testing.expect(frame.rectOf(rowId(199)).?.y + frame.rectOf(rowId(199)).?.height <= frame.rectOf(table_id.child("body")).?.y + frame.rectOf(table_id.child("body")).?.height + 0.5);
}

test "a table adds a Ctrl-clicked row to its selection, selects a range with Shift, and activates a double-clicked row" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});

    _ = try driver.click(&harbor, Harbor.declare, rowId(2));
    driver.modifiers = .{ .control = true };
    _ = try driver.click(&harbor, Harbor.declare, rowId(5));
    try testing.expectEqualSlices(u64, &.{ 2, 5 }, harbor.selection.keys());
    _ = try driver.click(&harbor, Harbor.declare, rowId(2));
    try testing.expectEqualSlices(u64, &.{5}, harbor.selection.keys());

    driver.modifiers = .{ .shift = true };
    _ = try driver.click(&harbor, Harbor.declare, rowId(4));
    try testing.expectEqualSlices(u64, &.{ 2, 3, 4 }, harbor.selection.keys());
    driver.modifiers = .{ .shift = true, .control = true };
    _ = try driver.click(&harbor, Harbor.declare, rowId(6));
    try testing.expectEqualSlices(u64, &.{ 2, 3, 4, 5, 6 }, harbor.selection.keys());

    driver.modifiers = .{};
    _ = try driver.click(&harbor, Harbor.declare, rowId(1));
    try testing.expectEqual(@as(?usize, null), harbor.activated);
    _ = try driver.click(&harbor, Harbor.declare, rowId(1));
    try testing.expectEqual(@as(?usize, 1), harbor.activated);
    try testing.expectEqualSlices(u64, &.{1}, harbor.selection.keys());
}

test "a table adds to its selection with Ctrl or Super held, and with no other modifier" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});

    _ = try driver.click(&harbor, Harbor.declare, rowId(2));
    driver.modifiers = .{ .super = true };
    _ = try driver.click(&harbor, Harbor.declare, rowId(5));
    try testing.expectEqualSlices(u64, &.{ 2, 5 }, harbor.selection.keys());
    _ = try driver.click(&harbor, Harbor.declare, rowId(2));
    try testing.expectEqualSlices(u64, &.{5}, harbor.selection.keys());

    driver.modifiers = .{ .alt = true };
    _ = try driver.click(&harbor, Harbor.declare, rowId(7));
    try testing.expectEqualSlices(u64, &.{7}, harbor.selection.keys());
}

test "a Shift-click's range keeps the rows that fit the selection" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    harbor.selection = .init(harbor.selected_storage[0..4]);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.click(&harbor, Harbor.declare, rowId(0));
    driver.modifiers = .{ .shift = true };
    _ = try driver.click(&harbor, Harbor.declare, rowId(6));
    try testing.expectEqualSlices(u64, &.{ 0, 1, 2, 3 }, harbor.selection.keys());
    try testing.expectEqual(@as(u32, 1), harbor.selection.refused);
}

test "a table of rows in a slice selects through its own key" {
    const Rows = struct {
        const shown = [_]Ship{ .{ .number = 7 }, .{ .number = 3 } };
        var selected_storage: [2]u64 = undefined;
        var selection: KeySet = .init(&selected_storage);

        fn declare(_: *void, ui: *Ui) void {
            _ = data.table(ui, table_id, Ship, &shown, .{ .columns = &ship_columns, .selection = &selection, .key = Ship.key, .height = .fixed(200) });
        }
    };
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app = {};
    _ = try fixture.driver.frame(&app, Rows.declare, &.{});
    const frame = try fixture.driver.click(&app, Rows.declare, rowId(1));
    try testing.expectEqualSlices(u64, &.{1003}, Rows.selection.keys());
    try testing.expect(textCommand(frame, "Ship 7") != null);
    try testing.expect(textCommand(frame, "70") != null);
}

const NarrowHarbor = struct {
    fleet: Fleet = .{ .ships = 6 },

    fn declare(harbor: *NarrowHarbor, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(240), .height = .fixed(300) } } });
        _ = data.table(ui, table_id, Ship, harbor.fleet, .{ .columns = &ship_columns, .label = "Ships" });
        ui.close();
    }
};

test "columns wider together than their table keep their widths and scroll sideways, cutting no text short" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var harbor: NarrowHarbor = .{};
    _ = try fixture.driver.frame(&harbor, NarrowHarbor.declare, &.{});
    const frame = try fixture.driver.frame(&harbor, NarrowHarbor.declare, &.{});
    const table = frame.rectOf(table_id).?;
    try testing.expect(frame.rectOf(table_id.child("columns")).?.width > table.width);
    for (ship_columns[1..], 1..) |column, index| {
        try testing.expectApproxEqAbs(column.width.?, frame.rectOf(table_id.indexedChild("column", index)).?.width, 0.5);
    }
    try testing.expect(frame.rectOf(table_id.child("horizontal_track")) != null);
    var room: [8]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, .fromTokens(&tokens, .normal), &room);
    try testing.expectEqual(0, findings.countOf(.text_cut_short));
}

test "a table that scrolls both ways ends its rows' text where its bar is drawn, and its last row scrolls clear of the sideways bar's strip" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var harbor: NarrowHarbor = .{ .fleet = .{ .ships = 60 } };
    for (0..2) |_| _ = try fixture.driver.frame(&harbor, NarrowHarbor.declare, &.{});
    const body = table_id.child("body");
    fixture.ui.setScrollOffset(body, .{ 0, 1e6 });
    for (0..2) |_| _ = try fixture.driver.frame(&harbor, NarrowHarbor.declare, &.{});
    const frame = try fixture.driver.frame(&harbor, NarrowHarbor.declare, &.{});
    const last = frame.rectOf(rowId(59)).?;
    const strip = frame.rectOf(table_id.child("horizontal_track")).?;
    try testing.expect(last.y + last.height <= strip.y + 0.01);
    const columns = frame.rectOf(table_id.child("columns")).?;
    try testing.expectApproxEqAbs(columns.x + columns.width - data.widgets.scrollbarRoom(&fixture.ui), last.x + last.width, 0.01);
}

test "a numeric cell sits at its column's trailing edge, and the columns line up under their titles" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try fixture.driver.frame(&harbor, Harbor.declare, &.{});
    const frame = try fixture.driver.frame(&harbor, Harbor.declare, &.{});
    const tonnage_title = frame.rectOf(table_id.indexedChild("column", 2)).?;
    const cell = textCommand(frame, "40").?.bounds;
    try testing.expectApproxEqAbs(tonnage_title.x + tonnage_title.width, cell.x + cell.width, 1);
    const port_title = frame.rectOf(table_id.indexedChild("column", 1)).?;
    try testing.expectApproxEqAbs(port_title.x, textCommand(frame, "Oslo").?.bounds.x, 1);
    try testing.expectEqual(tokens.text_styles.get(.numeric).font, textCommand(frame, "40").?.payload.text.style.font);
}

const Cargo = struct {
    contents: []const u8,
    status: []const u8,
    crates: []const u8,

    fn contentsText(cargo: *const Cargo, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return cargo.contents;
    }

    fn statusText(cargo: *const Cargo, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return cargo.status;
    }

    fn cratesText(cargo: *const Cargo, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return cargo.crates;
    }
};

const cargo_columns = [_]zui_widgets_data.Column(Cargo){
    .{ .title = "Contents of the hold", .text = Cargo.contentsText },
    .{ .title = "Status at customs", .text = Cargo.statusText, .least_width = 8 },
    .{ .title = "Crates aboard", .text = Cargo.cratesText, .numeric = true },
    .{ .title = "Crates ashore", .text = Cargo.cratesText, .width = 72, .numeric = true },
};

const cargoes = [_]Cargo{
    .{ .contents = "Tea", .status = "Cleared", .crates = "12" },
    .{ .contents = "Donaudampfschifffahrtsgesellschaftskapitaensmuetze", .status = "On hold", .crates = "4" },
    .{ .contents = "Rice", .status = "Awaiting-inspection-by-the-harbor-master", .crates = "7" },
    .{ .contents = "Salt", .status = "Cleared", .crates = "123456789012345678901234567890" },
};

const CargoHold = struct {
    width: f32,
    sort: zui_widgets_data.Sort = .{},

    fn declare(hold: *CargoHold, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(hold.width), .height = .fixed(300) } } });
        _ = data.table(ui, table_id, Cargo, &cargoes, .{ .columns = &cargo_columns, .sort = &hold.sort });
        ui.close();
    }
};

test "every cell starts and ends where its column's title does, however long a word it or the title holds, and the sort arrow stays in its title" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    for (std.enums.values(zui.ReadingDirection)) |direction| for ([_]f32{ 1, 1.5, 2 }) |text_scale| {
        _ = try driver.frame({}, struct {
            fn nothing(_: void, _: *Ui) void {}
        }.nothing, &.{ .{ .environment = .{ .direction = direction } }, .{ .environment = .{ .text_scale = text_scale } } });
        for (zui_testing.reference_scales) |scale| for ([_]f32{ 200, 333, 420, 601, 900 }) |width| for (0..cargo_columns.len) |sorted_column| {
            driver.scale = @splat(scale);
            var hold: CargoHold = .{ .width = width, .sort = .{ .column = sorted_column } };
            for (0..2) |_| _ = try driver.frame(&hold, CargoHold.declare, &.{});
            const frame = try driver.frame(&hold, CargoHold.declare, &.{});
            errdefer std.debug.print("{t}, text at {d}, {d} wide at {d}, sorted by column {d}\n", .{ direction, text_scale, width, scale, sorted_column });
            try testing.expectEqual(null, try zui_testing.frame_queries.cellOffColumn(frame, table_id));

            const title = frame.lookup(table_id.indexedChild("column", sorted_column).hash).?;
            const title_rect = frame.inspect(title).rect;
            var parts = frame.children(title);
            while (parts.next()) |part| {
                const placed = frame.inspect(part).rect;
                try testing.expect(placed.x >= title_rect.x - 0.01 and placed.x + placed.width <= title_rect.x + title_rect.width + 0.01);
            }
        };
    };
}

test "a cell's text too long for its column ends in an ellipsis, and a number's stays at the trailing edge" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var hold: CargoHold = .{ .width = 480 };
    for (0..2) |_| _ = try fixture.driver.frame(&hold, CargoHold.declare, &.{});
    const frame = try fixture.driver.frame(&hold, CargoHold.declare, &.{});
    var cut_words: usize = 0;
    var cut_numbers: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload != .text) continue;
        const content = command.payload.text.content;
        if (!std.mem.endsWith(u8, content, "…")) continue;
        if (!std.mem.startsWith(u8, content, "123")) {
            cut_words += 1;
            continue;
        }
        const title = frame.rectOf(table_id.indexedChild("column", 2 + cut_numbers)).?;
        try testing.expectApproxEqAbs(title.x + title.width, command.bounds.x + command.bounds.width, 1);
        cut_numbers += 1;
    }
    try testing.expectEqual(2, cut_numbers);
    try testing.expect(cut_words >= 2);
    try testing.expect(frame.diagnostics.ok());
}

test "dragging a column's handle resizes it, kept to its least width, and so do the arrows" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    const handle = table_id.indexedChild("resize", 1);
    const handle_rect = fixture.ui.rectOf(handle).?;
    _ = try driver.drag(&harbor, Harbor.declare, handle, .{ 0.5, 0.5 }, .{ 0.5 + 40 / handle_rect.width, 0.5 });
    try testing.expectEqual(160, harbor.widths[1]);
    try testing.expect(harbor.shown.resized or harbor.widths[1] == 160);
    var frame = try driver.frame(&harbor, Harbor.declare, &.{});
    try testing.expectEqual(160, frame.rectOf(table_id.indexedChild("column", 1)).?.width);

    _ = try driver.drag(&harbor, Harbor.declare, handle, .{ 0.5, 0.5 }, .{ 0.5 - 400 / handle_rect.width, 0.5 });
    try testing.expectEqual(ship_columns[1].least_width, harbor.widths[1]);

    _ = try driver.tabTo(&harbor, Harbor.declare, handle);
    _ = try driver.pressKeys(&harbor, Harbor.declare, &.{ .right, .right });
    try testing.expectEqual(ship_columns[1].least_width + 32, harbor.widths[1]);
    frame = try driver.action(&harbor, Harbor.declare, handle, .{ .adjust = -1 });
    try testing.expectEqual(ship_columns[1].least_width + 16, harbor.widths[1]);
    frame = try driver.frame(&harbor, Harbor.declare, &.{});
    const node = try nodeOf(frame, handle);
    try testing.expectEqual(zui.SemanticRole.slider, node.role);
    try testing.expectEqualStrings("Width of Port", node.label);
}

test "a table's handle draws its line in the accent while dragged" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    const handle = table_id.indexedChild("resize", 0);
    const at = try driver.pointOn(handle, .{ 0.5, 0.5 });
    const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = at, .at = driver.now };
    _ = try driver.frame(&harbor, Harbor.declare, &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } } });
    const frame = try driver.frame(&harbor, Harbor.declare, &.{});
    const accent = tokens.colors.get(.pressed).get(.accent);
    var lines: usize = 0;
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(accent)) {
        lines += 1;
        try testing.expectEqual(1, command.bounds.width);
    };
    try testing.expectEqual(1, lines);
}

const Folder = struct {
    title: []const u8,
    id: u64,
    children: []const Folder = &.{},

    fn name(folder: *const Folder) []const u8 {
        return folder.title;
    }

    fn subfolders(folder: *const Folder) []const Folder {
        return folder.children;
    }

    fn key(folder: *const Folder) u64 {
        return folder.id;
    }
};

const folders = [_]Folder{
    .{ .title = "Projects", .id = 1, .children = &.{
        .{ .title = "Harbor", .id = 2 },
        .{ .title = "Field Guide", .id = 3, .children = &.{
            .{ .title = "Drafts", .id = 4 },
        } },
    } },
    .{ .title = "Archive", .id = 5, .children = &.{.{ .title = "2025", .id = 6 }} },
    .{ .title = "Shared", .id = 7 },
};

const tree_id: zui.Id = .of("folders");

const Browser = struct {
    expanded_storage: [8]u64 = undefined,
    expanded: KeySet = undefined,
    selected_storage: [8]u64 = undefined,
    selection: KeySet = undefined,
    shown: zui_widgets_data.Data(Ui, Widgets.Skin).TreeResult = .{},
    activated: ?u64 = null,

    fn init(browser: *Browser) void {
        browser.* = .{};
        browser.expanded = .init(&browser.expanded_storage);
        browser.selection = .init(&browser.selected_storage);
    }

    fn declare(browser: *Browser, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300) } } });
        browser.shown = data.tree(ui, tree_id, Folder, &folders, .{
            .expanded = &browser.expanded,
            .selection = &browser.selection,
            .label = Folder.name,
            .children = Folder.subfolders,
            .key = Folder.key,
            .accessible_label = "Folders",
        });
        if (browser.shown.activated) |key| browser.activated = key;
        ui.close();
    }
};

fn treeRow(key: u64) zui.Id {
    return zui_widgets_data.treeRowId(tree_id, key);
}

test "treeRowId gives every target the ids a 64-bit build gives, whatever the key's high bits" {
    const folder_tree: zui.Id = .of("folders");
    try testing.expectEqual(0x0def7677ae3ae220, zui_widgets_data.treeRowId(folder_tree, 0).hash);
    try testing.expectEqual(0xc12ce37103d68646, zui_widgets_data.treeRowId(folder_tree, 7).hash);
    try testing.expectEqual(0xaf82e5b4e74a448f, zui_widgets_data.treeRowId(folder_tree, 0xffff_ffff).hash);
    try testing.expectEqual(0x1bddd0157cdf9b49, zui_widgets_data.treeRowId(folder_tree, 0x1_0000_0000).hash);
    try testing.expectEqual(0x6b3634c09120dbed, zui_widgets_data.treeRowId(folder_tree, 0xdead_beef_0000_0042).hash);
}

test "a tree shows its roots, and Right expands a row and then moves into it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var browser: Browser = undefined;
    browser.init();
    var frame = try driver.frame(&browser, Browser.declare, &.{});
    try testing.expect(frame.rectOf(treeRow(1)) != null);
    try testing.expect(frame.rectOf(treeRow(2)) == null);
    try testing.expectEqual(zui.SemanticExpanded.collapsed, (try nodeOf(frame, treeRow(1))).state.expanded);
    try testing.expectEqual(zui.SemanticExpanded.none, (try nodeOf(frame, treeRow(7))).state.expanded);

    _ = try driver.tabTo(&browser, Browser.declare, tree_id);
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.right});
    try testing.expect(browser.expanded.contains(1));
    try testing.expect(browser.shown.expansion_changed);
    frame = try driver.frame(&browser, Browser.declare, &.{});
    try testing.expect(frame.rectOf(treeRow(2)) != null);
    try testing.expectEqual(zui.SemanticExpanded.expanded, (try nodeOf(frame, treeRow(1))).state.expanded);
    const indent = frame.rectOf(treeRow(2)).?;
    try testing.expect(textCommand(frame, "Harbor").?.bounds.x > textCommand(frame, "Projects").?.bounds.x);
    _ = indent;

    _ = try driver.pressKeys(&browser, Browser.declare, &.{.right});
    try testing.expectEqualSlices(u64, &.{2}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{ .down, .right, .right });
    try testing.expectEqualSlices(u64, &.{4}, browser.selection.keys());
    try testing.expect(browser.expanded.contains(3));
}

test "Left collapses a row or moves to its parent, Up and Down walk the rows shown, Home and End reach the ends" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var browser: Browser = undefined;
    browser.init();
    _ = browser.expanded.insert(1);
    _ = browser.expanded.insert(3);
    _ = try driver.frame(&browser, Browser.declare, &.{});
    _ = try driver.tabTo(&browser, Browser.declare, tree_id);
    _ = try driver.pressKeys(&browser, Browser.declare, &.{ .down, .down, .down });
    try testing.expectEqualSlices(u64, &.{4}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.left});
    try testing.expectEqualSlices(u64, &.{3}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.left});
    try testing.expect(!browser.expanded.contains(3));
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.left});
    try testing.expectEqualSlices(u64, &.{1}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.end});
    try testing.expectEqualSlices(u64, &.{7}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.up});
    try testing.expectEqualSlices(u64, &.{5}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.home});
    try testing.expectEqualSlices(u64, &.{1}, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.up});
    try testing.expectEqualSlices(u64, &.{1}, browser.selection.keys());
}

test "an asterisk expands every sibling of the keyboard's row" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var browser: Browser = undefined;
    browser.init();
    _ = try driver.frame(&browser, Browser.declare, &.{});
    _ = try driver.tabTo(&browser, Browser.declare, tree_id);
    _ = try driver.typeText(&browser, Browser.declare, "*");
    try testing.expectEqualSlices(u64, &.{ 1, 5 }, browser.expanded.keys());
}

test "a click selects a row, a click on its chevron opens it, and Ctrl moves only the keyboard's row" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var browser: Browser = undefined;
    browser.init();
    _ = try driver.frame(&browser, Browser.declare, &.{});
    _ = try driver.click(&browser, Browser.declare, treeRow(5));
    try testing.expectEqualSlices(u64, &.{5}, browser.selection.keys());
    try testing.expect(!browser.expanded.contains(5));
    _ = try driver.click(&browser, Browser.declare, treeRow(5).child("chevron"));
    try testing.expect(browser.expanded.contains(5));
    try testing.expectEqualSlices(u64, &.{5}, browser.selection.keys());
    const frame = try driver.frame(&browser, Browser.declare, &.{});
    try testing.expect(fixture.ui.focused(tree_id));
    try testing.expect((try nodeOf(frame, treeRow(5))).state.selected);
    try testing.expectEqual(skinColor(.tree_row_selected, .hovered), rectangleColorAt(frame, frame.rectOf(treeRow(5)).?).?);

    driver.modifiers = .{ .control = true };
    _ = try driver.pressKeys(&browser, Browser.declare, &.{ .down, .space });
    driver.modifiers = .{};
    try testing.expectEqualSlices(u64, &.{ 5, 6 }, browser.selection.keys());
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.numpad_enter});
    try testing.expectEqual(@as(?u64, 6), browser.activated);
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.space});
    try testing.expectEqualSlices(u64, &.{6}, browser.selection.keys());
}

test "a line marks the branch of the keyboard's row" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var browser: Browser = undefined;
    browser.init();
    _ = browser.expanded.insert(1);
    _ = browser.expanded.insert(3);
    _ = try driver.frame(&browser, Browser.declare, &.{});
    _ = try driver.tabTo(&browser, Browser.declare, tree_id);
    var frame = try driver.frame(&browser, Browser.declare, &.{});
    const guide = skinColor(.tree_guide, .idle);
    var lines: usize = 0;
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(guide)) {
        lines += 1;
    };
    try testing.expectEqual(0, lines);
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.down});
    frame = try driver.frame(&browser, Browser.declare, &.{});
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(guide)) {
        lines += 1;
        try testing.expectEqual(1, command.bounds.width);
    };
    try testing.expectEqual(3, lines);
}

test "in a right-to-left layout Left expands a tree's row and Right collapses it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var browser: Browser = undefined;
    browser.init();
    _ = try driver.frame(&browser, Browser.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    _ = try driver.tabTo(&browser, Browser.declare, tree_id);
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.left});
    try testing.expect(browser.expanded.contains(1));
    _ = try driver.pressKeys(&browser, Browser.declare, &.{.right});
    try testing.expect(!browser.expanded.contains(1));
}

const split_id: zui.Id = .of("mail");
const divider_id = split_id.child("divider");

const Mail = struct {
    list_width: f32 = 240,
    axis: zui_widgets_data.SplitAxis = .horizontal,
    resized: bool = false,

    fn declare(mail: *Mail, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(800), .height = .fixed(500) } } });
        const panes = data.splitPane(ui, split_id, &mail.list_width, .{ .axis = mail.axis, .least_pane_size = 200, .label = "List width" });
        widgets.label(ui, "Inbox");
        panes.second(ui);
        widgets.label(ui, "Message");
        panes.end(ui);
        mail.resized = panes.resized;
        ui.close();
    }
};

test "dragging the divider resizes the first pane, each kept to its least size" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var mail: Mail = .{};
    _ = try driver.frame(&mail, Mail.declare, &.{});
    var frame = try driver.frame(&mail, Mail.declare, &.{});
    try testing.expectEqual(240, frame.rectOf(split_id.child("first")).?.width);
    const hit = frame.rectOf(divider_id).?;
    _ = try driver.drag(&mail, Mail.declare, divider_id, .{ 0.5, 0.5 }, .{ 0.5 + 100 / hit.width, 0.5 });
    try testing.expectEqual(340, mail.list_width);
    frame = try driver.frame(&mail, Mail.declare, &.{});
    try testing.expectEqual(340, frame.rectOf(split_id.child("first")).?.width);
    try testing.expectApproxEqAbs(800 - 340 - 1, frame.rectOf(split_id.child("second")).?.width, 0.5);

    _ = try driver.drag(&mail, Mail.declare, divider_id, .{ 0.5, 0.5 }, .{ 0.5 + 1000 / hit.width, 0.5 });
    try testing.expectEqual(800 - 1 - 200, mail.list_width);
    _ = try driver.drag(&mail, Mail.declare, divider_id, .{ 0.5, 0.5 }, .{ 0.5 - 1000 / hit.width, 0.5 });
    try testing.expectEqual(200, mail.list_width);
}

test "the arrows move a focused divider by 16, and an assistive technology adjusts it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var mail: Mail = .{};
    _ = try driver.frame(&mail, Mail.declare, &.{});
    _ = try driver.tabTo(&mail, Mail.declare, divider_id);
    _ = try driver.pressKeys(&mail, Mail.declare, &.{ .right, .right });
    try testing.expectEqual(272, mail.list_width);
    try testing.expect(mail.resized);
    _ = try driver.pressKeys(&mail, Mail.declare, &.{.left});
    try testing.expectEqual(256, mail.list_width);
    var frame = try driver.action(&mail, Mail.declare, divider_id, .{ .adjust = 2 });
    try testing.expectEqual(288, mail.list_width);
    frame = try driver.frame(&mail, Mail.declare, &.{});
    const node = try nodeOf(frame, divider_id);
    try testing.expectEqual(zui.SemanticRole.slider, node.role);
    try testing.expectEqualStrings("List width", node.label);
    try testing.expectEqual(288, node.value.range.value);
    try testing.expect(node.actions.contains(.adjust) or node.actions.contains(.focus));

    mail.axis = .vertical;
    mail.list_width = 240;
    _ = try driver.frame(&mail, Mail.declare, &.{});
    _ = try driver.focus(&mail, Mail.declare, divider_id);
    _ = try driver.pressKeys(&mail, Mail.declare, &.{.down});
    try testing.expectEqual(256, mail.list_width);
    frame = try driver.frame(&mail, Mail.declare, &.{});
    try testing.expectEqual(256, frame.rectOf(split_id.child("first")).?.height);
}

test "the divider thickens in the accent once hovered a moment, asking for a frame at that moment" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var mail: Mail = .{};
    _ = try driver.frame(&mail, Mail.declare, &.{});
    _ = try driver.frame(&mail, Mail.declare, &.{});
    const accent = tokens.colors.get(.hovered).get(.accent);
    var frame = try driver.hover(&mail, Mail.declare, divider_id);
    frame = try driver.frame(&mail, Mail.declare, &.{});
    try testing.expect(fixture.ui.nextFrame() == .at);
    var lines: usize = 0;
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(accent)) {
        lines += 1;
    };
    try testing.expectEqual(0, lines);
    frame = try waitFor(driver, &mail, Mail.declare, 0.2);
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(accent)) {
        lines += 1;
        try testing.expectEqual(3, command.bounds.width);
    };
    try testing.expectEqual(1, lines);
}

test "in a right-to-left layout dragging the divider toward the start widens the first pane" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var mail: Mail = .{};
    _ = try driver.frame(&mail, Mail.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    const frame = try driver.frame(&mail, Mail.declare, &.{});
    const hit = frame.rectOf(divider_id).?;
    _ = try driver.drag(&mail, Mail.declare, divider_id, .{ 0.5, 0.5 }, .{ 0.5 - 60 / hit.width, 0.5 });
    try testing.expectEqual(300, mail.list_width);
}

const Editor = struct {
    width: f32 = 600,
    undone: u32 = 0,
    exported: u32 = 0,
    redo_disabled: bool = true,

    fn declare(editor: *Editor, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(editor.width) } } });
        var bar = data.toolbar(ui, .of("bar"), .{ .label = "Editing" });
        if (bar.item(ui, .of("bar.undo"), "Undo", .{})) editor.undone += 1;
        if (bar.item(ui, .of("bar.redo"), "Redo", .{ .disabled = editor.redo_disabled })) editor.undone -= 1;
        bar.separator(ui);
        _ = bar.item(ui, .of("bar.crop"), "Crop", .{});
        _ = bar.item(ui, .of("bar.rotate"), "Rotate", .{});
        bar.separator(ui);
        if (bar.item(ui, .of("bar.export"), "Export", .{})) editor.exported += 1;
        bar.end(ui);
        ui.close();
    }
};

test "a toolbar shows its items in groups, and a click chooses one" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var editor: Editor = .{};
    _ = try driver.frame(&editor, Editor.declare, &.{});
    var frame = try driver.frame(&editor, Editor.declare, &.{});
    for ([_][]const u8{ "bar.undo", "bar.redo", "bar.crop", "bar.rotate", "bar.export" }) |name| try testing.expect(frame.rectOf(.dynamic(name)) != null);
    try testing.expect(frame.rectOf(zui.Id.of("bar").child("more")) == null);
    const bar = frame.rectOf(.of("bar")).?;
    try testing.expectEqual(tokens.control_heights.get(.large), bar.height);
    const separator = skinColor(.toolbar_separator, .idle);
    var separators: usize = 0;
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(separator) and command.bounds.width == 1) {
        separators += 1;
    };
    try testing.expectEqual(2, separators);
    _ = try driver.click(&editor, Editor.declare, .of("bar.export"));
    try testing.expectEqual(1, editor.exported);
    _ = try driver.click(&editor, Editor.declare, .of("bar.redo"));
    try testing.expectEqual(0, editor.undone);
    frame = try driver.frame(&editor, Editor.declare, &.{});
    try testing.expectEqual(zui.SemanticRole.group, (try nodeOf(frame, .of("bar"))).role);
}

test "the items a toolbar has no room for move into a menu at its end, chosen from there" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var editor: Editor = .{ .width = 220 };
    _ = try driver.frame(&editor, Editor.declare, &.{});
    _ = try driver.frame(&editor, Editor.declare, &.{});
    var frame = try driver.frame(&editor, Editor.declare, &.{});
    const more = zui.Id.of("bar").child("more");
    try testing.expect(frame.rectOf(.of("bar.undo")) != null);
    try testing.expect(frame.rectOf(.of("bar.export")) == null);
    try testing.expect(frame.rectOf(more) != null);
    const bar = frame.rectOf(.of("bar")).?;
    const more_rect = frame.rectOf(more).?;
    try testing.expect(more_rect.x + more_rect.width <= bar.x + bar.width + 0.5);

    _ = try driver.click(&editor, Editor.declare, more);
    frame = try driver.frame(&editor, Editor.declare, &.{});
    try testing.expect(textCommand(frame, "Export") != null);
    var export_item: ?zui.Rect = null;
    for (frame.semantics()) |node| {
        if (node.role == .menu_item and std.mem.eql(u8, node.label, "Export")) export_item = node.bounds;
    }
    const at = export_item.?;
    const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ at.x + at.width / 2, at.y + at.height / 2 }, .at = driver.now };
    _ = try driver.frame(&editor, Editor.declare, &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } }, .{ .pointer_up = .{ .pointer = pointer } } });
    try testing.expectEqual(0, editor.exported);
    _ = try driver.frame(&editor, Editor.declare, &.{});
    try testing.expectEqual(1, editor.exported);
    _ = try driver.frame(&editor, Editor.declare, &.{});
    try testing.expectEqual(1, editor.exported);

    editor.width = 600;
    _ = try driver.frame(&editor, Editor.declare, &.{});
    _ = try driver.frame(&editor, Editor.declare, &.{});
    frame = try driver.frame(&editor, Editor.declare, &.{});
    try testing.expect(frame.rectOf(.of("bar.export")) != null);
    try testing.expect(frame.rectOf(more) == null);
}

test "a status bar sets its texts in the caption role on the sunken surface" {
    const Window = struct {
        fn declare(_: *void, ui: *Ui) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(500) } } });
            data.statusBar(ui, .of("status"), .{ .label = "Status" });
            data.statusText(ui, "12 files");
            data.statusText(ui, "Saved");
            ui.close();
            ui.close();
        }
    };
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app = {};
    const frame = try fixture.driver.frame(&app, Window.declare, &.{});
    const bar = frame.rectOf(.of("status")).?;
    try testing.expectEqual(24, bar.height);
    try testing.expectEqual(skinColor(.status_bar, .idle), rectangleColorAt(frame, bar).?);
    try testing.expectEqual(tokens.colors.get(.idle).get(.surface_chrome), skinColor(.status_bar, .idle));
    try testing.expectEqual(tokens.colors.get(.idle).get(.surface_chrome), skinColor(.toolbar, .idle));
    const saved = textCommand(frame, "Saved").?;
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_surface_muted), saved.payload.text.style.color);
    try testing.expectEqual(tokens.text_styles.get(.caption).size, saved.payload.text.style.size);
    const files = textCommand(frame, "12 files").?.bounds;
    try testing.expectApproxEqAbs(files.x + files.width + tokens.space(.l), saved.bounds.x, 0.5);
    try testing.expectEqualStrings("Status", (try nodeOf(frame, .of("status"))).label);
}

const palette_commands = [_]zui_widgets_data.Command{
    .{ .label = "Open file", .shortcut = "Ctrl+O", .group = "File" },
    .{ .label = "Export as PNG", .shortcut = "Ctrl+E", .group = "File" },
    .{ .label = "Export as JPEG", .group = "File" },
    .{ .label = "Toggle grid", .group = "View" },
};

const palette_id: zui.Id = .of("palette");
const palette_query_id = palette_id.child("query");

const Studio = struct {
    open: bool = false,
    in_dialog: bool = false,
    dialog_open: bool = true,
    query_bytes: [32]u8 = undefined,
    query: zui_widgets_data.Data(Ui, Widgets.Skin).EditableText = undefined,
    ran: ?usize = null,

    fn init(studio: *Studio) void {
        studio.* = .{};
        studio.query = .init(&studio.query_bytes, "stale");
    }

    fn declare(studio: *Studio, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both } });
        if (widgets.button(ui, .of("opener"), "Commands", .{})) studio.open = true;
        if (studio.in_dialog) {
            if (widgets.dialog(ui, .of("dialog"), &studio.dialog_open, .{ .title = "Edit" })) |shown| {
                studio.palette(ui);
                shown.end(ui);
            }
        } else studio.palette(ui);
        ui.close();
    }

    fn palette(studio: *Studio, ui: *Ui) void {
        if (data.commandPalette(ui, palette_id, &studio.open, &palette_commands, .{ .query = &studio.query })) |index| studio.ran = index;
    }
};

fn resultId(index: usize) zui.Id {
    return palette_id.indexedChild("result", index);
}

test "a command palette lists every command under its group, and typing filters it, the match in the accent" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var studio: Studio = undefined;
    studio.init();
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.click(&studio, Studio.declare, .of("opener"));
    var frame = try driver.frame(&studio, Studio.declare, &.{});
    try testing.expect(fixture.ui.focused(palette_query_id));
    try testing.expectEqualStrings("", studio.query.slice());
    for (0..palette_commands.len) |index| try testing.expect(frame.rectOf(resultId(index)) != null);
    try testing.expect(textCommand(frame, "File") != null and textCommand(frame, "View") != null);
    try testing.expect(textCommand(frame, "Ctrl+O") != null);
    try testing.expectEqual(zui.SemanticRole.dialog, (try nodeOf(frame, palette_id.child("panel"))).role);
    try testing.expect((try nodeOf(frame, resultId(0))).state.selected);
    frame = try waitFor(driver, &studio, Studio.declare, 0.5);
    const panel = frame.rectOf(palette_id.child("panel")).?;
    try testing.expectApproxEqAbs(driver.viewport[1] * 0.2, panel.y, 1);
    try testing.expectEqual(560, panel.width);

    _ = try driver.typeText(&studio, Studio.declare, "ex");
    frame = try driver.frame(&studio, Studio.declare, &.{});
    try testing.expect(frame.rectOf(resultId(0)) == null);
    try testing.expect(frame.rectOf(resultId(1)) != null and frame.rectOf(resultId(2)) != null);
    try testing.expect(frame.rectOf(resultId(3)) == null);
    const match = textCommand(frame, "Ex").?;
    try testing.expectEqual(tokens.text_styles.get(.body_strong).font, match.payload.text.style.font);
    try testing.expect(textCommand(frame, "port as JPEG") != null);
    var accent_matches: usize = 0;
    for (frame.commands()) |command| if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, "Ex") and command.payload.text.style.color.eql(tokens.colors.get(.idle).get(.on_surface_accent))) {
        accent_matches += 1;
    };
    try testing.expectEqual(1, accent_matches);

    _ = try driver.typeText(&studio, Studio.declare, "zz");
    frame = try driver.frame(&studio, Studio.declare, &.{});
    try testing.expect(textCommand(frame, "No command matches") != null);
}

test "Up and Down move a palette's selection, Enter runs it, and focus goes back to the opener" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var studio: Studio = undefined;
    studio.init();
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.focus(&studio, Studio.declare, .of("opener"));
    _ = try driver.pressKeys(&studio, Studio.declare, &.{.enter});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.pressKeys(&studio, Studio.declare, &.{ .down, .down, .up, .up, .up });
    var frame = try driver.frame(&studio, Studio.declare, &.{});
    try testing.expect((try nodeOf(frame, resultId(3))).state.selected);
    _ = try driver.pressKeys(&studio, Studio.declare, &.{.down});
    _ = try driver.pressKeys(&studio, Studio.declare, &.{.down});
    _ = try driver.pressKeys(&studio, Studio.declare, &.{.numpad_enter});
    try testing.expectEqual(@as(?usize, 1), studio.ran);
    try testing.expect(!studio.open);
    frame = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    try testing.expect(fixture.ui.focused(.of("opener")));
}

test "a click chooses a command, and Escape, the scrim and a dismiss action close the palette without one" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var studio: Studio = undefined;
    studio.init();
    _ = try driver.frame(&studio, Studio.declare, &.{});
    studio.open = true;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.click(&studio, Studio.declare, resultId(3));
    try testing.expectEqual(@as(?usize, 3), studio.ran);
    try testing.expect(!studio.open);

    studio.ran = null;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    studio.open = true;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.pressKeys(&studio, Studio.declare, &.{.escape});
    try testing.expect(!studio.open);

    _ = try driver.frame(&studio, Studio.declare, &.{});
    studio.open = true;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.clickAt(&studio, Studio.declare, palette_id.child("scrim"), .{ 0.5, 0.95 });
    try testing.expect(!studio.open);

    _ = try driver.frame(&studio, Studio.declare, &.{});
    studio.open = true;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.action(&studio, Studio.declare, palette_id.child("panel"), .dismiss);
    try testing.expect(!studio.open);
    try testing.expectEqual(@as(?usize, null), studio.ran);
}

test "a palette opened in a dialog floats above it, and its scrim takes the click meant for the dialog's" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var studio: Studio = undefined;
    studio.init();
    studio.in_dialog = true;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    studio.open = true;
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.clickAt(&studio, Studio.declare, zui.Id.of("dialog").child("scrim"), .{ 0.02, 0.98 });
    try testing.expect(!studio.open);
    try testing.expect(studio.dialog_open);
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.clickAt(&studio, Studio.declare, zui.Id.of("dialog").child("scrim"), .{ 0.02, 0.98 });
    try testing.expect(!studio.dialog_open);
}

const Lens = struct {
    camera: []const u8 = "X100V",
    exposure: f32 = 0.5,
    iso: u16 = 400,
    mode: enum { auto, manual } = .auto,
    raw: bool = false,
    serial: u32 = 7,
    crop: struct { width: u16 = 6000 } = .{},

    pub const zui_inspector = .{ .fields = .{ .exposure = .{ .min = 0, .max = 1 }, .iso = .{ .label = "ISO" }, .serial = .{ .hidden = true } } };
};

const grid_id: zui.Id = .of("grid");

const Darkroom = struct {
    lens: Lens = .{},
    changes: u32 = 0,

    fn declare(room: *Darkroom, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(500) } } });
        if (data.propertyGrid(ui, grid_id, &room.lens)) room.changes += 1;
        ui.close();
    }
};

fn changedDots(frame: anytype) usize {
    const accent = skinColor(.property_changed, .idle);
    var dots: usize = 0;
    for (frame.commands()) |command| if (command.payload == .rectangle and command.payload.rectangle.color.eql(accent) and command.bounds.width == 6) {
        dots += 1;
    };
    return dots;
}

test "a property grid edits each field in its editor, named as its zui_inspector says" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var room: Darkroom = .{};
    _ = try driver.frame(&room, Darkroom.declare, &.{});
    var frame = try driver.frame(&room, Darkroom.declare, &.{});
    try testing.expect(textCommand(frame, "ISO") != null);
    try testing.expect(textCommand(frame, "Camera") != null and textCommand(frame, "X100V") != null);
    try testing.expect(textCommand(frame, "Serial") == null);
    try testing.expectEqual(zui.SemanticRole.slider, (try nodeOf(frame, grid_id.child("exposure"))).role);
    try testing.expectEqual(zui.SemanticRole.toggle, (try nodeOf(frame, grid_id.child("raw"))).role);
    try testing.expectEqual(zui.SemanticRole.combo_box, (try nodeOf(frame, grid_id.child("mode"))).role);
    try testing.expectEqual(0, changedDots(frame));
    const label = textCommand(frame, "Exposure").?.bounds;
    const editor = frame.rectOf(grid_id.child("exposure")).?;
    try testing.expectApproxEqAbs(label.x + 200 + tokens.space(.m), editor.x, 1);

    _ = try driver.click(&room, Darkroom.declare, grid_id.child("raw"));
    try testing.expect(room.lens.raw);
    try testing.expectEqual(1, room.changes);
    frame = try driver.frame(&room, Darkroom.declare, &.{});
    try testing.expectEqual(1, changedDots(frame));

    _ = try driver.click(&room, Darkroom.declare, grid_id.child("crop"));
    frame = try driver.frame(&room, Darkroom.declare, &.{});
    try testing.expect(textCommand(frame, "Width") == null);
    _ = try driver.click(&room, Darkroom.declare, grid_id.child("crop"));
    frame = try driver.frame(&room, Darkroom.declare, &.{});
    try testing.expect(textCommand(frame, "Width") != null);
}

const Date = zui_widgets_data.Date;
const Time = zui_widgets_data.Time;

test "dates count their days across months, leap years and centuries, and know their weekday" {
    try testing.expectEqual(0, (Date{ .year = 1970, .month = 1, .day = 1 }).dayNumber());
    try testing.expectEqual(-1, (Date{ .year = 1969, .month = 12, .day = 31 }).dayNumber());
    try testing.expectEqual(11_016, (Date{ .year = 2000, .month = 2, .day = 29 }).dayNumber());
    for ([_]i64{ -800_000, -1, 0, 59, 11_016, 20_000, 2_932_896 }) |day| {
        try testing.expectEqual(day, Date.fromDayNumber(day).dayNumber());
    }
    try testing.expectEqual(zui_widgets_data.Weekday.thursday, (Date{ .year = 1970, .month = 1, .day = 1 }).weekday());
    try testing.expectEqual(zui_widgets_data.Weekday.friday, (Date{ .year = 2026, .month = 11, .day = 27 }).weekday());
    try testing.expect(Date.isLeapYear(2000) and !Date.isLeapYear(1900) and Date.isLeapYear(2024) and !Date.isLeapYear(2026));
    try testing.expectEqual(Date{ .year = 2024, .month = 2, .day = 29 }, (Date{ .year = 2024, .month = 1, .day = 31 }).addMonths(1));
    try testing.expectEqual(Date{ .year = 2025, .month = 11, .day = 30 }, (Date{ .year = 2026, .month = 11, .day = 30 }).addMonths(-12));
    try testing.expectEqual(Date{ .year = 2027, .month = 1, .day = 3 }, (Date{ .year = 2026, .month = 12, .day = 27 }).addDays(7));
    var buffer: [zui_widgets_data.iso_date_text_capacity]u8 = undefined;
    try testing.expectEqualStrings("2026-03-09", (Date{ .year = 2026, .month = 3, .day = 9 }).isoText(&buffer));
    try testing.expectEqual(Date{ .year = 2026, .month = 3, .day = 9 }, Date.parseIso(" 2026-03-09 ").?);
    try testing.expectEqual(@as(?Date, null), Date.parseIso("2026-02-30"));
    try testing.expectEqual(@as(?Date, null), Date.parseIso("2026-3-9"));
    try testing.expect((zui_widgets_data.DateRange{ .start = .{ .year = 2026, .month = 1, .day = 30 }, .end = .{ .year = 2026, .month = 2, .day = 2 } }).contains(.{ .year = 2026, .month = 2, .day = 1 }));
    var time_buffer: [zui_widgets_data.time_text_capacity]u8 = undefined;
    try testing.expectEqualStrings("23:45", Time.fromMinutes(-15).text(&time_buffer));
    try testing.expectEqual(Time{ .hour = 0, .minute = 5 }, Time.fromMinutes(Time.minutes_in_day + 5));
}

test "a drop zone's patterns take extensions and families of media types, ignoring case" {
    const accepts = zui_widgets_data.accepts;
    try testing.expect(accepts(&.{}, "anything"));
    try testing.expect(accepts(&.{"image/*"}, "/photos/Harbor.JPG"));
    try testing.expect(!accepts(&.{"image/*"}, "/photos/notes.txt"));
    try testing.expect(accepts(&.{ "image/*", ".pdf" }, "C:\\papers\\bill.PDF"));
    try testing.expect(!accepts(&.{".pdf"}, "/papers/pdf"));
    try testing.expect(!accepts(&.{".png"}, "/a.png/readme"));
    try testing.expect(accepts(&.{"*/*"}, "/a"));
}

const picker_id: zui.Id = .of("picker");
const picker_swatches = [_]zui.Color{ .rgb(0xd94f30), .rgb(0x2e9e6a), .rgb(0x8a8f98) };

const Atelier = struct {
    color: zui.Color = .rgb(0x3366ff),
    changes: u32 = 0,

    fn declare(atelier: *Atelier, ui: *Ui) void {
        if (data.colorPicker(ui, picker_id, &atelier.color, .{ .swatches = &picker_swatches })) atelier.changes += 1;
    }
};

fn lchOf(color: zui.Color) zui_color.Oklch {
    return zui_color.Oklch.fromColor(color);
}

test "the field takes lightness up and chroma across, keeping the hue, and its handle follows" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atelier: Atelier = .{};
    const hue = lchOf(atelier.color).hue_degrees;
    _ = try driver.frame(&atelier, Atelier.declare, &.{});
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("plane"), .{ 0, 0 });
    try testing.expectEqual(zui.Color.white, atelier.color);
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("plane"), .{ 0.999, 0.999 });
    try testing.expect(lchOf(atelier.color).lightness < 0.01);
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("plane"), .{ 0.25, 0.4 });
    const picked = lchOf(atelier.color);
    try testing.expectApproxEqAbs(0.6, picked.lightness, 0.01);
    try testing.expectApproxEqAbs(0.0825, picked.chroma, 0.005);
    try testing.expectApproxEqAbs(hue, picked.hue_degrees, 1);
    try testing.expectEqual(3, atelier.changes);
    const frame = try driver.frame(&atelier, Atelier.declare, &.{});
    const plane = frame.rectOf(picker_id.child("plane")).?;
    var found_handle = false;
    for (frame.commands()) |command| {
        if (command.payload != .rectangle or command.bounds.width != 18) continue;
        found_handle = @abs(command.bounds.x + 9 - (plane.x + plane.width * 0.25)) < 1 and @abs(command.bounds.y + 9 - (plane.y + plane.height * 0.4)) < 1;
        if (found_handle) break;
    }
    try testing.expect(found_handle);
}

test "a grey keeps the hue it had, so chroma brings the same hue back" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atelier: Atelier = .{};
    const hue = lchOf(atelier.color).hue_degrees;
    _ = try driver.frame(&atelier, Atelier.declare, &.{});
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("plane"), .{ 0, 0.5 });
    try testing.expect(lchOf(atelier.color).chroma < 0.002);
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("plane"), .{ 0.3, 0.5 });
    try testing.expectApproxEqAbs(hue, lchOf(atelier.color).hue_degrees, 1);
}

test "once focused the arrows move the field's handle, Page Up and Down by ten, Home and End to the chroma's ends" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atelier: Atelier = .{ .color = .rgb(0x7a869a) };
    const start = lchOf(atelier.color);
    _ = try driver.frame(&atelier, Atelier.declare, &.{});
    _ = try driver.tabTo(&atelier, Atelier.declare, picker_id.child("plane"));
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{ .up, .up });
    try testing.expectApproxEqAbs(start.lightness + 0.02, lchOf(atelier.color).lightness, 0.004);
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{.page_down});
    try testing.expectApproxEqAbs(start.lightness - 0.08, lchOf(atelier.color).lightness, 0.004);
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{.left});
    try testing.expectApproxEqAbs(start.chroma - 0.005, lchOf(atelier.color).chroma, 0.004);
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{.home});
    try testing.expect(lchOf(atelier.color).chroma < 0.002);
    const frame = try driver.action(&atelier, Atelier.declare, picker_id.child("plane"), .{ .adjust = 5 });
    _ = frame;
    try testing.expectApproxEqAbs(start.lightness - 0.03, lchOf(atelier.color).lightness, 0.004);
    const node = try nodeOf(try driver.frame(&atelier, Atelier.declare, &.{}), picker_id.child("plane"));
    try testing.expectEqual(zui.SemanticRole.slider, node.role);
    try testing.expect(std.mem.startsWith(u8, node.value.text, "Lightness "));
}

test "the hue strip and the opacity strip move with the pointer, the arrows, Page Up and Down, Home and End, and an adjust action" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atelier: Atelier = .{};
    _ = try driver.frame(&atelier, Atelier.declare, &.{});
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("hue"), .{ 0.5, 0.5 });
    try testing.expectApproxEqAbs(180, lchOf(atelier.color).hue_degrees, 3);
    _ = try driver.focus(&atelier, Atelier.declare, picker_id.child("hue"));
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{ .home, .page_up, .right });
    var frame = try driver.frame(&atelier, Atelier.declare, &.{});
    try testing.expectApproxEqAbs(11, (try nodeOf(frame, picker_id.child("hue"))).value.range.value, 0.01);
    _ = try driver.action(&atelier, Atelier.declare, picker_id.child("hue"), .{ .adjust = 4 });
    frame = try driver.frame(&atelier, Atelier.declare, &.{});
    try testing.expectApproxEqAbs(15, (try nodeOf(frame, picker_id.child("hue"))).value.range.value, 0.01);

    _ = try driver.focus(&atelier, Atelier.declare, picker_id.child("alpha"));
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{.home});
    try testing.expectEqual(0, atelier.color.a);
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{ .page_up, .up });
    try testing.expectEqual(28, atelier.color.a);
    _ = try driver.pressKeys(&atelier, Atelier.declare, &.{ .end, .page_down });
    try testing.expectEqual(230, atelier.color.a);
    _ = try driver.clickAt(&atelier, Atelier.declare, picker_id.child("alpha"), .{ 0.999, 0.5 });
    try testing.expectEqual(255, atelier.color.a);
    frame = try driver.frame(&atelier, Atelier.declare, &.{});
    try testing.expectEqual(zui.SemanticRole.slider, (try nodeOf(frame, picker_id.child("alpha"))).role);
}

test "a swatch chooses its exact color and is drawn selected while it is the color" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atelier: Atelier = .{};
    _ = try driver.frame(&atelier, Atelier.declare, &.{});
    _ = try driver.click(&atelier, Atelier.declare, picker_id.indexedChild("swatch", 1));
    try testing.expectEqual(picker_swatches[1], atelier.color);
    const frame = try driver.frame(&atelier, Atelier.declare, &.{});
    const chosen = try nodeOf(frame, picker_id.indexedChild("swatch", 1));
    try testing.expect(chosen.state.selected);
    try testing.expectEqualStrings("#2e9e6a", chosen.label);
    try testing.expect(!(try nodeOf(frame, picker_id.indexedChild("swatch", 0))).state.selected);
    try testing.expect(widgets.skin.zuiStyle(.color_swatch_selected, .idle, &.{}).border != null);
}

test "typing a color in hex or in OKLCh sets it once it reads as one" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atelier: Atelier = .{};
    _ = try driver.frame(&atelier, Atelier.declare, &.{});
    const frame = try driver.frame(&atelier, Atelier.declare, &.{});
    try testing.expect(textCommand(frame, "#3366ff") != null);
    _ = try driver.tabTo(&atelier, Atelier.declare, picker_id.child("hex"));
    _ = try driver.pressKeys(&atelier, Atelier.declare, &(.{.backspace} ** 7));
    _ = try driver.typeText(&atelier, Atelier.declare, "#2e9e");
    try testing.expectEqual(zui.Color.rgb(0x3366ff), atelier.color);
    _ = try driver.typeText(&atelier, Atelier.declare, "6a80");
    try testing.expectEqual(zui.Color.rgba(0x2e9e6a80), atelier.color);

    _ = try driver.tabTo(&atelier, Atelier.declare, picker_id.child("oklch"));
    _ = try driver.pressKeys(&atelier, Atelier.declare, &(.{.backspace} ** 24));
    _ = try driver.typeText(&atelier, Atelier.declare, "70% 0.1 30");
    const typed = lchOf(atelier.color);
    try testing.expectApproxEqAbs(0.7, typed.lightness, 0.01);
    try testing.expectApproxEqAbs(0.1, typed.chroma, 0.01);
    try testing.expectApproxEqAbs(30, typed.hue_degrees, 2);
    try testing.expectEqual(128, atelier.color.a);
}

test "a color picker edits an ExtendedColor, and mirrors its field and strips right to left" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    const Gallery = struct {
        color: zui.ExtendedColor = .rgb(0x3366ff),

        fn declare(gallery: *@This(), ui: *Ui) void {
            _ = data.colorPicker(ui, picker_id, &gallery.color, .{ .alpha = false });
        }
    };
    var gallery: Gallery = .{};
    _ = try driver.frame(&gallery, Gallery.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    _ = try driver.frame(&gallery, Gallery.declare, &.{});
    _ = try driver.clickAt(&gallery, Gallery.declare, picker_id.child("plane"), .{ 0.999, 0 });
    try testing.expectEqual(zui.ExtendedColor.white, gallery.color);
    _ = try driver.clickAt(&gallery, Gallery.declare, picker_id.child("hue"), .{ 0.25, 0.5 });
    _ = try driver.clickAt(&gallery, Gallery.declare, picker_id.child("plane"), .{ 0.75, 0.5 });
    const picked = zui_color.Oklch.fromExtendedColor(gallery.color);
    try testing.expectApproxEqAbs(270, picked.hue_degrees, 4);
    try testing.expectApproxEqAbs(0.0825, picked.chroma, 0.006);
    const frame = try driver.frame(&gallery, Gallery.declare, &.{});
    try testing.expect(frame.rectOf(picker_id.child("alpha")) == null);
}

const calendar_id: zui.Id = .of("calendar");
const november_12: Date = .{ .year = 2026, .month = 11, .day = 12 };

fn dayId(cell: usize) zui.Id {
    return calendar_id.indexedChild("day", cell);
}

const Almanac = struct {
    date: Date = november_12,
    range: zui_widgets_data.DateRange = .{ .start = november_12, .end = november_12 },
    ranged: bool = false,
    earliest: ?Date = null,
    latest: ?Date = null,
    names: *const zui_widgets_data.DateNames = &zui_widgets_data.english_date_names,
    jump_buttons: bool = true,
    today: Date = .{ .year = 2026, .month = 11, .day = 27 },
    today_mark: zui_widgets_data.TodayMark = .{},
    chosen: u32 = 0,

    fn declare(almanac: *Almanac, ui: *Ui) void {
        if (data.calendar(ui, calendar_id, &almanac.date, .{
            .range = if (almanac.ranged) &almanac.range else null,
            .today = almanac.today,
            .today_mark = almanac.today_mark,
            .earliest = almanac.earliest,
            .latest = almanac.latest,
            .names = almanac.names,
            .jump_buttons = almanac.jump_buttons,
        })) almanac.chosen += 1;
    }
};

const month_button_id = calendar_id.child("month_button");
const year_button_id = calendar_id.child("year_button");

fn expectHeading(frame: *const Ui.Frame, month: []const u8, year: []const u8) !void {
    try testing.expect(textCommand(frame, month) != null);
    try testing.expect(textCommand(frame, year) != null);
}

test "a calendar shows its month in weeks from Monday under the weekdays' names, today filled and ringed and the chosen day filled" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    const frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
    try testing.expect(textCommand(frame, "Mo") != null and textCommand(frame, "Su") != null);
    try testing.expectEqualStrings("Monday 26 October 2026", (try nodeOf(frame, dayId(0))).label);
    try testing.expectEqualStrings("Sunday 6 December 2026", (try nodeOf(frame, dayId(41))).label);
    const chosen = try nodeOf(frame, dayId(17));
    try testing.expectEqualStrings("Thursday 12 November 2026", chosen.label);
    try testing.expect(chosen.state.selected);
    try testing.expectEqual(zui.SemanticRole.option, chosen.role);
    try testing.expectEqual(zui.SemanticRole.list_box, (try nodeOf(frame, calendar_id.child("grid"))).role);
    try testing.expectEqual(skinColor(.calendar_day_selected, .idle), rectangleColorAt(frame, frame.rectOf(dayId(17)).?).?);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_accent), textCommand(frame, "12").?.payload.text.style.color);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_secondary_container), textWithin(frame, frame.rectOf(dayId(32)).?, "27").?.payload.text.style.color);
    const today_ring = widgets.skin.zuiStyle(.calendar_today, .idle, &.{}).border.?;
    try testing.expectEqual(tokens.colors.get(.idle).get(.accent), today_ring.color);
    try testing.expectEqual(1, today_ring.widths.top);
    try testing.expectEqual(tokens.colors.get(.idle).get(.on_surface_muted), textWithin(frame, frame.rectOf(dayId(0)).?, "26").?.payload.text.style.color);
    try testing.expectEqual(tokens.control_heights.get(.medium), frame.rectOf(dayId(17)).?.width);
}

fn borderWithin(frame: *const Ui.Frame, rect: zui.Rect) ?@TypeOf(frame.commands()[0]) {
    for (frame.commands()) |command| {
        const bounds = command.bounds;
        const inside = bounds.x >= rect.x and bounds.y >= rect.y and bounds.x + bounds.width <= rect.x + rect.width and bounds.y + bounds.height <= rect.y + rect.height;
        if (inside and command.payload == .border and command.payload.border.widths.top > 0) return command;
    }
    return null;
}

fn todayMarkInset() f32 {
    return widgets.skin.zuiStyle(.calendar_today, .idle, &.{}).border.?.widths.top + widgets.skin.zuiStyle(.calendar_today, .idle, &.{}).gap;
}

fn expectMarkInsideDay(mark: zui.Rect, day: zui.Rect) !void {
    const inset = todayMarkInset();
    try testing.expect(inset > 1);
    try testing.expectApproxEqAbs(day.x + inset, mark.x, 0.5);
    try testing.expectApproxEqAbs(day.y + inset, mark.y, 0.5);
    try testing.expectApproxEqAbs(day.width - 2 * inset, mark.width, 0.5);
}

test "today's ring is inset in its day, and shows over a chosen day and inside a range in the day's text color" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    const colors = tokens.colors.get(.idle);

    var on_chosen: Almanac = .{ .today = november_12, .today_mark = .{ .look = .ring } };
    _ = try driver.frame(&on_chosen, Almanac.declare, &.{});
    var frame = try driver.frame(&on_chosen, Almanac.declare, &.{});
    var day = frame.rectOf(dayId(17)).?;
    var ring = borderWithin(frame, day).?;
    try expectMarkInsideDay(ring.bounds, day);
    try testing.expectEqual(colors.get(.on_accent), ring.payload.border.color);
    try testing.expectEqual(colors.get(.on_accent), textWithin(frame, day, "12").?.payload.text.style.color);

    var in_range: Almanac = .{ .ranged = true, .range = .{ .start = .{ .year = 2026, .month = 11, .day = 10 }, .end = .{ .year = 2026, .month = 11, .day = 24 } }, .today = .{ .year = 2026, .month = 11, .day = 15 }, .today_mark = .{ .look = .ring } };
    _ = try driver.frame(&in_range, Almanac.declare, &.{});
    frame = try driver.frame(&in_range, Almanac.declare, &.{});
    day = frame.rectOf(dayId(20)).?;
    ring = borderWithin(frame, day).?;
    try expectMarkInsideDay(ring.bounds, day);
    try testing.expectEqual(colors.get(.on_accent_container), ring.payload.border.color);
    try testing.expectEqual(colors.get(.on_accent_container), textWithin(frame, day, "15").?.payload.text.style.color);

    var plain: Almanac = .{ .today_mark = .{ .look = .ring } };
    _ = try driver.frame(&plain, Almanac.declare, &.{});
    frame = try driver.frame(&plain, Almanac.declare, &.{});
    day = frame.rectOf(dayId(32)).?;
    ring = borderWithin(frame, day).?;
    try expectMarkInsideDay(ring.bounds, day);
    try testing.expectEqual(colors.get(.accent), ring.payload.border.color);
    try testing.expectEqual(colors.get(.on_surface_accent), textWithin(frame, day, "27").?.payload.text.style.color);
}

test "today's fill and its text color show over a chosen day, with a ring or without" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    const colors = tokens.colors.get(.idle);
    for ([_]zui_widgets_data.TodayMark.Look{ .fill, .fill_and_ring }) |look| {
        var almanac: Almanac = .{ .today = november_12, .today_mark = .{ .look = look } };
        _ = try driver.frame(&almanac, Almanac.declare, &.{});
        const frame = try driver.frame(&almanac, Almanac.declare, &.{});
        const day = frame.rectOf(dayId(17)).?;
        const inset = todayMarkInset();
        const fill: zui.Rect = .{ .x = day.x + inset, .y = day.y + inset, .width = day.width - 2 * inset, .height = day.height - 2 * inset };
        try testing.expectEqual(colors.get(.secondary_container), rectangleColorAt(frame, fill).?);
        try testing.expectEqual(colors.get(.on_secondary_container), textWithin(frame, day, "12").?.payload.text.style.color);
        const ring = borderWithin(frame, day);
        try testing.expectEqual(look == .fill_and_ring, ring != null);
        if (ring) |drawn| try testing.expectEqual(colors.get(.on_accent), drawn.payload.border.color);
    }
}

const TodayCalendar = struct {
    widgets: Widgets,
    date: Date,
    range: ?zui_widgets_data.DateRange,
    today: Date,
    today_mark: zui_widgets_data.TodayMark,

    fn declare(shown: *TodayCalendar, ui: *Ui) void {
        ui.open(.{ .layout = .{ .padding = .all(16) } });
        _ = zui_widgets_data.of(shown.widgets).calendar(ui, calendar_id, &shown.date, .{
            .range = if (shown.range) |*range| range else null,
            .today = shown.today,
            .today_mark = shown.today_mark,
        });
        ui.close();
    }
};

fn expectTodayOnItsWeeksLine(frame: *const Ui.Frame, today_cell: usize, plain_cell: usize) !void {
    var today_digits: [4]u8 = undefined;
    var plain_digits: [4]u8 = undefined;
    const today_number = std.fmt.bufPrint(&today_digits, "{d}", .{novemberDay(today_cell).day}) catch unreachable;
    const plain_number = std.fmt.bufPrint(&plain_digits, "{d}", .{novemberDay(plain_cell).day}) catch unreachable;
    const today_line = (textWithin(frame, frame.rectOf(dayId(today_cell)).?, today_number) orelse return error.TextNotDrawn).bounds;
    const plain_line = (textWithin(frame, frame.rectOf(dayId(plain_cell)).?, plain_number) orelse return error.TextNotDrawn).bounds;
    try testing.expectApproxEqAbs(plain_line.y, today_line.y, 0.001);
    try testing.expectApproxEqAbs(plain_line.height, today_line.height, 0.001);
}

test "today's number is on the line of its week's other days at every look, border width, spacing, text size and scale, alone, over a chosen day and in a range" {
    const Place = struct { date: Date, range: ?zui_widgets_data.DateRange, today_cell: usize, plain_cell: usize };
    const places = [_]Place{
        .{ .date = november_12, .range = null, .today_cell = 32, .plain_cell = 30 },
        .{ .date = november_12, .range = null, .today_cell = 17, .plain_cell = 15 },
        .{ .date = november_12, .range = .{ .start = novemberDay(15), .end = novemberDay(29) }, .today_cell = 20, .plain_cell = 14 },
        .{ .date = november_12, .range = .{ .start = novemberDay(15), .end = novemberDay(29) }, .today_cell = 29, .plain_cell = 31 },
    };
    for (std.enums.values(zui_design.BorderWidthStep)) |border_width| {
        for (std.enums.values(zui.design.Density)) |spacing| {
            for (std.enums.values(zui_design.TextScale)) |text_scale| {
                const axes: zui_design.Axes = .{ .border_width = border_width, .spacing = spacing, .text_scale = text_scale };
                var resolved: zui.design.Tokens(Ui, void) = .{};
                _ = zui_design.resolve(zui_design.default, axes.preferences(zui_design.default.factors, .{}), &resolved);
                for (zui_testing.reference_scales) |scale| {
                    var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
                    for (axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };
                    var fixture: Fixture = .{};
                    try fixture.init();
                    defer fixture.deinit();
                    fixture.driver.scale = @splat(scale);
                    var first_frame = true;
                    for ([_]zui_widgets_data.TodayMark.Look{ .ring, .fill, .fill_and_ring }) |look| {
                        for (places) |place| {
                            var shown: TodayCalendar = .{ .widgets = .{ .skin = .{ .tokens = &resolved } }, .date = place.date, .range = place.range, .today = novemberDay(place.today_cell), .today_mark = .{ .look = look } };
                            _ = try fixture.driver.frame(&shown, TodayCalendar.declare, if (first_frame) &events else &.{});
                            first_frame = false;
                            const frame = try fixture.driver.frame(&shown, TodayCalendar.declare, &.{});
                            expectTodayOnItsWeeksLine(frame, place.today_cell, place.plain_cell) catch |failure| {
                                std.debug.print("today in cell {d} against cell {d}, {t} look, at {any}, scale {d}\n", .{ place.today_cell, place.plain_cell, look, axes, scale });
                                return failure;
                            };
                        }
                    }
                }
            }
        }
    }
}

test "today's mark defaults to a fill inside a ring, with a tooltip, in a calendar and a date picker" {
    const mark: zui_widgets_data.TodayMark = .{};
    try testing.expectEqual(zui_widgets_data.TodayMark.Look.fill_and_ring, mark.look);
    try testing.expect(mark.tooltip);
    const calendar_options: @TypeOf(data).CalendarOptions = .{};
    try testing.expectEqual(mark, calendar_options.today_mark);
    const picker_options: @TypeOf(data).DatePickerOptions = .{};
    try testing.expectEqual(mark, picker_options.today_mark);
}

test "today's tooltip names the day in the application's word by default, and not once turned off" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    const french_names: zui_widgets_data.DateNames = .{ .today = "Aujourd'hui" };
    var asked: Almanac = .{ .names = &french_names };
    _ = try driver.frame(&asked, Almanac.declare, &.{});
    _ = try driver.hover(&asked, Almanac.declare, dayId(32));
    var frame = try waitFor(driver, &asked, Almanac.declare, 0.6);
    frame = try waitFor(driver, &asked, Almanac.declare, tokens.motion.popover_enter.duration);
    try testing.expectEqualStrings("Aujourd'hui", (try nodeOf(frame, dayId(32).child("tooltip"))).label);

    var unasked: Almanac = .{ .today_mark = .{ .tooltip = false } };
    _ = try driver.frame(&unasked, Almanac.declare, &.{});
    _ = try driver.hover(&unasked, Almanac.declare, dayId(32));
    frame = try waitFor(driver, &unasked, Almanac.declare, 0.6);
    try testing.expectEqual(@as(?zui.Rect, null), frame.rectOf(dayId(32).child("tooltip")));
}

test "a click chooses a day, and the buttons move to the month before and after" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.click(&almanac, Almanac.declare, dayId(20));
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 15 }, almanac.date);
    try testing.expectEqual(1, almanac.chosen);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "December", "2026");
    try testing.expectEqualStrings("Next month", (try nodeOf(frame, calendar_id.child("next"))).label);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("previous"));
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("previous"));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "October", "2026");
    _ = try driver.click(&almanac, Almanac.declare, dayId(40));
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 7 }, almanac.date);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
}

const jump_today_id = calendar_id.child("jump_today");
const jump_chosen_day_id = calendar_id.child("jump_chosen_day");
const jump_range_start_id = calendar_id.child("jump_range_start");
const jump_range_end_id = calendar_id.child("jump_range_end");

fn expectJumpsShown(frame: *const Ui.Frame, today: bool, chosen_day: bool, range_start: bool, range_end: bool) !void {
    try testing.expectEqual(today, frame.rectOf(jump_today_id) != null);
    try testing.expectEqual(chosen_day, frame.rectOf(jump_chosen_day_id) != null);
    try testing.expectEqual(range_start, frame.rectOf(jump_range_start_id) != null);
    try testing.expectEqual(range_end, frame.rectOf(jump_range_end_id) != null);
}

test "a calendar's today and chosen day buttons show only out of view, and each moves the view there" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectJumpsShown(frame, false, false, false, false);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectJumpsShown(frame, true, true, false, false);
    const chosen_button = try nodeOf(frame, jump_chosen_day_id);
    try testing.expectEqual(zui.SemanticRole.button, chosen_button.role);
    try testing.expectEqualStrings("Chosen", chosen_button.label);
    try testing.expectEqualStrings("2026-11-12", chosen_button.value.text);
    try testing.expectEqualStrings("Today", (try nodeOf(frame, jump_today_id)).label);
    try testing.expect(textCommand(frame, "Today") != null);

    _ = try driver.click(&almanac, Almanac.declare, jump_today_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
    try expectJumpsShown(frame, false, false, false, false);
    try testing.expect(zui.Id.eql(driver.ui.focusedId(), calendar_id.child("grid")));
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 12 }, almanac.date);

    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("previous"));
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("previous"));
    _ = try driver.click(&almanac, Almanac.declare, jump_chosen_day_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .down, .enter });
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 19 }, almanac.date);
}

test "a calendar's range buttons show a range's ends out of view, the end only in another month than the start's" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{ .ranged = true, .range = .{ .start = .{ .year = 2026, .month = 10, .day = 20 }, .end = .{ .year = 2026, .month = 12, .day = 15 } } };
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectJumpsShown(frame, false, false, true, true);
    _ = try driver.click(&almanac, Almanac.declare, jump_range_start_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "October", "2026");
    try expectJumpsShown(frame, true, false, false, true);
    _ = try driver.click(&almanac, Almanac.declare, jump_range_end_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "December", "2026");
    try expectJumpsShown(frame, true, false, true, false);

    almanac.range = .{ .start = .{ .year = 2026, .month = 10, .day = 20 }, .end = .{ .year = 2026, .month = 10, .day = 25 } };
    _ = try driver.click(&almanac, Almanac.declare, jump_range_start_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "October", "2026");
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
    try expectJumpsShown(frame, false, false, true, false);
}

test "a calendar keeps its size whichever jump buttons show, and without them has no row" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    const none_shown = frame.rectOf(calendar_id).?;
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectJumpsShown(frame, true, true, false, false);
    try testing.expectEqual(none_shown.width, frame.rectOf(calendar_id).?.width);
    try testing.expectEqual(none_shown.height, frame.rectOf(calendar_id).?.height);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("month_button"));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expectEqual(none_shown.height, frame.rectOf(calendar_id).?.height);
    _ = try driver.click(&almanac, Almanac.declare, jump_today_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
    try testing.expect(textCommand(frame, "Mo") != null);

    var plain: Almanac = .{ .jump_buttons = false };
    _ = try driver.frame(&plain, Almanac.declare, &.{});
    _ = try driver.click(&plain, Almanac.declare, calendar_id.child("next"));
    frame = try driver.frame(&plain, Almanac.declare, &.{});
    try expectJumpsShown(frame, false, false, false, false);
    try testing.expect(frame.rectOf(calendar_id).?.height < none_shown.height);
}

test "a calendar's jump buttons use the application's words" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    const names: zui_widgets_data.DateNames = .{ .show_today = "Aujourd'hui", .show_chosen_day = "Choisi" };
    var almanac: Almanac = .{ .names = &names };
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    const frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expectEqualStrings("Aujourd'hui", (try nodeOf(frame, jump_today_id)).label);
    try testing.expect(textCommand(frame, "Choisi") != null);
}

fn keyWith(key: zui.Key, modifiers: zui.Modifiers) [2]zui.Event {
    return .{ .{ .key_down = .{ .key = key, .modifiers = modifiers, .at = .zero } }, .{ .key_up = .{ .key = key, .modifiers = modifiers, .at = .zero } } };
}

test "the arrows move the keyboard's day, Home and End to its week's ends, Page Up and Down a month, with Shift a year, and Enter chooses" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.focus(&almanac, Almanac.declare, calendar_id.child("grid"));
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .right, .down, .enter });
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 20 }, almanac.date);
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .home, .space });
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 16 }, almanac.date);
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .end, .up, .left, .enter });
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 14 }, almanac.date);
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .page_down, .numpad_enter });
    try testing.expectEqual(Date{ .year = 2026, .month = 12, .day = 14 }, almanac.date);
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "December", "2026");
    _ = try driver.frame(&almanac, Almanac.declare, &keyWith(.page_up, .{ .shift = true }));
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    try testing.expectEqual(Date{ .year = 2025, .month = 12, .day = 14 }, almanac.date);
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .page_up, .enter });
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2025");
    try testing.expectEqual(6, almanac.chosen);
}

const IconedAlmanac = struct {
    date: Date = november_12,

    fn declare(almanac: *IconedAlmanac, ui: *Ui) void {
        _ = iconed_data.calendar(ui, calendar_id, &almanac.date, .{});
    }
};

test "a calendar's month buttons draw chevrons as icons, and right to left each points the other way" {
    var buffer: [4]u8 = undefined;
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        var almanac: IconedAlmanac = .{};
        _ = try fixture.driver.frame(&almanac, IconedAlmanac.declare, &.{.{ .environment = .{ .direction = direction } }});
        const frame = try fixture.driver.frame(&almanac, IconedAlmanac.declare, &.{});
        const previous = frame.rectOf(calendar_id.child("previous")).?;
        const next = frame.rectOf(calendar_id.child("next")).?;
        const rtl = direction == .right_to_left;
        try testing.expectEqual(rtl, previous.x > next.x);
        const toward_start = iconContent(if (rtl) .chevron_right else .chevron_left, &buffer);
        try testing.expect(textWithin(frame, previous, toward_start) != null);
        const toward_end = iconContent(if (rtl) .chevron_left else .chevron_right, &buffer);
        try testing.expect(textWithin(frame, next, toward_end) != null);
        try testing.expectEqual(0, frame.diagnostics.missing_icons);
        try testing.expect(textCommand(frame, "<") == null and textCommand(frame, ">") == null);
    }
}

test "in a right-to-left layout Left moves a calendar's keyboard day forward" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{.{ .environment = .{ .direction = .right_to_left } }});
    _ = try driver.focus(&almanac, Almanac.declare, calendar_id.child("grid"));
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .left, .enter });
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 13 }, almanac.date);
}

test "a range starts at one choice and ends at the next, either way round, banding the days between" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{ .ranged = true };
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.click(&almanac, Almanac.declare, dayId(22));
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 17 }, almanac.range.start);
    try testing.expectEqual(almanac.range.start, almanac.range.end);
    _ = try driver.click(&almanac, Almanac.declare, dayId(10));
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 5 }, almanac.range.start);
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 17 }, almanac.range.end);
    const frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expectEqual(skinColor(.calendar_day_selected, .hovered), rectangleColorAt(frame, frame.rectOf(dayId(10)).?).?);
    try testing.expectEqual(null, rectangleColorAt(frame, frame.rectOf(dayId(15)).?));
    try expectSeamlessRange(frame, 10, 22, .{});
    try testing.expect((try nodeOf(frame, dayId(15))).state.selected);
    try testing.expect(!(try nodeOf(frame, dayId(23))).state.selected);
    const band = widgets.skin.zuiStyle(.calendar_day_in_range, .idle, &.{});
    try testing.expectEqual(zui.CornerRadius.zero, band.corner_radius);
    _ = try driver.click(&almanac, Almanac.declare, dayId(30));
    try testing.expectEqual(almanac.range.start, almanac.range.end);
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 25 }, almanac.range.start);
}

/// The days of November 2026 as the calendar's cells, from Monday 26 October.
fn novemberDay(cell: usize) Date {
    return .{ .year = 2026, .month = 11, .day = @intCast(cell - 5) };
}

fn sameBounds(a: zui.Rect, b: zui.Rect) bool {
    return @abs(a.x - b.x) < 1 and @abs(a.y - b.y) < 1 and @abs(a.width - b.width) < 1 and @abs(a.height - b.height) < 1;
}

fn holds(outer: zui.Rect, inner: zui.Rect) bool {
    return inner.x >= outer.x - 1 and inner.y >= outer.y - 1 and inner.x + inner.width <= outer.x + outer.width + 1 and inner.y + inner.height <= outer.y + outer.height + 1;
}

const BandPiece = struct { bounds: zui.Rect, command: usize };

fn byLeft(_: void, a: BandPiece, b: BandPiece) bool {
    return a.bounds.x < b.bounds.x;
}

/// The fills a week's band draws: each rectangle or gradient within the
/// band's row that is not a range end's own box.
fn bandPieces(frame: anytype, row: zui.Rect, ends: [2]zui.Rect, room: []BandPiece) []BandPiece {
    var count: usize = 0;
    for (frame.commands(), 0..) |command, index| {
        const tag = @tagName(command.payload);
        if (!std.mem.eql(u8, tag, "rectangle") and !std.mem.eql(u8, tag, "gradient")) continue;
        if (command.bounds.width <= 0 or !holds(row, command.bounds)) continue;
        if (sameBounds(command.bounds, ends[0]) or sameBounds(command.bounds, ends[1])) continue;
        room[count] = .{ .bounds = command.bounds, .command = index };
        count += 1;
    }
    const pieces = room[0..count];
    std.mem.sort(BandPiece, pieces, {}, byLeft);
    return pieces;
}

fn commandAt(frame: anytype, bounds: zui.Rect) ?usize {
    for (frame.commands(), 0..) |command, index| {
        if (command.payload == .rectangle and sameBounds(command.bounds, bounds)) return index;
    }
    return null;
}

/// How much of the band's edge piece, half a day where the row has room, a
/// short fade fills; the rest, at the row's edge, is empty.
const short_fade_share = 0.5;
const short_fade_gap_share = 0.25;

/// The range from cell `first` to cell `last` draws one band a row, its
/// pieces side by side with no gap, reaching from each end's center, beneath
/// it, or toward the row's edge where the range runs on, a short fade
/// stopping short of it by half its edge piece.
fn expectSeamlessRange(frame: anytype, first: usize, last: usize, band: zui_widgets_data.RangeBand) !void {
    const ends: [2]zui.Rect = .{ frame.rectOf(dayId(first)).?, frame.rectOf(dayId(last)).? };
    const step = 1 / @max(frame.params.scale[0], 1);
    var banded: usize = 0;
    for (0..6) |week| {
        const week_band = frame.rectOf(calendar_id.indexedChild("band", week));
        if (week < first / 7 or week > last / 7) {
            try testing.expectEqual(null, week_band);
            continue;
        }
        const row = week_band orelse return error.RowWithoutBand;
        banded += 1;
        var room: [32]BandPiece = undefined;
        const pieces = bandPieces(frame, row, ends, &room);
        try testing.expect(pieces.len > 0);
        for (pieces[0 .. pieces.len - 1], pieces[1..]) |before, after| {
            try testing.expectApproxEqAbs(before.bounds.x + before.bounds.width, after.bounds.x, 0.001);
            try testing.expectApproxEqAbs(before.bounds.y, after.bounds.y, 0.001);
            try testing.expectApproxEqAbs(before.bounds.height, after.bounds.height, 0.001);
        }
        const left = pieces[0].bounds.x;
        const right = pieces[pieces.len - 1].bounds.x + pieces[pieces.len - 1].bounds.width;
        const top = pieces[0].bounds.y;
        const bottom = top + pieces[0].bounds.height;
        var edges_at_ends: usize = 0;
        for (ends, [2]usize{ first, last }) |end, cell| {
            if (cell / 7 != week) continue;
            const center = end.x + end.width / 2;
            const middle = end.y + end.height / 2;
            const joining_edge = if (@abs(left - center) < @abs(right - center)) left else right;
            try testing.expectApproxEqAbs(center, joining_edge, step + 0.001);
            try testing.expect(top <= middle and bottom >= middle);
            for (pieces) |piece| try testing.expect(piece.command < commandAt(frame, end).?);
            edges_at_ends += 1;
        }
        const start_column: f32 = if (first / 7 < week) 0 else @as(f32, @floatFromInt(first % 7)) + 0.5;
        const end_column: f32 = if (last / 7 > week) 7 else @as(f32, @floatFromInt(last % 7)) + 0.5;
        const edge_days = @min(0.5, (end_column - start_column) / 2);
        const edge_gap: f32 = if (band.across_rows == .short_fade) edge_days * short_fade_share * ends[0].width else 0;
        const row_edges = @as(usize, @intFromBool(@abs(left - (row.x + edge_gap)) <= step + 0.001)) + @intFromBool(@abs(right - (row.x + row.width - edge_gap)) <= step + 0.001);
        try testing.expectEqual(2, edges_at_ends + row_edges);
    }
    try testing.expectEqual(last / 7 - first / 7 + 1, banded);
}

fn RangedCalendar(comptime ContextType: type) type {
    return struct {
        const Shown = @This();
        widgets: zui_widgets.Widgets(ContextType, zui_widgets.DesignSkin(ContextType)),
        range: zui_widgets_data.DateRange,
        band: zui_widgets_data.RangeBand = .{},

        fn declare(shown: *Shown, ui: *ContextType) void {
            ui.open(.{ .layout = .{ .padding = .all(16) } });
            var date = shown.range.start;
            _ = zui_widgets_data.of(shown.widgets).calendar(ui, calendar_id, &date, .{ .range = &shown.range, .range_band = shown.band });
            ui.close();
        }
    };
}

/// Draws the range under `design` at `axes`, and checks it is seamless.
fn expectSeamlessUnder(comptime ContextType: type, design: zui.design.Design, axes: zui_design.Axes, scale: f32, band: zui_widgets_data.RangeBand, first: usize, last: usize) !void {
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(design, axes.preferences(design.factors, .{}), &resolved);
    var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
    for (axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };
    var shown: RangedCalendar(ContextType) = .{ .widgets = .{ .skin = .{ .tokens = &resolved } }, .range = .{ .start = novemberDay(first), .end = novemberDay(last) }, .band = band };
    var fixture: FixtureOf(ContextType) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.driver.scale = @splat(scale);
    _ = try fixture.driver.frame(&shown, RangedCalendar(ContextType).declare, &events);
    const frame = try fixture.driver.frame(&shown, RangedCalendar(ContextType).declare, &.{});
    expectSeamlessRange(frame, first, last, band) catch |failure| {
        std.debug.print("range {d}..{d} at {any}, scale {d}, band {any}\n", .{ first, last, axes, scale, band });
        return failure;
    };
}

fn designWithEnds(shape: zui.CornerShape, size: zui.design.CornerSize) zui.design.Design {
    var design = zui_design.default;
    design.factors.corner_shape = shape;
    design.shapes.set(.indicator, size);
    return design;
}

const GradientUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true }, .commands = .initOne(.gradient) });

test "a range draws one seamless band a row at every corner shape and size, border width, spacing, text size and direction" {
    for (std.enums.values(zui.CornerShape)) |shape| {
        for (std.enums.values(zui.design.CornerSize)) |size| {
            const design = designWithEnds(shape, size);
            for (std.enums.values(zui_design.BorderWidthStep)) |border_width| {
                for (std.enums.values(zui.design.Density)) |spacing| {
                    for (std.enums.values(zui_design.TextScale)) |text_scale| {
                        for (std.enums.values(zui.ReadingDirection)) |direction| {
                            const axes: zui_design.Axes = .{ .border_width = border_width, .spacing = spacing, .text_scale = text_scale, .direction = direction };
                            try expectSeamlessUnder(Ui, design, axes, 1, .{}, 10, 24);
                        }
                    }
                }
            }
        }
    }
}

test "every treatment of a range's band stays seamless, in steps or a gradient, at fractional scales" {
    const treatments = [_]zui_widgets_data.RangeBand{
        .{},
        .{ .height = 1 },
        .{ .across_rows = .fade },
        .{ .across_rows = .square },
        .{ .across_rows = .round },
        .{ .blend_ends = true },
        .{ .bordered = true },
        .{ .height = 0.75, .bordered = true, .across_rows = .round },
    };
    const ranges = [_][2]usize{ .{ 10, 24 }, .{ 17, 23 }, .{ 13, 14 }, .{ 15, 18 }, .{ 6, 7 } };
    for (std.enums.values(zui.CornerShape)) |shape| {
        for ([_]zui.design.CornerSize{ .square, .smooth, .bubble }) |size| {
            const design = designWithEnds(shape, size);
            for (treatments) |band| {
                for (std.enums.values(zui.ReadingDirection)) |direction| {
                    for ([_]f32{ 1, 1.25, 1.5 }) |scale| {
                        for (ranges) |range| {
                            try expectSeamlessUnder(Ui, design, .{ .direction = direction }, scale, band, range[0], range[1]);
                            try expectSeamlessUnder(GradientUi, design, .{ .direction = direction }, scale, band, range[0], range[1]);
                        }
                    }
                }
            }
        }
    }
}

test "a range across two rows draws a band in each, and across three, in each of three" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{ .ranged = true, .range = .{ .start = novemberDay(17), .end = novemberDay(23) } };
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectSeamlessRange(try driver.frame(&almanac, Almanac.declare, &.{}), 17, 23, .{});
    almanac.range = .{ .start = novemberDay(10), .end = novemberDay(24) };
    try expectSeamlessRange(try driver.frame(&almanac, Almanac.declare, &.{}), 10, 24, .{});
}

test "a bordered range outlines its band and its ends at the design's border width" {
    for (std.enums.values(zui_design.BorderWidthStep)) |border_width| {
        const axes: zui_design.Axes = .{ .border_width = border_width };
        var resolved: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, axes.preferences(zui_design.default.factors, .{}), &resolved);
        var shown: RangedCalendar(Ui) = .{ .widgets = .{ .skin = .{ .tokens = &resolved } }, .range = .{ .start = novemberDay(10), .end = novemberDay(24) }, .band = .{ .bordered = true, .across_rows = .square } };
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        _ = try fixture.driver.frame(&shown, RangedCalendar(Ui).declare, &.{});
        const frame = try fixture.driver.frame(&shown, RangedCalendar(Ui).declare, &.{});
        const width = resolved.state_outline_width;
        const end = frame.rectOf(dayId(10)).?;
        const middle_row = frame.rectOf(calendar_id.indexedChild("band", 2)).?;
        var end_borders: usize = 0;
        var band_borders: usize = 0;
        for (frame.commands()) |command| {
            if (command.payload != .border) continue;
            const widths = command.payload.border.widths;
            if (sameBounds(command.bounds, end)) {
                try testing.expectEqual(zui.Edges.all(width), widths);
                end_borders += 1;
            } else if (holds(middle_row, command.bounds)) {
                try testing.expectEqual(zui.Edges{ .top = width, .bottom = width }, widths);
                band_borders += 1;
            }
        }
        try testing.expectEqual(1, end_borders);
        try testing.expect(band_borders > 0);
        shown.band.bordered = false;
        const plain = try fixture.driver.frame(&shown, RangedCalendar(Ui).declare, &.{});
        for (plain.commands()) |command| try testing.expect(command.payload != .border or !holds(middle_row, command.bounds));
    }
}

test "a range's band defaults to the owner's choices: a shorter band, a short fade across rows, plain ends and no border" {
    const band: zui_widgets_data.RangeBand = .{};
    try testing.expectEqual(0.8, band.height);
    try testing.expectEqual(.short_fade, band.across_rows);
    try testing.expect(!band.blend_ends);
    try testing.expect(!band.bordered);
}

test "a range's short fade goes clear over a quarter of a day, a quarter of a day short of the row's edge" {
    inline for (.{ Ui, GradientUi }) |ContextType| {
        for (std.enums.values(zui.ReadingDirection)) |direction| {
            const axes: zui_design.Axes = .{ .direction = direction };
            var resolved: zui.design.Tokens(ContextType, void) = .{};
            _ = zui_design.resolve(zui_design.default, axes.preferences(zui_design.default.factors, .{}), &resolved);
            var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
            for (axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };
            var shown: RangedCalendar(ContextType) = .{ .widgets = .{ .skin = .{ .tokens = &resolved } }, .range = .{ .start = novemberDay(10), .end = novemberDay(24) } };
            var fixture: FixtureOf(ContextType) = .{};
            try fixture.init();
            defer fixture.deinit();
            _ = try fixture.driver.frame(&shown, RangedCalendar(ContextType).declare, &events);
            const frame = try fixture.driver.frame(&shown, RangedCalendar(ContextType).declare, &.{});
            const fill = shown.widgets.skin.zuiStyle(.calendar_day_in_range, .idle, &.{}).background.?;
            const clear = zui_widgets.faded(fill, 0);
            const ends: [2]zui.Rect = .{ frame.rectOf(dayId(10)).?, frame.rectOf(dayId(24)).? };
            const side = ends[0].width;
            const row = frame.rectOf(calendar_id.indexedChild("band", 1)).?;
            var room: [32]BandPiece = undefined;
            const pieces = bandPieces(frame, row, ends, &room);
            const left_to_right = direction == .left_to_right;
            const outermost = if (left_to_right) pieces[pieces.len - 1] else pieces[0];
            const fade_edge = if (left_to_right) outermost.bounds.x + outermost.bounds.width else outermost.bounds.x;
            const row_edge = if (left_to_right) row.x + row.width else row.x;
            try testing.expectApproxEqAbs(short_fade_gap_share * side, @abs(row_edge - fade_edge), 0.01);
            const payload = frame.commands()[outermost.command].payload;
            if (comptime ContextType == GradientUi) {
                try testing.expectApproxEqAbs(short_fade_gap_share * side, outermost.bounds.width, 0.01);
                try testing.expectEqual(clear, if (left_to_right) payload.gradient.to else payload.gradient.from);
                try testing.expectEqual(fill, if (left_to_right) payload.gradient.from else payload.gradient.to);
            } else {
                try testing.expectApproxEqAbs(short_fade_gap_share * side / 4, outermost.bounds.width, 0.5);
                try testing.expectEqual(fill.mixOklab(clear, 0.875), payload.rectangle.color);
            }
        }
    }
}

fn rectangleAt(frame: anytype, bounds: zui.Rect) ?@TypeOf(frame.commands()[0].payload.rectangle) {
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and sameBounds(command.bounds, bounds)) return command.payload.rectangle;
    }
    return null;
}

/// A hovered cell inside the range of cells 10 to 24, the end it dims and the end it keeps.
const hovers_in_range = [_][3]usize{ .{ 13, 10, 24 }, .{ 21, 24, 10 }, .{ 17, 24, 10 } };

test "a day hovered inside a range takes any day's hover, and dims the end a click there would move" {
    for (std.enums.values(zui.ReadingDirection)) |direction| {
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var almanac: Almanac = .{ .ranged = true, .range = .{ .start = novemberDay(10), .end = novemberDay(24) } };
        _ = try driver.frame(&almanac, Almanac.declare, &.{.{ .environment = .{ .direction = direction } }});
        var frame = try driver.hover(&almanac, Almanac.declare, dayId(30));
        const plain_hover = rectangleAt(frame, frame.rectOf(dayId(30)).?).?;
        const selected = skinColor(.calendar_day_selected, .idle);
        const dimmed = selected.mixOklab(skinColor(.calendar_day_in_range, .idle), 0.5);
        try testing.expectEqual(selected, rectangleColorAt(frame, frame.rectOf(dayId(10)).?).?);
        try testing.expectEqual(selected, rectangleColorAt(frame, frame.rectOf(dayId(24)).?).?);
        for (hovers_in_range) |hover| {
            frame = try driver.hover(&almanac, Almanac.declare, dayId(hover[0]));
            try testing.expectEqual(plain_hover, rectangleAt(frame, frame.rectOf(dayId(hover[0])).?).?);
            try testing.expectEqual(dimmed, rectangleColorAt(frame, frame.rectOf(dayId(hover[1])).?).?);
            try testing.expectEqual(selected, rectangleColorAt(frame, frame.rectOf(dayId(hover[2])).?).?);
        }
    }
}

test "a click inside a range moves its nearer end, the end when both are as near, and a click outside starts a new range" {
    for (std.enums.values(zui.ReadingDirection)) |direction| {
        for (hovers_in_range) |hover| {
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            var almanac: Almanac = .{ .ranged = true, .range = .{ .start = novemberDay(10), .end = novemberDay(24) } };
            _ = try driver.frame(&almanac, Almanac.declare, &.{.{ .environment = .{ .direction = direction } }});
            _ = try driver.click(&almanac, Almanac.declare, dayId(hover[0]));
            try testing.expectEqual(novemberDay(@min(hover[0], hover[2])), almanac.range.start);
            try testing.expectEqual(novemberDay(@max(hover[0], hover[2])), almanac.range.end);
            try testing.expectEqual(1, almanac.chosen);
            _ = try driver.click(&almanac, Almanac.declare, dayId(30));
            try testing.expectEqual(novemberDay(30), almanac.range.start);
            try testing.expectEqual(novemberDay(30), almanac.range.end);
        }
    }
}

const TodayShown = struct {
    widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)),
    today: Date,
    range: ?zui_widgets_data.DateRange,
    mark: zui_widgets_data.TodayMark,

    fn declare(shown: *TodayShown, ui: *Ui) void {
        ui.open(.{ .layout = .{ .padding = .all(16) } });
        var date = november_12;
        _ = zui_widgets_data.of(shown.widgets).calendar(ui, calendar_id, &date, .{
            .range = if (shown.range) |*range| range else null,
            .today = shown.today,
            .today_mark = shown.mark,
        });
        ui.close();
    }
};

const SeenRing = struct { offset: [2]f32, width: f32, widths: zui.Edges, corners: zui.CornerRadius };

fn ringWithin(frame: *const Ui.Frame, day: zui.Rect) ?@TypeOf(frame.commands()[0]) {
    for (frame.commands()) |command| {
        if (command.payload == .border and command.payload.border.widths.top > 0 and command.bounds.width < day.width - 1 and holds(day, command.bounds)) return command;
    }
    return null;
}

test "today's ring is one ring alone, over a chosen day, inside a range and on its ends, at every border width and scale" {
    const range: zui_widgets_data.DateRange = .{ .start = novemberDay(15), .end = novemberDay(29) };
    const situations = [_]struct { today: Date, range: ?zui_widgets_data.DateRange, cell: usize }{
        .{ .today = novemberDay(32), .range = null, .cell = 32 },
        .{ .today = novemberDay(17), .range = null, .cell = 17 },
        .{ .today = novemberDay(20), .range = range, .cell = 20 },
        .{ .today = novemberDay(15), .range = range, .cell = 15 },
        .{ .today = novemberDay(29), .range = range, .cell = 29 },
    };
    for ([_]zui_design.BorderWidthStep{ .thin, .thick }) |border_width| {
        const axes: zui_design.Axes = .{ .border_width = border_width };
        var resolved: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, axes.preferences(zui_design.default.factors, .{}), &resolved);
        for ([_]f32{ 1, 1.5 }) |scale| {
            for ([_]zui_widgets_data.TodayMark.Look{ .ring, .fill_and_ring }) |look| {
                var first: ?SeenRing = null;
                for (situations) |situation| {
                    var shown: TodayShown = .{ .widgets = .{ .skin = .{ .tokens = &resolved } }, .today = situation.today, .range = situation.range, .mark = .{ .look = look } };
                    var fixture: Fixture = .{};
                    try fixture.init();
                    defer fixture.deinit();
                    fixture.driver.scale = @splat(scale);
                    _ = try fixture.driver.frame(&shown, TodayShown.declare, &.{});
                    const frame = try fixture.driver.frame(&shown, TodayShown.declare, &.{});
                    const day = frame.rectOf(dayId(situation.cell)).?;
                    const ring = ringWithin(frame, day).?;
                    const seen: SeenRing = .{
                        .offset = .{ ring.bounds.x - day.x, ring.bounds.y - day.y },
                        .width = ring.bounds.width,
                        .widths = ring.payload.border.widths,
                        .corners = ring.payload.border.corner_radius,
                    };
                    try testing.expectEqual(zui.Edges.all(resolved.state_outline_width), seen.widths);
                    if (first) |reference| {
                        try testing.expectApproxEqAbs(reference.offset[0], seen.offset[0], 0.01);
                        try testing.expectApproxEqAbs(reference.offset[1], seen.offset[1], 0.01);
                        try testing.expectApproxEqAbs(reference.width, seen.width, 0.01);
                        try testing.expectEqual(reference.corners, seen.corners);
                    } else {
                        const inset = resolved.state_outline_width + shown.widgets.skin.zuiStyle(.calendar_today, .idle, &.{}).gap;
                        try testing.expectApproxEqAbs(inset, seen.offset[0], 0.5);
                        try testing.expectApproxEqAbs(day.width - 2 * inset, seen.width, 0.5);
                        first = seen;
                    }
                }
            }
        }
        try testing.expect(resolved.state_outline_width > 0);
    }
}

const ChosenToday = struct {
    widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)),

    fn declare(shown: *ChosenToday, ui: *Ui) void {
        var date = november_12;
        _ = zui_widgets_data.of(shown.widgets).calendar(ui, calendar_id, &date, .{ .today = november_12 });
    }
};

test "today's ring over a chosen day takes the design's border width" {
    for (std.enums.values(zui_design.BorderWidthStep)) |border_width| {
        const axes: zui_design.Axes = .{ .border_width = border_width };
        var resolved: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, axes.preferences(zui_design.default.factors, .{}), &resolved);
        var shown: ChosenToday = .{ .widgets = .{ .skin = .{ .tokens = &resolved } } };
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        _ = try fixture.driver.frame(&shown, ChosenToday.declare, &.{});
        const frame = try fixture.driver.frame(&shown, ChosenToday.declare, &.{});
        const ring = borderWithin(frame, frame.rectOf(dayId(17)).?).?;
        try testing.expectEqual(zui.Edges.all(resolved.state_outline_width), ring.payload.border.widths);
    }
}

test "days before the earliest cannot be chosen, and the application's names and first weekday are shown" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    const french: zui_widgets_data.DateNames = .{
        .months = .{ "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre" },
        .weekdays_short = .{ "lu", "ma", "me", "je", "ve", "sa", "di" },
        .weekdays = .{ "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche" },
        .first_weekday = .sunday,
        .previous_month = "Mois précédent",
    };
    var almanac: Almanac = .{ .earliest = november_12, .names = &french };
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    const frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "novembre", "2026");
    try testing.expectEqualStrings("dimanche 1 novembre 2026", (try nodeOf(frame, dayId(0))).label);
    try testing.expectEqualStrings("Mois précédent", (try nodeOf(frame, calendar_id.child("previous"))).label);
    try testing.expect((try nodeOf(frame, dayId(3))).state.disabled);
    _ = try driver.click(&almanac, Almanac.declare, dayId(3));
    try testing.expectEqual(november_12, almanac.date);
    _ = try driver.focus(&almanac, Almanac.declare, calendar_id.child("grid"));
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .page_up, .enter });
    try testing.expectEqual(november_12, almanac.date);
    try testing.expectEqual(1, almanac.chosen);
}

test "the month and year buttons reach a date thirty years away in five clicks" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.click(&almanac, Almanac.declare, year_button_id);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.indexedChild("year", 10));
    const frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2056");
    const first: Date = .{ .year = 2056, .month = 11, .day = 1 };
    const cell = @as(usize, @intFromEnum(first.weekday())) + 11;
    try testing.expectEqualStrings("Sunday 12 November 2056", (try nodeOf(frame, dayId(cell))).label);
    _ = try driver.click(&almanac, Almanac.declare, dayId(cell));
    try testing.expectEqual(Date{ .year = 2056, .month = 11, .day = 12 }, almanac.date);
    try testing.expectEqual(1, almanac.chosen);
}

test "typing a year in the years' grid reaches a date thirty years away in five key actions" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.focus(&almanac, Almanac.declare, year_button_id);
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    _ = try driver.typeText(&almanac, Almanac.declare, "2056");
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    const frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2056");
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    try testing.expectEqual(Date{ .year = 2056, .month = 11, .day = 12 }, almanac.date);
}

test "the months' grid has the twelve months as options, and a click or Enter chooses one and returns to the days" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{};
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.click(&almanac, Almanac.declare, month_button_id);
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expect(frame.rectOf(dayId(0)) == null);
    const picker = try nodeOf(frame, calendar_id.child("month_picker"));
    try testing.expectEqual(zui.SemanticRole.list_box, picker.role);
    try testing.expectEqualStrings("Choose a month", picker.label);
    try testing.expectEqual(zui.SemanticExpanded.expanded, (try nodeOf(frame, month_button_id)).state.expanded);
    try testing.expectEqual(zui.SemanticExpanded.collapsed, (try nodeOf(frame, year_button_id)).state.expanded);
    for (zui_widgets_data.english_date_names.months, 0..) |name, index| {
        const cell = try nodeOf(frame, calendar_id.indexedChild("month", index));
        try testing.expectEqual(zui.SemanticRole.option, cell.role);
        try testing.expectEqualStrings(name, cell.label);
        try testing.expectEqual(index == 10, cell.state.selected);
    }
    try testing.expectEqualStrings("Next year", (try nodeOf(frame, calendar_id.child("next"))).label);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.indexedChild("month", 2));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "March", "2026");
    try testing.expect(frame.rectOf(dayId(0)) != null);
    try testing.expectEqual(0, almanac.chosen);
    try testing.expectEqual(november_12, almanac.date);

    _ = try driver.focus(&almanac, Almanac.declare, month_button_id);
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .down, .down, .left, .page_up, .enter });
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "August", "2025");
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.escape});
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expect(frame.rectOf(dayId(0)) != null);
    try expectHeading(frame, "August", "2025");
    try testing.expect(zui.Id.eql(driver.ui.focusedId(), calendar_id.child("grid")));
}

test "the years' grid pages by twelve, has its years as options, and earliest and latest bound the months and the years" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var almanac: Almanac = .{
        .earliest = .{ .year = 2026, .month = 6, .day = 15 },
        .latest = .{ .year = 2031, .month = 3, .day = 10 },
    };
    _ = try driver.frame(&almanac, Almanac.declare, &.{});
    _ = try driver.click(&almanac, Almanac.declare, month_button_id);
    var frame = try driver.frame(&almanac, Almanac.declare, &.{});
    for (0..12) |index| try testing.expectEqual(index < 5, (try nodeOf(frame, calendar_id.indexedChild("month", index))).state.disabled);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.indexedChild("month", 1));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expect(frame.rectOf(dayId(0)) == null);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.child("next"));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2027");
    for (0..12) |index| try testing.expect(!(try nodeOf(frame, calendar_id.indexedChild("month", index))).state.disabled);

    _ = try driver.click(&almanac, Almanac.declare, year_button_id);
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expectEqual(zui.SemanticExpanded.collapsed, (try nodeOf(frame, month_button_id)).state.expanded);
    try testing.expectEqual(zui.SemanticExpanded.expanded, (try nodeOf(frame, year_button_id)).state.expanded);
    const picker = try nodeOf(frame, calendar_id.child("year_picker"));
    try testing.expectEqual(zui.SemanticRole.list_box, picker.role);
    try testing.expectEqualStrings("Choose a year", picker.label);
    try testing.expectEqualStrings("Next years", (try nodeOf(frame, calendar_id.child("next"))).label);
    for (0..12) |index| {
        const cell = try nodeOf(frame, calendar_id.indexedChild("year", index));
        const year = 2023 + index;
        try testing.expectEqual(zui.SemanticRole.option, cell.role);
        try testing.expectEqual(year < 2026 or year > 2031, cell.state.disabled);
        try testing.expectEqual(year == 2027, cell.state.selected);
    }
    try testing.expectEqualStrings("2023", (try nodeOf(frame, calendar_id.indexedChild("year", 0))).label);
    _ = try driver.click(&almanac, Almanac.declare, calendar_id.indexedChild("year", 0));
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try testing.expect(frame.rectOf(dayId(0)) == null);

    _ = try driver.focus(&almanac, Almanac.declare, calendar_id.child("year_picker"));
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .page_down, .page_down, .page_up, .page_up });
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{ .left, .left, .left, .left, .left, .left, .left });
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "November", "2026");
    _ = try driver.click(&almanac, Almanac.declare, year_button_id);
    _ = try driver.typeText(&almanac, Almanac.declare, "20x31");
    _ = try driver.pressKeys(&almanac, Almanac.declare, &.{.enter});
    frame = try driver.frame(&almanac, Almanac.declare, &.{});
    try expectHeading(frame, "March", "2031");
}

const date_picker_id: zui.Id = .of("sails");

const Voyage = struct {
    date: Date = november_12,
    changes: u32 = 0,

    fn declare(voyage: *Voyage, ui: *Ui) void {
        if (data.datePicker(ui, date_picker_id, &voyage.date, .{ .label = "Sails on" })) voyage.changes += 1;
    }
};

test "a date picker's field shows its date as ISO 8601 writes it and takes a whole one typed" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var voyage: Voyage = .{};
    _ = try driver.frame(&voyage, Voyage.declare, &.{});
    var frame = try driver.frame(&voyage, Voyage.declare, &.{});
    try testing.expect(textCommand(frame, "2026-11-12") != null);
    _ = try driver.tabTo(&voyage, Voyage.declare, date_picker_id.child("field"));
    _ = try driver.pressKeys(&voyage, Voyage.declare, &(.{.backspace} ** 2));
    _ = try driver.typeText(&voyage, Voyage.declare, "3");
    try testing.expectEqual(november_12, voyage.date);
    _ = try driver.typeText(&voyage, Voyage.declare, "0");
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 30 }, voyage.date);
    try testing.expectEqual(1, voyage.changes);
    frame = try driver.frame(&voyage, Voyage.declare, &.{});
    try testing.expectEqual(zui.SemanticRole.text_field, (try nodeOf(frame, date_picker_id.child("field"))).role);
}

test "a date picker's button, or Alt+Down in its field, opens its calendar in a popover, which a chosen day closes" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var voyage: Voyage = .{};
    const grid = date_picker_id.child("calendar").child("grid");
    _ = try driver.frame(&voyage, Voyage.declare, &.{});
    _ = try driver.click(&voyage, Voyage.declare, date_picker_id.child("open"));
    _ = try driver.frame(&voyage, Voyage.declare, &.{});
    var frame = try driver.frame(&voyage, Voyage.declare, &.{});
    try testing.expect(frame.rectOf(grid) != null);
    try testing.expect(fixture.ui.focused(grid));
    _ = try driver.pressKeys(&voyage, Voyage.declare, &.{ .down, .enter });
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 19 }, voyage.date);
    frame = try driver.frame(&voyage, Voyage.declare, &.{});
    try testing.expect(frame.rectOf(grid) == null);

    _ = try driver.focus(&voyage, Voyage.declare, date_picker_id.child("field"));
    _ = try driver.frame(&voyage, Voyage.declare, &keyWith(.down, .{ .alt = true }));
    frame = try driver.frame(&voyage, Voyage.declare, &.{});
    try testing.expect(frame.rectOf(grid) != null);
    _ = try driver.click(&voyage, Voyage.declare, date_picker_id.child("calendar").indexedChild("day", 31));
    try testing.expectEqual(Date{ .year = 2026, .month = 11, .day = 26 }, voyage.date);
    frame = try driver.frame(&voyage, Voyage.declare, &.{});
    try testing.expect(frame.rectOf(grid) == null);
    try testing.expectEqual(2, voyage.changes);
}

const time_picker_id: zui.Id = .of("departs");

const Timetable = struct {
    time: Time = .{ .hour = 9, .minute = 45 },
    step: u8 = 15,
    changes: u32 = 0,

    fn declare(timetable: *Timetable, ui: *Ui) void {
        if (data.timePicker(ui, time_picker_id, &timetable.time, .{ .step_minutes = timetable.step, .label = "Departs at" })) timetable.changes += 1;
    }
};

test "a time picker's segments step with Up and Down, the minutes by its step, take typed digits, and Left and Right move between them" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var timetable: Timetable = .{ .time = .{ .hour = 9, .minute = 40 } };
    const hour = time_picker_id.child("hour");
    const minute = time_picker_id.child("minute");
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    var frame = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(textCommand(frame, "09") != null and textCommand(frame, "40") != null and textCommand(frame, ":") != null);
    _ = try driver.tabTo(&timetable, Timetable.declare, hour);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{.up});
    try testing.expectEqual(Time{ .hour = 10, .minute = 40 }, timetable.time);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{.right});
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(fixture.ui.focused(minute));
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{.up});
    try testing.expectEqual(Time{ .hour = 10, .minute = 45 }, timetable.time);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{ .up, .up });
    try testing.expectEqual(Time{ .hour = 11, .minute = 15 }, timetable.time);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{.down});
    try testing.expectEqual(Time{ .hour = 11, .minute = 0 }, timetable.time);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{.left});
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(fixture.ui.focused(hour));
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{ .down, .down });
    try testing.expectEqual(Time{ .hour = 9, .minute = 0 }, timetable.time);
    _ = try driver.typeText(&timetable, Timetable.declare, "2");
    try testing.expectEqual(2, timetable.time.hour);
    _ = try driver.typeText(&timetable, Timetable.declare, "3");
    try testing.expectEqual(23, timetable.time.hour);
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(fixture.ui.focused(minute));
    _ = try driver.typeText(&timetable, Timetable.declare, "7");
    try testing.expectEqual(Time{ .hour = 23, .minute = 7 }, timetable.time);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{.left});
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    _ = try driver.typeText(&timetable, Timetable.declare, "8");
    try testing.expectEqual(Time{ .hour = 8, .minute = 7 }, timetable.time);
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(fixture.ui.focused(minute));
    _ = try driver.action(&timetable, Timetable.declare, hour, .{ .adjust = 2 });
    try testing.expectEqual(Time{ .hour = 10, .minute = 7 }, timetable.time);
    frame = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expectEqual(zui.SemanticRole.slider, (try nodeOf(frame, hour)).role);
    try testing.expectEqual(15, (try nodeOf(frame, minute)).value.range.step);
}

const TurningWidgets = zui_widgets.Widgets(TurningUi, zui_widgets.DesignSkin(TurningUi));
const turning_tokens = IconedTokensOf(TurningUi);
const turning_widgets: TurningWidgets = .{ .skin = .{ .tokens = &turning_tokens } };
const turning_data = zui_widgets_data.of(turning_widgets);

const Dial = struct {
    id: zui.Id,
    time: Time,

    fn declare(dial: *Dial, ui: *TurningUi) void {
        turning_data.clock(ui, dial.id, dial.time, .{ .label = "Departs at" });
    }
};

const Hands = struct { hour: f32, minute: f32 };

const clock_hour_ticks = 12;

/// The turns of every transform of a clock in the order it draws them: the twelve ticks, then the hour and minute hands.
fn clockTurns(frame: anytype, buffer: *[clock_hour_ticks + 2]f32) ![]const f32 {
    var found: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload != .transform_begin) continue;
        if (found == buffer.len) return error.MoreTurnsThanTicksAndHands;
        buffer[found] = command.payload.transform_begin.rotation;
        found += 1;
    }
    return buffer[0..found];
}

fn handsOf(frame: anytype) !Hands {
    var buffer: [clock_hour_ticks + 2]f32 = undefined;
    const turns = try clockTurns(frame, &buffer);
    if (turns.len != buffer.len) return error.TicksOrHandsMissing;
    return .{ .hour = turns[clock_hour_ticks], .minute = turns[clock_hour_ticks + 1] };
}

fn expectSameTurn(expected_fraction: f32, turn: f32) !void {
    try testing.expectApproxEqAbs(@cos(expected_fraction * std.math.tau), @cos(turn), 0.001);
    try testing.expectApproxEqAbs(@sin(expected_fraction * std.math.tau), @sin(turn), 0.001);
}

test "a clock at each hour turns its hour hand by the hours since 12 and its minute hand by the minutes, and shows the phase of the day" {
    var fixture: FixtureOf(TurningUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const names = [_][]const u8{ "Morning", "Day", "Twilight", "Night" };
    for (0..24) |hour| {
        const minute: u8 = @intCast((hour * 7) % 60);
        const time: Time = .{ .hour = @intCast(hour), .minute = minute };
        var dial: Dial = .{ .id = zui.Id.of("dial").indexedChild("at", hour), .time = time };
        _ = try fixture.driver.frame(&dial, Dial.declare, &.{});
        const frame = try fixture.driver.frame(&dial, Dial.declare, &.{});
        const hands = try handsOf(frame);
        try expectSameTurn((@as(f32, @floatFromInt(hour % 12)) * 60 + @as(f32, @floatFromInt(minute))) / 720, hands.hour);
        try expectSameTurn(@as(f32, @floatFromInt(minute)) / 60, hands.minute);

        const expected: zui_widgets_data.DayPhase = switch (hour) {
            5...11 => .morning,
            12...17 => .day,
            18...20 => .twilight,
            else => .night,
        };
        try testing.expectEqual(expected, zui_widgets_data.DayPhase.of(time));
        for (std.enums.values(zui_widgets_data.DayPhase)) |phase| {
            const symbol = frame.rectOf(dial.id.indexedChild("symbol", @intFromEnum(phase)));
            try testing.expectEqual(phase == expected, symbol != null);
        }
        try testing.expect(textCommand(frame, names[@intFromEnum(expected)]) != null);
        var summary: [32]u8 = undefined;
        var time_text: [zui_widgets_data.time_text_capacity]u8 = undefined;
        const value = (try nodeOf(frame, dial.id)).value.text;
        try testing.expectEqualStrings(try std.fmt.bufPrint(&summary, "{s}, {s}", .{ time.text(&time_text), names[@intFromEnum(expected)] }), value);
    }
}

fn clockFacePieces(frame: anytype, face: zui.Rect, pieces: *[32]zui.Rect) ![]const zui.Rect {
    var count: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload != .rectangle) continue;
        const bounds = command.bounds;
        const inside = bounds.x >= face.x and bounds.y >= face.y and bounds.x + bounds.width <= face.x + face.width and bounds.y + bounds.height <= face.y + face.height;
        if (!inside or (bounds.width == face.width and bounds.height == face.height)) continue;
        if (count == pieces.len) return error.TooManyPieces;
        pieces[count] = .{ .x = bounds.x - face.x, .y = bounds.y - face.y, .width = bounds.width, .height = bounds.height };
        count += 1;
    }
    return pieces[0..count];
}

test "right to left, a clock's phase moves to the other side of its face, and the face does not mirror" {
    var placed: [2][32]zui.Rect = undefined;
    var pieces: [2][]const zui.Rect = undefined;
    for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }, 0..) |direction, run| {
        var fixture: FixtureOf(TurningUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        var dial: Dial = .{ .id = .of("dial"), .time = .{ .hour = 3, .minute = 0 } };
        _ = try fixture.driver.frame(&dial, Dial.declare, &.{.{ .environment = .{ .direction = direction } }});
        const frame = try fixture.driver.frame(&dial, Dial.declare, &.{});
        const face = frame.rectOf(dial.id.child("face")).?;
        const symbol = frame.rectOf(dial.id.indexedChild("symbol", @intFromEnum(zui_widgets_data.DayPhase.night))).?;
        try testing.expectEqual(direction == .right_to_left, symbol.x < face.x);
        try expectSameTurn(0.25, (try handsOf(frame)).hour);
        pieces[run] = try clockFacePieces(frame, face, &placed[run]);
    }
    try testing.expect(pieces[0].len >= 4);
    try testing.expectEqualSlices(zui.Rect, pieces[0], pieces[1]);
}

test "a clock's hands turn the short way past midnight, and land at once under reduced motion" {
    var fixture: FixtureOf(TurningUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    var dial: Dial = .{ .id = .of("dial"), .time = .{ .hour = 23, .minute = 50 } };
    _ = try fixture.driver.frame(&dial, Dial.declare, &.{});
    _ = try fixture.driver.frame(&dial, Dial.declare, &.{});
    dial.time = .{ .hour = 0, .minute = 10 };
    var moved = false;
    var landed: Hands = undefined;
    for (0..120) |_| {
        landed = try handsOf(try fixture.driver.frame(&dial, Dial.declare, &.{}));
        const fraction = @mod(landed.minute / std.math.tau, 1);
        try testing.expect(fraction >= 50.0 / 60.0 - 0.001 or fraction <= 10.0 / 60.0 + 0.001);
        moved = moved or (fraction > 50.0 / 60.0 + 0.001 and fraction < 1) or (fraction > 0 and fraction < 10.0 / 60.0 - 0.001);
    }
    try testing.expect(moved);
    try expectSameTurn(10.0 / 60.0, landed.minute);

    dial.time = .{ .hour = 6, .minute = 20 };
    const reduced: zui.Event = .{ .environment = .{ .reduced_motion = true } };
    landed = try handsOf(try fixture.driver.frame(&dial, Dial.declare, &.{reduced}));
    try expectSameTurn(20.0 / 60.0, landed.minute);
    try expectSameTurn(380.0 / 720.0, landed.hour);
}

test "a clock without transforms shows the phase and no hands" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const Plain = struct {
        fn declare(_: *@This(), ui: *Ui) void {
            data.clock(ui, .of("dial"), .{ .hour = 19, .minute = 30 }, .{});
        }
    };
    var plain: Plain = .{};
    _ = try fixture.driver.frame(&plain, Plain.declare, &.{});
    const frame = try fixture.driver.frame(&plain, Plain.declare, &.{});
    try testing.expect(textCommand(frame, "Twilight") != null);
    try testing.expect(frame.rectOf(zui.Id.of("dial").indexedChild("symbol", @intFromEnum(zui_widgets_data.DayPhase.twilight))) != null);
    try testing.expect(frame.rectOf(zui.Id.of("dial").child("face").child("hour_hand")) == null);
    try testing.expect(frame.rectOf(zui.Id.of("dial").child("face").indexedChild("tick", 1)) == null);
    try testing.expectEqual(1, frame.diagnostics.missing_icons);
}

test "a clock draws a tick at each of the twelve hours, turned by thirty degrees from the top, and the hands after them" {
    var fixture: FixtureOf(TurningUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    var dial: Dial = .{ .id = .of("dial"), .time = .{ .hour = 3, .minute = 0 } };
    _ = try fixture.driver.frame(&dial, Dial.declare, &.{});
    const frame = try fixture.driver.frame(&dial, Dial.declare, &.{});
    var buffer: [clock_hour_ticks + 2]f32 = undefined;
    const turns = try clockTurns(frame, &buffer);
    try testing.expectEqual(clock_hour_ticks + 2, turns.len);
    for (turns[0..clock_hour_ticks], 0..) |turn, hour| {
        try expectSameTurn(@as(f32, @floatFromInt(hour)) / clock_hour_ticks, turn);
        const tick = frame.rectOf(dial.id.child("face").indexedChild("tick", hour)).?;
        const face = frame.rectOf(dial.id.child("face")).?;
        try testing.expectApproxEqAbs(face.x + face.width / 2, tick.x + tick.width / 2, 0.01);
        try testing.expectApproxEqAbs(face.y + face.height / 2, tick.y + tick.height / 2, 0.01);
    }
}

test "behind its ticks a clock draws one band round the face in one shade, standing for the minute ticks" {
    var fixture: FixtureOf(TurningUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    var dial: Dial = .{ .id = .of("dial"), .time = .{ .hour = 3, .minute = 0 } };
    _ = try fixture.driver.frame(&dial, Dial.declare, &.{});
    const frame = try fixture.driver.frame(&dial, Dial.declare, &.{});
    const face = frame.rectOf(dial.id.child("face")).?;
    var bands: usize = 0;
    var band_position: usize = 0;
    var first_tick_position: usize = 0;
    var first_transform_seen = false;
    for (frame.commands(), 0..) |command, position| {
        if (command.payload == .transform_begin and !first_transform_seen) {
            first_transform_seen = true;
            first_tick_position = position;
        }
        if (command.payload != .border) continue;
        const bounds = command.bounds;
        const is_face = bounds.width == face.width and bounds.height == face.height;
        const inside = bounds.x >= face.x and bounds.y >= face.y and bounds.x + bounds.width <= face.x + face.width and bounds.y + bounds.height <= face.y + face.height;
        if (is_face or !inside) continue;
        bands += 1;
        band_position = position;
        try testing.expectApproxEqAbs(face.x + face.width / 2, bounds.x + bounds.width / 2, 0.01);
        try testing.expect(bounds.width < face.width and bounds.width > face.width * 0.8);
        try testing.expect(command.payload.border.color.a > 0);
    }
    try testing.expectEqual(1, bands);
    try testing.expect(band_position < first_tick_position);
}

test "a clock shows the phase of the day as an icon: sunrise in the morning, the sun by day, sunset at twilight and the moon at night" {
    var fixture: FixtureOf(TurningUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const DayPhase = zui_widgets_data.DayPhase;
    for (0..24) |hour| {
        const time: Time = .{ .hour = @intCast(hour), .minute = 0 };
        var dial: Dial = .{ .id = zui.Id.of("dial").indexedChild("at", hour), .time = time };
        _ = try fixture.driver.frame(&dial, Dial.declare, &.{});
        const frame = try fixture.driver.frame(&dial, Dial.declare, &.{});
        const phase = DayPhase.of(time);
        const drawn: zui.design.Icon = switch (phase) {
            .morning => .sunrise,
            .day => .sun,
            .twilight => .sunset,
            .night => .moon,
        };
        const symbol = frame.rectOf(dial.id.indexedChild("symbol", @intFromEnum(phase))).?;
        var buffer: [4]u8 = undefined;
        try testing.expect(textWithin(frame, symbol, iconContent(drawn, &buffer)) != null);
        for ([_]zui.design.Icon{ .sunrise, .sun, .sunset, .moon }) |other| {
            if (other == drawn) continue;
            try testing.expect(textCommand(frame, iconContent(other, &buffer)) == null);
        }
        try testing.expectEqual(0, frame.diagnostics.missing_icons);
    }
}

const FixedHoursClocks = struct {
    fn declareTurning(_: *FixedHoursClocks, ui: *TurningUi) void {
        for ([_]u8{ 0, 3, 6, 9, 13, 16, 19, 22 }) |hour| turning_data.clock(ui, zui.Id.of("dial").indexedChild("at", hour), .{ .hour = hour, .minute = hour * 2 }, .{});
    }

    fn declareStill(_: *FixedHoursClocks, ui: *Ui) void {
        for (0..24) |hour| iconed_data.clock(ui, zui.Id.of("dial").indexedChild("at", hour), .{ .hour = @intCast(hour), .minute = @intCast(hour * 7 % 60) }, .{});
    }
};

/// Changes with the clock's own look or the default design's: a new value is
/// right only when that was meant.
fn snapshotFingerprint(frame: anytype) !u64 {
    var written: std.Io.Writer.Allocating = .init(testing.allocator);
    defer written.deinit();
    try zui_testing.snapshot(&written.writer, frame.commands(), frame.textDecorations(), .{});
    return std.hash.Wyhash.hash(0, written.written());
}

test "a clock given no daylight draws the commands it drew before daylight could be given" {
    var clocks: FixedHoursClocks = .{};
    var turning: FixtureOf(TurningUi) = .{};
    try turning.init();
    defer turning.deinit();
    _ = try turning.driver.frame(&clocks, FixedHoursClocks.declareTurning, &.{});
    try testing.expectEqual(1522769196927664620, try snapshotFingerprint(try turning.driver.frame(&clocks, FixedHoursClocks.declareTurning, &.{})));
}

test "a clock given no daylight draws the commands it drew before daylight could be given, without transforms" {
    var clocks: FixedHoursClocks = .{};
    var still: Fixture = .{};
    try still.init();
    defer still.deinit();
    _ = try still.driver.frame(&clocks, FixedHoursClocks.declareStill, &.{});
    try testing.expectEqual(16479676835473444424, try snapshotFingerprint(try still.driver.frame(&clocks, FixedHoursClocks.declareStill, &.{})));
}

const SunlitDial = struct {
    time: Time,
    daylight: zui_widgets_data.Daylight,

    const id: zui.Id = .of("sunlit");

    fn declareTurning(dial: *SunlitDial, ui: *TurningUi) void {
        turning_data.clock(ui, id, dial.time, .{ .daylight = dial.daylight });
    }

    fn declareStill(dial: *SunlitDial, ui: *Ui) void {
        iconed_data.clock(ui, id, dial.time, .{ .daylight = dial.daylight });
    }
};

const london_midwinter: zui_widgets_data.Daylight = .{
    .sun = .{ .between = .{ .from = .{ .hour = 8, .minute = 4 }, .until = .{ .hour = 15, .minute = 53 } } },
    .twilight = .{ .between = .{ .from = .{ .hour = 7, .minute = 24 }, .until = .{ .hour = 16, .minute = 33 } } },
};

test "given daylight, the phases of the day follow the sun, past midnight too, and where it never sets or never rises" {
    const DayPhase = zui_widgets_data.DayPhase;
    const Expected = struct { u8, u8, DayPhase };
    for ([_]Expected{
        .{ 7, 23, .night }, .{ 7, 24, .morning },   .{ 8, 4, .morning },    .{ 11, 57, .morning }, .{ 11, 58, .day },
        .{ 15, 52, .day },  .{ 15, 53, .twilight }, .{ 16, 32, .twilight }, .{ 16, 33, .night },   .{ 0, 0, .night },
    }) |expected| try testing.expectEqual(expected[2], DayPhase.inDaylight(.{ .hour = expected[0], .minute = expected[1] }, london_midwinter));

    const without_twilight: zui_widgets_data.Daylight = .between(.{ .hour = 10, .minute = 0 }, .{ .hour = 1, .minute = 0 });
    try testing.expectEqual(.day, DayPhase.inDaylight(.{ .hour = 0, .minute = 59 }, without_twilight));
    try testing.expectEqual(.night, DayPhase.inDaylight(.{ .hour = 1, .minute = 0 }, without_twilight));
    try testing.expectEqual(.morning, DayPhase.inDaylight(.{ .hour = 10, .minute = 0 }, without_twilight));

    const white_night: zui_widgets_data.Daylight = .{ .sun = .{ .between = .{ .from = .{ .hour = 3, .minute = 40 }, .until = .{ .hour = 22, .minute = 20 } } }, .twilight = .always };
    try testing.expectEqual(.twilight, DayPhase.inDaylight(.{ .hour = 0, .minute = 30 }, white_night));
    try testing.expectEqual(.morning, DayPhase.inDaylight(.{ .hour = 2, .minute = 0 }, white_night));

    const midnight: Time = .{ .hour = 0, .minute = 0 };
    try testing.expectEqual(.day, DayPhase.inDaylight(midnight, .{ .sun = .always, .twilight = .always }));
    try testing.expectEqual(.night, DayPhase.inDaylight(midnight, .{ .sun = .never }));
    try testing.expectEqual(.twilight, DayPhase.inDaylight(midnight, .{ .sun = .never, .twilight = .always }));
}

fn countOfWarmPieces(frame: anytype) !usize {
    const face = frame.rectOf(SunlitDial.id.child("face")) orelse return error.NoFace;
    const warm = turning_widgets.skin.tokens.colors.get(.idle).get(.on_warning_container);
    var count: usize = 0;
    for (frame.commands()) |command| {
        const rectangle = switch (command.payload) {
            .rectangle => |rectangle| rectangle,
            else => continue,
        };
        const inside = command.bounds.x >= face.x and command.bounds.x + command.bounds.width <= face.x + face.width;
        if (inside and rectangle.color.eql(warm)) count += 1;
    }
    return count;
}

test "given daylight, a clock warms the ticks of the daylit hours in its half of the day and marks its sunrise or sunset" {
    const Case = struct { hour: u8, daylight: zui_widgets_data.Daylight, daylit_hours: usize, marks: usize, daylit_quarters: usize };
    for ([_]Case{
        .{ .hour = 9, .daylight = london_midwinter, .daylit_hours = 3, .marks = 1, .daylit_quarters = 1 },
        .{ .hour = 14, .daylight = london_midwinter, .daylit_hours = 4, .marks = 1, .daylit_quarters = 2 },
        .{ .hour = 0, .daylight = .{ .sun = .always, .twilight = .always }, .daylit_hours = 12, .marks = 0, .daylit_quarters = 4 },
        .{ .hour = 12, .daylight = .{ .sun = .never, .twilight = .always }, .daylit_hours = 0, .marks = 0, .daylit_quarters = 0 },
    }) |case| {
        var dial: SunlitDial = .{ .time = .{ .hour = case.hour, .minute = 0 }, .daylight = case.daylight };
        var turning: FixtureOf(TurningUi) = .{};
        try turning.init();
        defer turning.deinit();
        _ = try turning.driver.frame(&dial, SunlitDial.declareTurning, &.{});
        const turned = try turning.driver.frame(&dial, SunlitDial.declareTurning, &.{});
        try testing.expectEqual(case.daylit_hours + case.marks, try countOfWarmPieces(turned));
        var still: Fixture = .{};
        try still.init();
        defer still.deinit();
        _ = try still.driver.frame(&dial, SunlitDial.declareStill, &.{});
        try testing.expectEqual(case.daylit_quarters, try countOfWarmPieces(try still.driver.frame(&dial, SunlitDial.declareStill, &.{})));
    }
}

test "given daylight, a clock tells assistive technology its phase, its sunrise and its sunset" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var dial: SunlitDial = .{ .time = .{ .hour = 16, .minute = 10 }, .daylight = london_midwinter };
    _ = try fixture.driver.frame(&dial, SunlitDial.declareStill, &.{});
    const frame = try fixture.driver.frame(&dial, SunlitDial.declareStill, &.{});
    try testing.expectEqualStrings("16:10, Twilight, Sunrise 08:04, Sunset 15:53", (try nodeOf(frame, SunlitDial.id)).value.text);
}

test "a clock beside a date picker shows the daylight of the date chosen" {
    const Sailing = struct {
        const Sailing = @This();

        date: zui_widgets_data.Date,
        zone: zui_widgets_data.TimeZone = zui_widgets_data.TimeZone.fromPosix("GMT0BST,M3.5.0/1,M10.5.0").?,

        const london: zui_widgets_data.Place = .{ .latitude = 51.5074, .longitude = -0.1278 };

        fn declare(sailing: *Sailing, ui: *Ui) void {
            _ = data.datePicker(ui, date_picker_id, &sailing.date, .{ .label = "Sails on" });
            data.clock(ui, SunlitDial.id, .{ .hour = 20, .minute = 0 }, .{ .daylight = .at(london, sailing.date, &sailing.zone) });
        }
    };
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var sailing: Sailing = .{ .date = .{ .year = 2026, .month = 12, .day = 21 } };
    _ = try fixture.driver.frame(&sailing, Sailing.declare, &.{});
    try testing.expect(textCommand(try fixture.driver.frame(&sailing, Sailing.declare, &.{}), "Night") != null);
    sailing.date = .{ .year = 2026, .month = 6, .day = 21 };
    _ = try fixture.driver.frame(&sailing, Sailing.declare, &.{});
    try testing.expect(textCommand(try fixture.driver.frame(&sailing, Sailing.declare, &.{}), "Day") != null);
}

test "the clocks of two places show each its name, time and phase, and the day there only when it is another" {
    const Call = struct {
        const Call = @This();

        instant: i64,
        lisbon: zui_widgets_data.TimeZone = .utc,
        tokyo: zui_widgets_data.TimeZone = .fixed(9 * 3600),

        fn declare(call: *Call, ui: *Ui) void {
            const there = call.tokyo.localAt(call.instant);
            const tokyo: zui_widgets_data.Place = .fromCoordinates(.{ 35.65, 139.74 });
            data.placeClocks(ui, .of("call"), .{ .name = "Lisbon", .local = call.lisbon.localAt(call.instant) }, .{ .name = "Tokyo", .local = there, .daylight = .at(tokyo, there.date, &call.tokyo) }, .{});
        }
    };
    const monday_noon = (zui_widgets_data.Date{ .year = 2026, .month = 12, .day = 21 }).dayNumber() * std.time.s_per_day + 12 * 3600;
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var call: Call = .{ .instant = monday_noon };
    _ = try fixture.driver.frame(&call, Call.declare, &.{});
    var frame = try fixture.driver.frame(&call, Call.declare, &.{});
    for ([_][]const u8{ "Lisbon", "12:00", "Day", "Tokyo", "21:00", "Night" }) |shown| try testing.expect(textCommand(frame, shown) != null);
    try testing.expect(textCommand(frame, "Monday") == null and textCommand(frame, "Tuesday") == null);

    call.instant += 10 * 3600;
    _ = try fixture.driver.frame(&call, Call.declare, &.{});
    frame = try fixture.driver.frame(&call, Call.declare, &.{});
    for ([_][]const u8{ "22:00", "Night", "Tuesday", "07:00", "Morning" }) |shown| try testing.expect(textCommand(frame, shown) != null);
    try testing.expect(textCommand(frame, "Monday") == null);
    const clocks = zui.Id.of("call");
    const here = frame.rectOf(clocks.child("here")).?;
    const there = frame.rectOf(clocks.child("there")).?;
    try testing.expect(here.x + here.width < there.x);
    try testing.expectEqual(here.y, there.y);
    try testing.expectEqualStrings("Tokyo", (try nodeOf(frame, clocks.child("there"))).label);
}

const ClockedTimetable = struct {
    time: Time = .{ .hour = 21, .minute = 0 },

    fn declare(timetable: *ClockedTimetable, ui: *Ui) void {
        _ = data.timePicker(ui, time_picker_id, &timetable.time, .{ .label = "Departs at", .clock = true });
    }
};

test "a time picker with a clock shows it beside the list in its popover, and one without shows none" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var plain: Timetable = .{};
    _ = try driver.frame(&plain, Timetable.declare, &.{});
    _ = try driver.click(&plain, Timetable.declare, time_picker_id.child("open"));
    _ = try driver.frame(&plain, Timetable.declare, &.{});
    var frame = try driver.frame(&plain, Timetable.declare, &.{});
    try testing.expect(frame.rectOf(time_picker_id.child("times")) != null);
    try testing.expect(frame.rectOf(time_picker_id.child("clock")) == null);

    var fixture_with: Fixture = .{};
    try fixture_with.init();
    defer fixture_with.deinit();
    var clocked: ClockedTimetable = .{};
    _ = try fixture_with.driver.frame(&clocked, ClockedTimetable.declare, &.{});
    _ = try fixture_with.driver.click(&clocked, ClockedTimetable.declare, time_picker_id.child("open"));
    _ = try fixture_with.driver.frame(&clocked, ClockedTimetable.declare, &.{});
    frame = try fixture_with.driver.frame(&clocked, ClockedTimetable.declare, &.{});
    const list = frame.rectOf(time_picker_id.child("times")).?;
    const shown = frame.rectOf(time_picker_id.child("clock")).?;
    try testing.expect(shown.x + shown.width <= list.x + 0.5);
    try testing.expect(textCommand(frame, "Night") != null);
}

test "a time picker's list shows only the times in view, the nearest scrolled to it, and a click or Enter chooses one" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var timetable: Timetable = .{ .time = .{ .hour = 9, .minute = 50 } };
    const list = time_picker_id.child("times");
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    _ = try driver.click(&timetable, Timetable.declare, time_picker_id.child("open"));
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    var frame = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(fixture.ui.focused(list));
    try testing.expect((try nodeOf(frame, list.indexedChild("time", 39))).state.selected);
    try testing.expectEqualStrings("09:45", (try nodeOf(frame, list.indexedChild("time", 39))).label);
    try testing.expect(frame.rectOf(list.indexedChild("time", 0)) == null);
    try testing.expect(frame.rectOf(list.indexedChild("time", 95)) == null);
    const view = frame.rectOf(list).?;
    const nearest = frame.rectOf(list.indexedChild("time", 39)).?;
    try testing.expect(nearest.y >= view.y and nearest.y + nearest.height <= view.y + view.height + 0.5);
    const strip = frame.rectOf(list.child("vertical_track")).?;
    try testing.expectApproxEqAbs(view.x + view.width, strip.x + strip.width, 0.51);
    _ = try driver.pressKeys(&timetable, Timetable.declare, &.{ .down, .down, .numpad_enter });
    try testing.expectEqual(Time{ .hour = 10, .minute = 15 }, timetable.time);
    frame = try driver.frame(&timetable, Timetable.declare, &.{});
    try testing.expect(frame.rectOf(list) == null);

    timetable.step = 30;
    _ = try driver.click(&timetable, Timetable.declare, time_picker_id.child("open"));
    _ = try driver.frame(&timetable, Timetable.declare, &.{});
    _ = try driver.click(&timetable, Timetable.declare, list.indexedChild("time", 22));
    try testing.expectEqual(Time{ .hour = 11, .minute = 0 }, timetable.time);
    try testing.expectEqual(2, timetable.changes);
}

const SlidingUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true, .gestures = true } });
const sliding_tokens = sliding: {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(SlidingUi, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{ .theme = .dark }, &resolved);
    break :sliding resolved;
};
const sliding_widgets: zui_widgets.Widgets(SlidingUi, zui_widgets.DesignSkin(SlidingUi)) = .{ .skin = .{ .tokens = &sliding_tokens } };
const sliding_data = zui_widgets_data.of(sliding_widgets);

const EnteredTimetable = struct {
    time: Time = .{ .hour = 9, .minute = 45 },
    mode: zui_widgets_data.TimeEntry,
    hour_cycle: zui_widgets_data.HourCycle = .h24,
    changes: u32 = 0,

    fn declare(timetable: *EnteredTimetable, ui: *SlidingUi) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = .{ .x = .center, .y = .center } } });
        if (sliding_data.timePicker(ui, time_picker_id, &timetable.time, .{ .label = "Departs at", .mode = timetable.mode, .hour_cycle = timetable.hour_cycle, .day_periods = .{ "am", "pm" } })) timetable.changes += 1;
        ui.close();
    }

    fn settle(driver: *zui_testing.Driver(SlidingUi), timetable: *EnteredTimetable) !*const SlidingUi.Frame {
        for (0..90) |_| _ = try driver.frame(timetable, declare, &.{});
        return driver.frame(timetable, declare, &.{});
    }

    fn wheel(driver: *zui_testing.Driver(SlidingUi), timetable: *EnteredTimetable, over: zui.Id, rows: f32) !void {
        const rect = driver.ui.rectOf(over) orelse return error.NotDeclared;
        const height = if (timetable.mode == .columns) rect.height / 5 else rect.height;
        const at = try driver.pointOn(over, .{ 0.5, 0.5 });
        _ = try driver.frame(timetable, declare, &.{.{ .wheel = .{ .position = at, .delta = .{ 0, rows * height }, .at = driver.now } }});
        _ = try settle(driver, timetable);
    }

    /// Pressed on `over`'s middle, moved `rows` of its rows down over a
    /// sixth of a second and held still before the release, so it does not
    /// coast.
    fn drag(driver: *zui_testing.Driver(SlidingUi), timetable: *EnteredTimetable, over: zui.Id, rows: f32) !void {
        const rect = driver.ui.rectOf(over) orelse return error.NotDeclared;
        const distance = rows * if (timetable.mode == .columns) rect.height / 5 else rect.height;
        const start = try driver.pointOn(over, .{ 0.5, 0.5 });
        const pressed: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = start, .at = driver.now, .buttons = .of(&.{.primary}) };
        var released = pressed;
        released.buttons = .{};
        _ = try driver.frame(timetable, declare, &.{ .{ .pointer_move = .{ .pointer = released } }, .{ .pointer_down = .{ .pointer = pressed } } });
        const steps = 10;
        for (1..steps + 1) |step| {
            var moved = pressed;
            moved.position[1] = start[1] + distance * @as(f32, @floatFromInt(step)) / steps;
            moved.at = driver.now;
            _ = try driver.frame(timetable, declare, &.{.{ .pointer_move = .{ .pointer = moved } }});
        }
        for (0..12) |_| _ = try driver.frame(timetable, declare, &.{});
        released.position[1] = start[1] + distance;
        released.at = driver.now;
        _ = try driver.frame(timetable, declare, &.{.{ .pointer_up = .{ .pointer = released } }});
        _ = try settle(driver, timetable);
    }

    /// How far the middle of `row`'s option lies from its column's middle.
    fn rowOffset(frame: *const SlidingUi.Frame, column: zui.Id, row: usize) !f32 {
        const window = frame.rectOf(column) orelse return error.NoColumn;
        const shown = frame.rectOf(column.indexedChild("option", row)) orelse return error.NoRow;
        return (shown.y + shown.height / 2) - (window.y + window.height / 2);
    }
};

test "a time picker of each mode follows the wheel and a drag on its hours and minutes, a later time upward" {
    for ([_]zui_widgets_data.TimeEntry{ .typed, .steps, .columns }) |mode| {
        errdefer std.debug.print("{t}\n", .{mode});
        var fixture: FixtureOf(SlidingUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var timetable: EnteredTimetable = .{ .mode = mode };
        _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
        _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
        try EnteredTimetable.wheel(driver, &timetable, time_picker_id.child("hour"), 1.2);
        try testing.expectEqual(Time{ .hour = 10, .minute = 45 }, timetable.time);
        try EnteredTimetable.wheel(driver, &timetable, time_picker_id.child("minute"), -1.2);
        try testing.expectEqual(Time{ .hour = 10, .minute = 30 }, timetable.time);
        try EnteredTimetable.drag(driver, &timetable, time_picker_id.child("hour"), -2.4);
        try testing.expectEqual(Time{ .hour = 12, .minute = 30 }, timetable.time);
        try EnteredTimetable.drag(driver, &timetable, time_picker_id.child("minute"), 1.4);
        try testing.expectEqual(Time{ .hour = 12, .minute = 15 }, timetable.time);
    }
}

test "a stepping time picker's buttons are 24 units at regular text and hold their sign's line at larger text" {
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |text_scale| {
        errdefer std.debug.print("at a text scale of {d}\n", .{text_scale});
        var scaled: zui.design.Tokens(SlidingUi, void) = .{};
        _ = zui_design.resolve(zui_design.default, .{ .text_scale = text_scale }, &scaled);
        const Scaled = struct {
            time: Time = .{ .hour = 9, .minute = 45 },
            picker: @TypeOf(sliding_data),

            fn declare(app: *@This(), ui: *SlidingUi) void {
                _ = app.picker.timePicker(ui, time_picker_id, &app.time, .{ .label = "Departs at", .mode = .steps });
            }
        };
        var fixture: FixtureOf(SlidingUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const scaled_widgets: @TypeOf(sliding_widgets) = .{ .skin = .{ .tokens = &scaled } };
        var app: Scaled = .{ .picker = zui_widgets_data.of(scaled_widgets) };
        const frame = try fixture.driver.frame(&app, Scaled.declare, &.{});
        const line_height = scaled_widgets.skin.zuiStyle(.dropdown_indicator, .idle, &.{}).text.line_height;
        const field = frame.rectOf(time_picker_id).?;
        inline for ([_][]const u8{ "hour", "minute" }) |segment| inline for ([_][]const u8{ "earlier", "later" }) |step| {
            const button = frame.rectOf(time_picker_id.child(segment).child(step)).?;
            try testing.expectEqual(button.width, button.height);
            try testing.expect(button.height >= line_height and button.height <= field.height);
            if (text_scale == 1) try testing.expectEqual(24, button.height);
        };
    }
}

test "a stepping time picker's buttons step each segment, and its segments still take keys" {
    var fixture: FixtureOf(SlidingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var timetable: EnteredTimetable = .{ .mode = .steps };
    const hour = time_picker_id.child("hour");
    const minute = time_picker_id.child("minute");
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    var frame = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    const later_hour = try nodeOf(frame, hour.child("later"));
    try testing.expectEqual(zui.SemanticRole.button, later_hour.role);
    try testing.expectEqualStrings("Later hour", later_hour.label);
    try testing.expectEqualStrings("Earlier minutes", (try nodeOf(frame, minute.child("earlier"))).label);
    try testing.expectEqual(zui.SemanticRole.slider, (try nodeOf(frame, hour)).role);
    _ = try driver.click(&timetable, EnteredTimetable.declare, hour.child("later"));
    try testing.expectEqual(Time{ .hour = 10, .minute = 45 }, timetable.time);
    _ = try driver.click(&timetable, EnteredTimetable.declare, minute.child("earlier"));
    _ = try driver.click(&timetable, EnteredTimetable.declare, minute.child("earlier"));
    try testing.expectEqual(Time{ .hour = 10, .minute = 15 }, timetable.time);
    _ = try driver.click(&timetable, EnteredTimetable.declare, hour.child("earlier"));
    try testing.expectEqual(Time{ .hour = 9, .minute = 15 }, timetable.time);

    _ = try driver.tabTo(&timetable, EnteredTimetable.declare, hour);
    _ = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{.up});
    try testing.expectEqual(Time{ .hour = 10, .minute = 15 }, timetable.time);
    _ = try driver.typeText(&timetable, EnteredTimetable.declare, "07");
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expect(fixture.ui.focused(minute));
    _ = try driver.typeText(&timetable, EnteredTimetable.declare, "50");
    try testing.expectEqual(Time{ .hour = 7, .minute = 50 }, timetable.time);
    frame = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expect(frame.rectOf(time_picker_id.child("open")) != null);
    try testing.expectEqual(7, timetable.changes);
}

test "a time picker's columns center the chosen time, take arrows, digits and a click on a row, and Left and Right move between them" {
    var fixture: FixtureOf(SlidingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var timetable: EnteredTimetable = .{ .mode = .columns };
    const hour = time_picker_id.child("hour");
    const minute = time_picker_id.child("minute");
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    var frame = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expectApproxEqAbs(0, try EnteredTimetable.rowOffset(frame, hour, 9), 0.01);
    try testing.expectApproxEqAbs(0, try EnteredTimetable.rowOffset(frame, minute, 3), 0.01);
    try testing.expect(frame.rectOf(time_picker_id.child("period")) == null);
    try testing.expect(frame.rectOf(time_picker_id.child("open")) == null);
    const hours = try nodeOf(frame, hour);
    try testing.expectEqual(zui.SemanticRole.list_box, hours.role);
    try testing.expectEqualStrings("Hours", hours.label);
    try testing.expectEqualStrings("09", hours.value.text);
    try testing.expectEqualStrings("45", (try nodeOf(frame, minute)).value.text);

    _ = try driver.focus(&timetable, EnteredTimetable.declare, hour);
    _ = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{ .down, .down });
    try testing.expectEqual(Time{ .hour = 11, .minute = 45 }, timetable.time);
    frame = try EnteredTimetable.settle(driver, &timetable);
    try testing.expectApproxEqAbs(0, try EnteredTimetable.rowOffset(frame, hour, 11), 0.01);
    _ = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{.right});
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expect(fixture.ui.focused(minute));
    _ = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{.up});
    try testing.expectEqual(Time{ .hour = 11, .minute = 30 }, timetable.time);
    _ = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{.left});
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expect(fixture.ui.focused(hour));
    _ = try driver.typeText(&timetable, EnteredTimetable.declare, "18");
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expect(fixture.ui.focused(minute));
    _ = try driver.typeText(&timetable, EnteredTimetable.declare, "05");
    try testing.expectEqual(Time{ .hour = 18, .minute = 5 }, timetable.time);

    frame = try EnteredTimetable.settle(driver, &timetable);
    _ = try driver.click(&timetable, EnteredTimetable.declare, minute.indexedChild("option", 2));
    try testing.expectEqual(Time{ .hour = 18, .minute = 30 }, timetable.time);
    frame = try EnteredTimetable.settle(driver, &timetable);
    try testing.expectApproxEqAbs(0, try EnteredTimetable.rowOffset(frame, minute, 2), 0.01);
}

test "a time picker's columns on a 12-hour clock count 12 to 11 and add a column for the half of the day" {
    var fixture: FixtureOf(SlidingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var timetable: EnteredTimetable = .{ .mode = .columns, .hour_cycle = .h12, .time = .{ .hour = 21, .minute = 0 } };
    const hour = time_picker_id.child("hour");
    const period = time_picker_id.child("period");
    _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    var frame = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expectEqualStrings("9", (try nodeOf(frame, hour)).value.text);
    try testing.expectEqualStrings("pm", (try nodeOf(frame, period)).value.text);
    try testing.expectEqualStrings("11", (try nodeOf(frame, hour.indexedChild("option", 11))).label);

    _ = try driver.click(&timetable, EnteredTimetable.declare, period.indexedChild("option", 0));
    try testing.expectEqual(Time{ .hour = 9, .minute = 0 }, timetable.time);
    _ = try driver.focus(&timetable, EnteredTimetable.declare, hour);
    _ = try driver.typeText(&timetable, EnteredTimetable.declare, "12");
    try testing.expectEqual(Time{ .hour = 0, .minute = 0 }, timetable.time);
    frame = try EnteredTimetable.settle(driver, &timetable);
    try testing.expectEqualStrings("12", (try nodeOf(frame, hour.indexedChild("option", 0))).label);
    try testing.expectApproxEqAbs(0, try EnteredTimetable.rowOffset(frame, hour, 0), 0.01);
    _ = try driver.focus(&timetable, EnteredTimetable.declare, period);
    _ = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{.down});
    try testing.expectEqual(Time{ .hour = 12, .minute = 0 }, timetable.time);
    _ = try driver.focus(&timetable, EnteredTimetable.declare, hour);
    _ = try driver.typeText(&timetable, EnteredTimetable.declare, "3");
    try testing.expectEqual(Time{ .hour = 15, .minute = 0 }, timetable.time);
    frame = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
    try testing.expect(fixture.ui.focused(time_picker_id.child("minute")));
}

test "under reduced motion a time picker of each mode sets a time at once" {
    for ([_]zui_widgets_data.TimeEntry{ .typed, .steps, .columns }) |mode| {
        errdefer std.debug.print("{t}\n", .{mode});
        var fixture: FixtureOf(SlidingUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var timetable: EnteredTimetable = .{ .mode = mode };
        const hour = time_picker_id.child("hour");
        _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
        _ = try driver.frame(&timetable, EnteredTimetable.declare, &.{});
        _ = try driver.focus(&timetable, EnteredTimetable.declare, hour);
        const key: zui.Key = if (mode == .columns) .down else .up;
        const frame = try driver.pressKeys(&timetable, EnteredTimetable.declare, &.{key});
        try testing.expectEqual(Time{ .hour = 10, .minute = 45 }, timetable.time);
        if (mode == .columns) try testing.expectApproxEqAbs(0, try EnteredTimetable.rowOffset(frame, hour, 10), 0.01);
    }
}

const drop_zone_id: zui.Id = .of("papers");

const Customs = struct {
    taken: u32 = 0,
    browsed: u32 = 0,
    path_bytes: [64]u8 = undefined,
    path_len: usize = 0,

    fn declare(customs: *Customs, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .padding = .all(20) } });
        if (data.dropZone(ui, drop_zone_id, void, .{ .accept = &.{ "image/*", ".pdf" } })) |drop| switch (drop) {
            .files => |files| {
                customs.taken += 1;
                customs.path_len = 0;
                var paths = files.paths();
                while (paths.next()) |path| {
                    @memcpy(customs.path_bytes[customs.path_len..][0..path.len], path);
                    customs.path_len += path.len;
                    customs.path_bytes[customs.path_len] = ';';
                    customs.path_len += 1;
                }
            },
            .browse => customs.browsed += 1,
            .payload => {},
        };
        ui.close();
    }
};

fn droppedOn(rect: zui.Rect, fractions: [2]f32, items: []const u8) zui.Event {
    return .{ .data_dropped = .{ .position = .{ rect.x + rect.width * fractions[0], rect.y + rect.height * fractions[1] }, .items = items, .at = .zero } };
}

test "files dropped on a drop zone are taken through its patterns, without text dropped with them, and files dropped beside it are not" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var customs: Customs = .{};
    _ = try driver.frame(&customs, Customs.declare, &.{});
    var frame = try driver.frame(&customs, Customs.declare, &.{});
    const zone = frame.rectOf(drop_zone_id).?;
    _ = try driver.frame(&customs, Customs.declare, &.{droppedOn(zone, .{ 0.5, 0.5 }, "\x00/papers/bill.pdf\x00\x00/papers/notes.txt\x00\x02a note.pdf\x00\x00/photos/hold.JPG\x00")});
    try testing.expectEqual(1, customs.taken);
    try testing.expectEqualStrings("/papers/bill.pdf;/photos/hold.JPG;", customs.path_bytes[0..customs.path_len]);
    _ = try driver.frame(&customs, Customs.declare, &.{droppedOn(zone, .{ 0.5, 1.2 }, "\x00/papers/bill.pdf\x00")});
    try testing.expectEqual(1, customs.taken);
    frame = try driver.frame(&customs, Customs.declare, &.{});
    try testing.expectEqual(skinColor(.drop_zone, .idle), rectangleColorAt(frame, zone).?);
    try testing.expect(textCommand(frame, "Drop files here or") != null);
    try testing.expectEqual(zui.SemanticRole.group, (try nodeOf(frame, drop_zone_id)).role);
}

test "a drop of files a zone takes none of is refused for a moment, drawn in the danger color" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var customs: Customs = .{};
    _ = try driver.frame(&customs, Customs.declare, &.{});
    const zone = (try driver.frame(&customs, Customs.declare, &.{})).rectOf(drop_zone_id).?;
    _ = try driver.frame(&customs, Customs.declare, &.{droppedOn(zone, .{ 0.2, 0.2 }, "\x00/papers/notes.txt\x00\x03https://example.com/bill.pdf\x00")});
    try testing.expectEqual(0, customs.taken);
    var frame = try driver.frame(&customs, Customs.declare, &.{});
    try testing.expectEqual(skinColor(.drop_zone_rejected, .idle), rectangleColorAt(frame, zone).?);
    const refused = widgets.skin.zuiStyle(.drop_zone_rejected, .idle, &.{});
    try testing.expectEqual(tokens.colors.get(.idle).get(.danger), refused.border.?.color);
    try testing.expectEqual(2, refused.border.?.widths.top);
    try testing.expect(fixture.ui.nextFrame() == .at);
    frame = try waitFor(driver, &customs, Customs.declare, 1.6);
    frame = try driver.frame(&customs, Customs.declare, &.{});
    try testing.expectEqual(skinColor(.drop_zone, .idle), rectangleColorAt(frame, zone).?);
    try testing.expectEqual(1.5, widgets.skin.zuiStyle(.drop_zone, .idle, &.{}).border.?.widths.top);
}

test "a drop zone's link, clicked or activated with Enter, asks the application to choose files" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var customs: Customs = .{};
    _ = try driver.frame(&customs, Customs.declare, &.{});
    _ = try driver.click(&customs, Customs.declare, drop_zone_id.child("browse"));
    try testing.expectEqual(1, customs.browsed);
    _ = try driver.tabTo(&customs, Customs.declare, drop_zone_id.child("browse"));
    _ = try driver.pressKeys(&customs, Customs.declare, &.{.enter});
    try testing.expectEqual(2, customs.browsed);
    const frame = try driver.frame(&customs, Customs.declare, &.{});
    try testing.expectEqualStrings("choose files", (try nodeOf(frame, drop_zone_id.child("browse"))).label);
}

const Crate = struct { number: u32 };
const crate_id: zui.Id = .of("crate");

fn Quay(comptime QuayWidgets: type) type {
    return struct {
        widgets: QuayWidgets,
        taken: ?Crate = null,

        fn declare(quay: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .padding = .all(20), .child_gap = 40 } });
            ui.box(.{ .id = crate_id, .gestures = .{ .drag = true }, .layout = .{ .sizing = .{ .width = .fixed(60), .height = .fixed(60) } } });
            if (ui.dragging(crate_id) != null) ui.startDrag(crate_id, Crate{ .number = 7 });
            if (zui_widgets_data.of(quay.widgets).dropZone(ui, drop_zone_id, Crate, .{})) |drop| switch (drop) {
                .payload => |crate| quay.taken = crate,
                else => {},
            };
            ui.close();
        }
    };
}

const mouse = zui_testing.frame_queries.mouse;

fn dragCrateOntoZone(driver: anytype, quay: anytype, comptime declare: anytype) !*const Ui.Frame {
    const frame = try driver.frame(quay, declare, &.{});
    const crate = frame.rectOf(crate_id).?;
    const zone = frame.rectOf(drop_zone_id).?;
    const start: [2]f32 = .{ crate.x + 30, crate.y + 30 };
    const over: [2]f32 = .{ zone.x + zone.width / 2, zone.y + zone.height / 2 };
    _ = try driver.frame(quay, declare, &.{ .{ .pointer_move = .{ .pointer = mouse(driver, start) } }, .{ .pointer_down = .{ .pointer = mouse(driver, start) } } });
    _ = try driver.frame(quay, declare, &.{.{ .pointer_move = .{ .pointer = mouse(driver, .{ start[0], start[1] + 20 }) } }});
    return driver.frame(quay, declare, &.{.{ .pointer_move = .{ .pointer = mouse(driver, over) } }});
}

test "a payload of its type dragged over a drop zone draws it in the accent, and released on it is taken" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var quay: Quay(Widgets) = .{ .widgets = widgets };
    _ = try driver.frame(&quay, Quay(Widgets).declare, &.{});
    var frame = try dragCrateOntoZone(driver, &quay, Quay(Widgets).declare);
    frame = try driver.frame(&quay, Quay(Widgets).declare, &.{});
    const zone = frame.rectOf(drop_zone_id).?;
    const accent = widgets.skin.zuiStyle(.drop_zone_dragging_over, .idle, &.{});
    try testing.expectEqual(accent.background.?, rectangleColorAt(frame, zone).?);
    try testing.expectEqual(tokens.colors.get(.idle).get(.accent), accent.border.?.color);
    try testing.expect(accent.background.?.a < 255);
    const over: [2]f32 = .{ zone.x + zone.width / 2, zone.y + zone.height / 2 };
    _ = try driver.frame(&quay, Quay(Widgets).declare, &.{.{ .pointer_up = .{ .pointer = mouse(driver, over) } }});
    try testing.expectEqual(Crate{ .number = 7 }, quay.taken.?);
    frame = try driver.frame(&quay, Quay(Widgets).declare, &.{});
    try testing.expectEqual(widgets.skin.zuiStyle(.drop_zone, .idle, &.{}).background.?, rectangleColorAt(frame, zone).?);
}

const Recorded = struct {
    var asked: std.EnumArray(zui_widgets.Part, bool) = .initFill(false);

    pub fn zuiStyle(_: *const Recorded, part: zui_widgets.Part, _: zui.WidgetState, _: *const zui.Environment) zui_widgets.Style(Ui) {
        asked.set(part, true);
        return .{ .size = .{ 12, 24 } };
    }
};

test "every part the data components draw reaches the skin" {
    const RecordedWidgets = zui_widgets.Widgets(Ui, Recorded);
    inline for (zui_widgets_data.previews.all) |Component| {
        inline for (comptime std.meta.fieldNames(@TypeOf(Component.zuiPreviews))) |name| {
            const Shown = struct {
                fn declare(_: *void, ui: *Ui) void {
                    Component.declare(RecordedWidgets{ .skin = .{} }, ui, @field(Component.zuiPreviews, name));
                }
            };
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            var app = {};
            _ = try fixture.driver.frame(&app, Shown.declare, &.{});
            _ = try fixture.driver.pressKeys(&app, Shown.declare, &.{ .tab, .down });
            _ = try fixture.driver.frame(&app, Shown.declare, &.{});
        }
    }
    {
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        var quay: Quay(RecordedWidgets) = .{ .widgets = .{ .skin = .{} } };
        _ = try fixture.driver.frame(&quay, Quay(RecordedWidgets).declare, &.{});
        _ = try dragCrateOntoZone(&fixture.driver, &quay, Quay(RecordedWidgets).declare);
        _ = try fixture.driver.frame(&quay, Quay(RecordedWidgets).declare, &.{});
    }
    for (zui_widgets.data_parts) |part| {
        if (!Recorded.asked.get(part)) {
            std.debug.print("never asked for {t}\n", .{part});
            return error.PartNeverStyled;
        }
    }
}

fn ShownPreview(comptime Component: type) type {
    return struct {
        widgets: Widgets,
        content: Component.Content,

        fn declare(shown: *@This(), ui: *Ui) void {
            Component.declare(shown.widgets, ui, shown.content);
        }
    };
}

fn expectLineCentered(frame: *const Ui.Frame, bounds: zui.Rect, content: []const u8) !void {
    errdefer std.debug.print("in the control of \"{s}\"\n", .{content});
    const line = (textWithin(frame, bounds, content) orelse return error.TextNotDrawn).bounds;
    try testing.expect(line.height <= bounds.height);
    try testing.expectApproxEqAbs(bounds.y + bounds.height / 2, line.y + line.height / 2, 0.5);
}

test "every row, day and segment holds its line of text, centered, at every spacing and text scale" {
    const previews = zui_widgets_data.previews;
    const Held = struct { text: []const u8, id: zui.Id };
    const table: zui.Id = .of("preview.table");
    const calendar: zui.Id = .of("preview.calendar");
    const palette: zui.Id = .of("preview.command_palette");
    const cases = .{
        .{ previews.Table, previews.Table.zuiPreviews.plain, [_]Held{ .{ .text = "Name", .id = table.child("header") }, .{ .text = "release-notes.md", .id = table.indexedChild("row", 0) }, .{ .text = "12 KB", .id = table.indexedChild("row", 0) } } },
        .{ previews.Toolbar, previews.Toolbar.zuiPreviews.roomy, [_]Held{.{ .text = "Undo", .id = .of("preview.toolbar.undo") }} },
        .{ previews.StatusBar, previews.StatusBar.zuiPreviews.short, [_]Held{.{ .text = "Saved", .id = .of("preview.status_bar") }} },
        .{ previews.CommandPalette, previews.CommandPalette.zuiPreviews.every_command, [_]Held{.{ .text = "Zoom to fit", .id = palette.indexedChild("result", 4) }} },
        .{ previews.Calendar, previews.Calendar.zuiPreviews.single_day, [_]Held{.{ .text = "12", .id = calendar.indexedChild("day", 17) }} },
        .{ previews.TimePicker, previews.TimePicker.zuiPreviews.quarter_hours, [_]Held{.{ .text = "09", .id = zui.Id.of("preview.time_picker").child("hour") }} },
    };
    for (std.enums.values(zui.design.Spacing)) |spacing| for ([_]f32{ 1, 1.5, 2 }) |text_scale| {
        errdefer std.debug.print("at {t} spacing and a text scale of {d}\n", .{ spacing, text_scale });
        var factors = zui_design.default.factors;
        factors.spacing = spacing;
        var resolved: zui.design.Tokens(Ui, void) = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors, .text_scale = text_scale }, &resolved);
        inline for (cases) |case| {
            const Shown = ShownPreview(case[0]);
            var shown: Shown = .{ .content = case[1], .widgets = .{ .skin = .{ .tokens = &resolved } } };
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            fixture.driver.viewport = .{ 1280, 1200 };
            _ = try fixture.driver.frame(&shown, Shown.declare, &.{});
            const frame = try fixture.driver.frame(&shown, Shown.declare, &.{});
            for (case[2]) |held| try expectLineCentered(frame, frame.rectOf(held.id) orelse return error.NotDeclared, held.text);
        }
        {
            const Shown = ShownPreview(previews.Tree);
            var shown: Shown = .{ .content = previews.Tree.zuiPreviews.expanded, .widgets = .{ .skin = .{ .tokens = &resolved } } };
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            const frame = try fixture.driver.frame(&shown, Shown.declare, &.{});
            for (frame.semantics()) |node| if (node.role == .option) try expectLineCentered(frame, node.bounds, node.label);
        }
    };
}

const page_room = 16;

fn auditGlance(comptime Component: type, permutation: zui_design.Permutation, preview: anytype) !void {
    _ = try auditGlanceIn(Ui, &zui_design.default, Component, permutation, preview);
}

/// How one audited frame drew the blurs its parts declared.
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
    var fixture: FixtureOf(ContextType) = .{};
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

const frosted: zui.design.Design = frosted: {
    var frosted_design = zui_design.default;
    frosted_design.materials = .{ .chrome = .{ .blurred = .{ .alpha = 0.9, .radius = 24 } }, .overlay = .{ .blurred = .{ .alpha = 0.9, .radius = 24 } } };
    break :frosted frosted_design;
};

test "every data component's glance permutations audit clean in a blurred material, drawn and lowered" {
    var drawn: usize = 0;
    var lowered: usize = 0;
    inline for (zui_widgets_data.previews.all) |Component| {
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

test "every data component's glance permutations audit clean" {
    inline for (zui_widgets_data.previews.all) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            try auditGlance(Component, permutation, Glance.preview(permutation));
        }
    }
}

test "every data component audits clean in every scheme and density" {
    inline for (zui_widgets_data.previews.all) |Component| {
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

const VisibleRows = struct { first: usize, last: usize };

fn visibleRows(frame: *const Ui.Frame, body: zui.Rect, rows: usize) VisibleRows {
    var visible: VisibleRows = .{ .first = rows, .last = 0 };
    for (0..rows) |index| {
        const row = frame.rectOf(rowId(index)) orelse continue;
        if (row.y + row.height <= body.y + 0.5 or row.y >= body.y + body.height - 0.5) continue;
        visible.first = @min(visible.first, index);
        visible.last = @max(visible.last, index);
    }
    return visible;
}

test "Page Down in a table 400 high moves its row by one page less a row, and scrolls only far enough to show it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(200);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.focus(&harbor, Harbor.declare, table_id.child("body"));
    const expected = [_]struct { first: usize, last: usize, row: u64, offset: f32 }{
        .{ .first = 0, .last = 8, .row = 7, .offset = 0 },
        .{ .first = 6, .last = 14, .row = 14, .offset = 296 },
        .{ .first = 13, .last = 21, .row = 21, .offset = 604 },
    };
    for (expected) |page| {
        _ = try driver.pressKeys(&harbor, Harbor.declare, &.{.page_down});
        const frame = try driver.frame(&harbor, Harbor.declare, &.{});
        const visible = visibleRows(frame, frame.rectOf(table_id.child("body")).?, 200);
        try testing.expectEqual(page.first, visible.first);
        try testing.expectEqual(page.last, visible.last);
        try testing.expectEqualSlices(u64, &.{page.row}, harbor.selection.keys());
        try testing.expectApproxEqAbs(page.offset, fixture.ui.scrollOffset(table_id.child("body"))[1], 0.5);
    }
}

test "a focused table row draws the focus ring alike a button and a code view, in the focus color and the ring width" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var harbor: Harbor = undefined;
    harbor.init(20);
    _ = try driver.frame(&harbor, Harbor.declare, &.{});
    _ = try driver.tabTo(&harbor, Harbor.declare, table_id.child("body"));
    var frame = try driver.pressKeys(&harbor, Harbor.declare, &.{.down});
    const row = frame.rectOf(rowId(0)).?;
    var rings: usize = 0;
    for (frame.commands()) |command| {
        if (command.id != rowId(0).hash or command.payload != .border) continue;
        rings += 1;
        try testing.expectEqual(tokens.colors.get(.focused).get(.focus), command.payload.border.color);
        try testing.expectEqual(zui.Edges.all(tokens.focus_ring_width), command.payload.border.widths);
        try testing.expectApproxEqAbs(row.x - 4, command.bounds.x, 0.5);
        try testing.expectApproxEqAbs(row.y - 4, command.bounds.y, 0.5);
        try testing.expectApproxEqAbs(row.width + 8, command.bounds.width, 0.5);
        try testing.expectApproxEqAbs(row.height + 8, command.bounds.height, 0.5);
    }
    try testing.expectEqual(1, rings);

    _ = try driver.click(&harbor, Harbor.declare, rowId(1));
    frame = try driver.frame(&harbor, Harbor.declare, &.{});
    for (frame.commands()) |command| {
        if (command.id == rowId(1).hash and command.payload == .border) try testing.expect(!command.payload.border.color.eql(tokens.colors.get(.focused).get(.focus)));
    }
}

test "a command palette's scrim fades in alike a dialog's, each quarter of dialog_enter, to half the scrim's alpha" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var studio: Studio = undefined;
    studio.init();
    _ = try driver.frame(&studio, Studio.declare, &.{});
    _ = try driver.click(&studio, Studio.declare, .of("opener"));
    driver.frame_interval_ns = @intFromFloat(tokens.motion.dialog_enter.duration * std.time.ns_per_s / 4);
    try testing.expectEqual(158, tokens.colors.get(.idle).get(.scrim).a);
    for ([_]u8{ 46, 69, 78, 79, 79 }) |expected_alpha| {
        const frame = try driver.frame(&studio, Studio.declare, &.{});
        for (frame.commands()) |command| {
            if (command.id == palette_id.child("scrim").hash and command.payload == .rectangle) {
                try testing.expectEqual(expected_alpha, command.payload.rectangle.color.a);
                break;
            }
        } else return error.ScrimNotDrawn;
    }
}

const WrappingUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true, .flex_wrap = true } });
const wrapping_tokens = IconedTokensOf(WrappingUi);

const DelayRow = struct {
    width: f32,
    date: Date = november_12,
    time: Time = .{ .hour = 9, .minute = 30 },

    fn declare(row: *DelayRow, ui: *WrappingUi) void {
        const of_wrapping = zui_widgets_data.of(zui_widgets.Widgets(WrappingUi, zui_widgets.DesignSkin(WrappingUi)){ .skin = .{ .tokens = &wrapping_tokens } });
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(row.width) }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
        ui.wrapChildren();
        _ = of_wrapping.datePicker(ui, date_picker_id, &row.date, .{ .label = "New date" });
        _ = of_wrapping.timePicker(ui, time_picker_id, &row.time, .{ .label = "New time", .mode = .columns });
        ui.close();
    }
};

test "a date and a time picker in a row that centers share a middle on one line, and lie apart once they wrap" {
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| for ([_]f32{ 600, 200 }, [_]bool{ true, false }) |width, on_one_line| {
        var fixture: FixtureOf(WrappingUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.driver.scale = @splat(scale);
        var row: DelayRow = .{ .width = width };
        _ = try fixture.driver.frame(&row, DelayRow.declare, &.{});
        const frame = try fixture.driver.frame(&row, DelayRow.declare, &.{});
        const date = frame.rectOf(date_picker_id).?;
        const time = frame.rectOf(time_picker_id).?;
        if (on_one_line) {
            try testing.expect(date.x + date.width <= time.x);
            const middles_apart = (date.y + date.height / 2) - (time.y + time.height / 2);
            try testing.expect(@abs(middles_apart) * scale <= 0.5 + 1e-3);
        } else try testing.expect(date.y + date.height <= time.y);
    };
}

const EdgedOpener = struct {
    const Kind = enum { date_picker, time_picker, time_picker_with_clock, toolbar_overflow };

    kind: Kind,
    data: @TypeOf(data),
    at: zui.Alignment2,
    date: zui_widgets_data.Date = .{ .year = 2026, .month = 7, .day = 14 },
    time: zui_widgets_data.Time = .{ .hour = 9, .minute = 45 },

    fn declare(app: *EdgedOpener, ui: *Ui) void {
        ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = app.at } });
        defer ui.close();
        switch (app.kind) {
            .date_picker => _ = app.data.datePicker(ui, date_picker_id, &app.date, .{ .label = "Sails on" }),
            .time_picker, .time_picker_with_clock => _ = app.data.timePicker(ui, time_picker_id, &app.time, .{ .label = "Departs at", .clock = app.kind == .time_picker_with_clock }),
            .toolbar_overflow => {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(220) } } });
                var bar = app.data.toolbar(ui, .of("bar"), .{ .label = "Editing" });
                for ([_][]const u8{ "Undo", "Redo", "Crop", "Rotate", "Export" }) |name| _ = bar.item(ui, .dynamic(name), name, .{});
                bar.end(ui);
                ui.close();
            },
        }
    }

    fn opener(kind: Kind) zui.Id {
        return switch (kind) {
            .date_picker => date_picker_id.child("open"),
            .time_picker, .time_picker_with_clock => time_picker_id.child("open"),
            .toolbar_overflow => zui.Id.of("bar").child("more"),
        };
    }

    fn panel(kind: Kind) zui.Id {
        return switch (kind) {
            .date_picker => date_picker_id.child("popover").child("panel"),
            .time_picker, .time_picker_with_clock => time_picker_id.child("popover").child("panel"),
            .toolbar_overflow => zui.Id.of("bar").child("overflow").child("panel"),
        };
    }
};

test "the pickers and a toolbar's overflow open in their first frame where they stay, at each edge of the window, in both directions and at text scales 1 and 2" {
    inline for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = comptime TokensIn(.{ .theme = .dark, .text_scale = text_scale });
        for (std.enums.values(EdgedOpener.Kind)) |kind| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (std.enums.values(zui.Alignment)) |across| for (std.enums.values(zui.Alignment)) |down| {
            errdefer std.debug.print("{d} {t} {t} {t} {t}\n", .{ text_scale, kind, direction, across, down });
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            var app: EdgedOpener = .{ .kind = kind, .data = zui_widgets_data.of(Widgets{ .skin = .{ .tokens = &scaled_tokens } }), .at = .{ .x = across, .y = down } };
            _ = try driver.frame(&app, EdgedOpener.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } } });
            for (0..2) |_| _ = try driver.frame(&app, EdgedOpener.declare, &.{});
            const panel = EdgedOpener.panel(kind);
            const opened = (try driver.click(&app, EdgedOpener.declare, EdgedOpener.opener(kind))).rectOf(panel) orelse return error.NotOpened;
            for (0..3) |_| try testing.expectEqual(opened, (try driver.frame(&app, EdgedOpener.declare, &.{})).rectOf(panel).?);
        };
    }
}

const NestingSlidingUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true, .gestures = true, .nested_corners = true } });

fn TimeFieldIn(comptime ContextType: type) type {
    const Skinned = zui_widgets.Widgets(ContextType, zui_widgets.DesignSkin(ContextType));
    return struct {
        time: Time = .{ .hour = 9, .minute = 45 },
        picker: @TypeOf(zui_widgets_data.of(@as(Skinned, undefined))),
        mode: zui_widgets_data.TimeEntry,
        hour_cycle: zui_widgets_data.HourCycle = .h24,

        fn init(resolved: *const zui.design.Tokens(ContextType, void), mode: zui_widgets_data.TimeEntry, hour_cycle: zui_widgets_data.HourCycle) @This() {
            const skinned: Skinned = .{ .skin = .{ .tokens = resolved } };
            return .{ .picker = zui_widgets_data.of(skinned), .mode = mode, .hour_cycle = hour_cycle };
        }

        fn declare(app: *@This(), ui: *ContextType) void {
            ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = .{ .x = .center, .y = .center } } });
            _ = app.picker.timePicker(ui, time_picker_id, &app.time, .{ .label = "Departs at", .mode = app.mode, .hour_cycle = app.hour_cycle, .day_periods = .{ "am", "pm" } });
            ui.close();
        }

        /// The field the columns lie in: the first element the picker holds.
        fn fieldOf(frame: *const ContextType.Frame) !ContextType.Index {
            var children = frame.children(frame.lookup(time_picker_id.hash) orelse return error.NotDeclared);
            return children.next() orelse error.NoField;
        }
    };
}

fn rectangleOver(frame: anytype, bounds: zui.Rect) ?@TypeOf(frame.commands()[0].payload.rectangle) {
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and std.meta.eql(command.bounds, bounds)) return command.payload.rectangle;
    }
    return null;
}

test "the rows of a time picker's columns are veiled in the surface of their field, in every scheme" {
    for (std.enums.values(zui_design.Scheme)) |scheme| for ([_]zui_widgets_data.HourCycle{ .h24, .h12 }) |hour_cycle| {
        errdefer std.debug.print("{t}, {t}\n", .{ scheme, hour_cycle });
        const Field = TimeFieldIn(SlidingUi);
        var fixture: FixtureOf(SlidingUi) = .{};
        try fixture.init();
        defer fixture.deinit();
        var resolved: zui.design.Tokens(SlidingUi, void) = .{};
        _ = zui_design.resolve(zui_design.default, .{ .theme = scheme.side(), .contrast = if (scheme.environmentContrast() == .high) 1 else 0 }, &resolved);
        var app: Field = .init(&resolved, .columns, hour_cycle);
        _ = try fixture.driver.frame(&app, Field.declare, &.{});
        const frame = try fixture.driver.frame(&app, Field.declare, &.{});
        const field = frame.inspect(try Field.fieldOf(frame)).rect;
        const surface = rectangleOver(frame, field).?.color;
        const column = time_picker_id.child("hour");
        var veils: usize = 0;
        for ([_]usize{ 7, 8, 10, 11 }) |index| {
            const row = frame.rectOf(column.indexedChild("option", index)).?;
            const veil = rectangleOver(frame, row) orelse return error.NoVeil;
            try testing.expectEqual(surface.r, veil.color.r);
            try testing.expectEqual(surface.g, veil.color.g);
            try testing.expectEqual(surface.b, veil.color.b);
            veils += 1;
        }
        try testing.expectEqual(4, veils);
    };
}

fn expectNoChildAcrossFieldCorner(comptime ContextType: type) !void {
    const Field = TimeFieldIn(ContextType);
    var fixture: FixtureOf(ContextType) = .{};
    try fixture.init();
    defer fixture.deinit();
    var resolved: zui.design.Tokens(ContextType, void) = .{};
    for (std.enums.values(zui.design.CornerSize)) |size| for (std.enums.values(zui.CornerShape)) |shape| for (std.enums.values(zui.design.Spacing)) |spacing| for ([_]f32{ 1, 2 }) |text_scale| {
        errdefer std.debug.print("{t} corners, {t}, {t} spacing, text scale {d}\n", .{ size, shape, spacing, text_scale });
        var factors = zui_design.default.factors;
        factors.corner_radius = size;
        factors.corner_shape = shape;
        factors.spacing = spacing;
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors, .text_scale = text_scale }, &resolved);
        for ([_]zui_widgets_data.TimeEntry{ .columns, .typed }) |mode| {
            var app: Field = .init(&resolved, mode, .h12);
            _ = try fixture.driver.frame(&app, Field.declare, &.{});
            var frame = try fixture.driver.frame(&app, Field.declare, &.{});
            if (mode == .typed) {
                _ = try fixture.driver.click(&app, Field.declare, time_picker_id.child("open"));
                frame = try fixture.driver.frame(&app, Field.declare, &.{});
                try testing.expect(frame.rectOf(time_picker_id.child("times")) != null);
            }
            try testing.expectEqual(null, zui_testing.frame_queries.childAcrossCorner(frame, 0, resolved.space(.xs)));
            if (mode == .typed) {
                _ = try fixture.driver.pressKeys(&app, Field.declare, &.{.escape});
                _ = try fixture.driver.frame(&app, Field.declare, &.{});
            }
            if (mode == .columns) {
                const field = try Field.fieldOf(frame);
                const rect = frame.inspect(field).rect;
                const room = frame.layoutOf(field).padding;
                try testing.expectApproxEqAbs(resolved.space(.s), room.left, 0.01);
                try testing.expectApproxEqAbs(resolved.space(.xs), room.top, 0.01);
                const hour = frame.rectOf(time_picker_id.child("hour")).?;
                try testing.expectApproxEqAbs(room.left, hour.x - rect.x, 0.01);
                try testing.expectApproxEqAbs(room.top, hour.y - rect.y, 0.01);
                try testing.expectApproxEqAbs(room.bottom, rect.y + rect.height - hour.y - hour.height, 0.01);
            }
        }
    };
}

test "no child crosses the corner of a time picker's field or of its list of times, at every corner size and shape, spacing and text scale" {
    try expectNoChildAcrossFieldCorner(SlidingUi);
    try expectNoChildAcrossFieldCorner(NestingSlidingUi);
}

test "a time picker's columns keep their field's corners concentric, and its list of times lies in a panel with a dropdown list's surface, border and room" {
    const Field = TimeFieldIn(NestingSlidingUi);
    var fixture: FixtureOf(NestingSlidingUi) = .{};
    try fixture.init();
    defer fixture.deinit();
    var resolved: zui.design.Tokens(NestingSlidingUi, void) = .{};
    for (std.enums.values(zui.design.CornerSize)) |size| for (std.enums.values(zui.CornerShape)) |shape| {
        errdefer std.debug.print("{t} corners, {t}\n", .{ size, shape });
        var factors = zui_design.default.factors;
        factors.corner_radius = size;
        factors.corner_shape = shape;
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &resolved);
        var columns: Field = .init(&resolved, .columns, .h24);
        _ = try fixture.driver.frame(&columns, Field.declare, &.{});
        var frame = try fixture.driver.frame(&columns, Field.declare, &.{});
        const field = try Field.fieldOf(frame);
        const hour = frame.lookup(time_picker_id.child("hour").hash).?;
        const outer = frame.drawnCornerRadius(field).top_left;
        const inner = frame.drawnCornerRadius(hour).top_left;
        const room = frame.layoutOf(field).padding;
        if (inner > 0) try testing.expectApproxEqAbs(outer, inner + @max(room.left, room.top) * shape.radiusPerGap(), 0.5);
        try testing.expect(outer >= inner);

        var typed: Field = .init(&resolved, .typed, .h24);
        _ = try fixture.driver.frame(&typed, Field.declare, &.{});
        _ = try fixture.driver.click(&typed, Field.declare, time_picker_id.child("open"));
        frame = try fixture.driver.frame(&typed, Field.declare, &.{});
        const list = time_picker_id.child("times");
        const panel_id = list.child("panel");
        const panel = frame.rectOf(panel_id).?;
        const view = frame.rectOf(list).?;
        const popup = typed.picker.widgets.style(&fixture.ui, .dropdown_popup, .idle);
        try testing.expectApproxEqAbs(popup.padding.left, view.x - panel.x, 0.01);
        try testing.expectApproxEqAbs(popup.padding.top, view.y - panel.y, 0.01);
        try testing.expectApproxEqAbs(popup.padding.right, panel.x + panel.width - view.x - view.width, 0.01);
        try testing.expectApproxEqAbs(popup.padding.bottom, panel.y + panel.height - view.y - view.height, 0.01);
        const surface = rectangleOver(frame, panel).?;
        try testing.expectEqual(popup.background.?, surface.color);
        const selected = frame.rectOf(list.indexedChild("time", 39)).?;
        try testing.expect(selected.x >= panel.x + popup.padding.left - 0.01 and selected.y >= panel.y + popup.padding.top - 0.01);
        try testing.expect(selected.x + selected.width <= panel.x + panel.width - popup.padding.right + 0.01);
        _ = try fixture.driver.pressKeys(&typed, Field.declare, &.{.escape});
    };
}
