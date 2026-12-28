const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_widgets = @import("zui_widgets");
const zui_widgets_views = @import("zui_widgets_views.zig");
const zui_design = @import("zui_design");

const testing = std.testing;
const Text = zui_testing.FixedMetricsText(u16);
const limits: zui.Limits = .{
    .max_elements = 4096,
    .max_text_bytes = 16384,
    .max_depth = 24,
    .max_render_commands = 8192,
    .state_slots = 512,
    .measure_cache_entries = 1024,
};
const Ui = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true } });

fn TokensIn(comptime preferences: zui_design.Preferences) zui.design.Tokens(Ui, void) {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(zui_design.default, preferences, &resolved);
    return resolved;
}

const tokens = TokensIn(.{ .theme = .dark });
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const widgets: Widgets = .{ .skin = .{ .tokens = &tokens } };
const views = zui_widgets_views.of(widgets);

const Fixture = struct {
    text: Text = .{},
    ui: Ui = undefined,
    driver: zui_testing.Driver(Ui) = undefined,

    fn init(fixture: *Fixture) !void {
        fixture.ui = try .init(testing.allocator, testing.io, &fixture.text);
        fixture.driver = .{ .ui = &fixture.ui };
    }

    fn deinit(fixture: *Fixture) void {
        fixture.ui.deinit(testing.allocator);
    }
};

const nodeOf = zui_testing.frame_queries.nodeOf;

const textCommand = zui_testing.frame_queries.textCommand;

const rectangleColorAt = zui_testing.frame_queries.rectangleColorAt;

fn paintedAt(frame: anytype, point: [2]f32, color: zui.Color) bool {
    for (frame.commands()) |command| {
        if (command.payload != .rectangle or !std.meta.eql(command.payload.rectangle.color, color)) continue;
        const drawn = command.bounds;
        if (point[0] >= drawn.x and point[1] >= drawn.y and point[0] <= drawn.x + drawn.width and point[1] <= drawn.y + drawn.height) return true;
    }
    return false;
}

fn extentOf(frame: anytype, color: zui.Color, narrower_than: f32) ?zui.Rect {
    var extent: ?zui.Rect = null;
    for (frame.commands()) |command| {
        if (command.payload != .rectangle or !std.meta.eql(command.payload.rectangle.color, color)) continue;
        const drawn = command.bounds;
        if (drawn.width >= narrower_than) continue;
        extent = if (extent) |joined| .{
            .x = @min(joined.x, drawn.x),
            .y = @min(joined.y, drawn.y),
            .width = @max(joined.x + joined.width, drawn.x + drawn.width) - @min(joined.x, drawn.x),
            .height = @max(joined.y + joined.height, drawn.y + drawn.height) - @min(joined.y, drawn.y),
        } else drawn;
    }
    return extent;
}

const rectanglesOf = zui_testing.frame_queries.rectanglesOf;

fn skinColor(part: zui_widgets.Part) zui.Color {
    return widgets.skin.zuiStyle(part, .idle, &.{}).background.?;
}

const mouse = zui_testing.frame_queries.mouse;

fn hoverAt(driver: anytype, app: anytype, comptime declare: anytype, id: zui.Id, fractions: [2]f32) !*const Ui.Frame {
    const position = try driver.pointOn(id, fractions);
    return driver.frame(app, declare, &.{.{ .pointer_move = .{ .pointer = mouse(driver, position) } }});
}

fn within(inner: zui.Rect, outer: zui.Rect) bool {
    return inner.y >= outer.y - 1 and inner.y + inner.height <= outer.y + outer.height + 1;
}

/// Lines made as the view asks for them.
const Log = struct {
    lines: usize,

    pub fn count(log: Log) usize {
        return log.lines;
    }

    pub fn line(_: Log, index: usize) []const u8 {
        return if (index % 7 == 3) "sync with berth 4 failed" else "request took 12 ms";
    }
};

fn levelOf(_: usize, line: []const u8) ?std.log.Level {
    return if (std.mem.indexOf(u8, line, "failed") != null) .err else null;
}

const log_id: zui.Id = .of("log");
const log_body_id = log_id.child("body");
const latest_id = log_id.child("latest");

fn lineId(index: usize) zui.Id {
    return log_id.indexedChild("line", index);
}

const Console = struct {
    log: Log,
    following: bool = false,
    follows: bool = false,
    highlighted_lines: []const usize = &.{},
    current: ?usize = null,

    fn declare(console: *Console, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(600), .height = .fixed(400) } } });
        views.codeView(ui, log_id, console.log, .{
            .follow_tail = if (console.follows) &console.following else null,
            .level = levelOf,
            .highlighted_lines = console.highlighted_lines,
            .current_line = console.current,
            .label = "Service log",
        });
        ui.close();
    }
};

fn declaredOf(lines: usize) !struct { elements: usize, commands: usize } {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var console: Console = .{ .log = .{ .lines = lines } };
    _ = try fixture.driver.frame(&console, Console.declare, &.{});
    const frame = try fixture.driver.frame(&console, Console.declare, &.{});
    return .{ .elements = frame.elementCount(), .commands = frame.commands().len };
}

test "a code view of a million lines declares as much as one of a hundred" {
    const hundred = try declaredOf(100);
    const million = try declaredOf(1_000_000);
    try testing.expectEqual(hundred.elements, million.elements);
    try testing.expectEqual(hundred.commands, million.commands);
}

test "a code view declares only the lines in view, numbered in its gutter, and End reaches the last of a million" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var console: Console = .{ .log = .{ .lines = 1_000_000 } };
    _ = try driver.frame(&console, Console.declare, &.{});
    var frame = try driver.frame(&console, Console.declare, &.{});
    const line_height = frame.rectOf(lineId(0)).?.height;
    const in_view: usize = @intFromFloat(@ceil(frame.rectOf(log_body_id).?.height / line_height));
    try testing.expect(frame.rectOf(lineId(in_view)) != null);
    try testing.expect(frame.rectOf(lineId(in_view + 2)) == null);
    try testing.expect(textCommand(frame, "1") != null);
    try testing.expectEqual(zui.SemanticRole.scroll_area, (try nodeOf(frame, log_body_id)).role);

    _ = try driver.focus(&console, Console.declare, log_body_id);
    _ = try driver.pressKeys(&console, Console.declare, &.{.end});
    frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(textCommand(frame, "1000000") != null);
    try testing.expect(within(frame.rectOf(lineId(999_999)).?, frame.rectOf(log_body_id).?));
    try testing.expect(frame.rectOf(lineId(0)) == null);

    _ = try driver.pressKeys(&console, Console.declare, &.{.home});
    frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(frame.rectOf(lineId(0)) != null);
    _ = try driver.pressKeys(&console, Console.declare, &.{ .page_down, .down });
    frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(frame.rectOf(lineId(0)) == null);
    try testing.expect(frame.rectOf(lineId(in_view + 1)) != null);
}

test "a code view's lines end where its scrollbar is drawn, and reach its edge where they all fit" {
    for ([_]usize{ 1_000, 2 }) |lines| {
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        var console: Console = .{ .log = .{ .lines = lines } };
        for (0..2) |_| _ = try fixture.driver.frame(&console, Console.declare, &.{});
        const frame = try fixture.driver.frame(&console, Console.declare, &.{});
        const body = frame.rectOf(log_body_id).?;
        const room = widgets.scrollbarRoom(&fixture.ui);
        try testing.expect(room > 0);
        const line = frame.rectOf(lineId(0)).?;
        try testing.expectApproxEqAbs(body.x + body.width - if (lines == 2) 0 else room, line.x + line.width, 0.01);
    }
}

const Letter = struct {
    count: usize = 200,
    wide_line: usize,

    fn declare(letter: *Letter, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(600), .height = .fixed(400) } } });
        views.codeView(ui, log_id, LetterLines{ .lines = letter.count, .wide_line = letter.wide_line }, .{ .label = "Letter" });
        ui.close();
    }
};

const LetterLines = struct {
    lines: usize,
    wide_line: usize,

    pub fn count(letter: LetterLines) usize {
        return letter.lines;
    }

    pub fn line(letter: LetterLines, index: usize) []const u8 {
        return if (index == letter.wide_line) "wide " ** 60 else "short";
    }
};

const log_columns_id = log_id.child("columns");
const sideways_strip_id = log_columns_id.child("horizontal_track");

test "a code view with a line wider than itself scrolls sideways by a bar along its bottom, beneath its lines alone" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var letter: Letter = .{ .wide_line = 2 };
    for (0..2) |_| _ = try driver.frame(&letter, Letter.declare, &.{});
    var frame = try driver.frame(&letter, Letter.declare, &.{});
    const body = frame.rectOf(log_body_id).?;
    const columns = frame.rectOf(log_columns_id).?;
    const strip = frame.rectOf(sideways_strip_id).?;
    try testing.expectApproxEqAbs(columns.x, strip.x, 0.01);
    try testing.expectApproxEqAbs(columns.width, strip.width, 0.01);
    try testing.expectApproxEqAbs(body.y + body.height, strip.y + strip.height, 0.01);

    _ = try driver.clickAt(&letter, Letter.declare, sideways_strip_id, .{ 0.98, 0.5 });
    _ = try driver.frame(&letter, Letter.declare, &.{});
    const paged = fixture.ui.scrollOffset(log_columns_id)[0];
    try testing.expect(paged > columns.width / 2);

    _ = try driver.focus(&letter, Letter.declare, log_body_id);
    _ = try driver.pressKeys(&letter, Letter.declare, &.{.end});
    frame = try driver.frame(&letter, Letter.declare, &.{});
    try testing.expectEqual(null, frame.rectOf(lineId(2)));
    try testing.expectApproxEqAbs(paged, fixture.ui.scrollOffset(log_columns_id)[0], 0.01);
    const last = frame.rectOf(lineId(letter.count - 1)).?;
    try testing.expectApproxEqAbs(body.y + body.height - widgets.scrollbarRoom(&fixture.ui), last.y + last.height, 0.51);

    letter = .{ .count = 20, .wide_line = 99 };
    for (0..2) |_| _ = try driver.frame(&letter, Letter.declare, &.{});
    frame = try driver.frame(&letter, Letter.declare, &.{});
    try testing.expectEqual(null, frame.rectOf(sideways_strip_id));
}

test "highlighted lines draw in the selection's colors, the current line tinted, and an error's level tag on the danger's container" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var console: Console = .{ .log = .{ .lines = 40 }, .highlighted_lines = &.{ 1, 5 }, .current = 2 };
    _ = try driver.frame(&console, Console.declare, &.{});
    const frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expectEqual(skinColor(.code_view_highlight), rectangleColorAt(frame, frame.rectOf(lineId(1)).?).?);
    try testing.expectEqual(skinColor(.code_view_highlight), rectangleColorAt(frame, frame.rectOf(lineId(5)).?).?);
    try testing.expectEqual(skinColor(.code_view_current_line), rectangleColorAt(frame, frame.rectOf(lineId(2)).?).?);
    try testing.expectEqual(null, rectangleColorAt(frame, frame.rectOf(lineId(4)).?));
    try testing.expect((try nodeOf(frame, lineId(1))).state.selected);

    const tag = textCommand(frame, "ERROR").?;
    try testing.expect(within(tag.bounds, frame.rectOf(lineId(3)).?));
    try testing.expect(paintedAt(frame, .{ tag.bounds.x + tag.bounds.width / 2, tag.bounds.y + tag.bounds.height / 2 }, skinColor(.code_view_level_error)));
    const highlighted_text = widgets.skin.zuiStyle(.code_view_highlight, .idle, &.{}).text.color;
    for (frame.commands()) |command| {
        if (command.payload != .text or !within(command.bounds, frame.rectOf(lineId(1)).?) or command.bounds.x < frame.rectOf(lineId(1)).?.x) continue;
        try testing.expectEqual(highlighted_text, command.payload.text.style.color);
    }
}

test "following the tail keeps the last line in sight as lines arrive, until a scroll up shows the chip that resumes it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var console: Console = .{ .log = .{ .lines = 100 }, .follows = true, .following = true };
    _ = try driver.frame(&console, Console.declare, &.{});
    var frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(within(frame.rectOf(lineId(99)).?, frame.rectOf(log_body_id).?));
    try testing.expect(frame.rectOf(latest_id) == null);

    console.log.lines = 250;
    frame = try driver.frame(&console, Console.declare, &.{});
    frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(within(frame.rectOf(lineId(249)).?, frame.rectOf(log_body_id).?));

    _ = try driver.focus(&console, Console.declare, log_body_id);
    _ = try driver.pressKeys(&console, Console.declare, &.{ .page_up, .page_up });
    try testing.expect(!console.following);
    console.log.lines = 260;
    frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(frame.rectOf(lineId(259)) == null);
    try testing.expect(frame.rectOf(latest_id) != null);
    try testing.expect(textCommand(frame, "Jump to latest") != null);

    _ = try driver.click(&console, Console.declare, latest_id);
    try testing.expect(console.following);
    frame = try driver.frame(&console, Console.declare, &.{});
    try testing.expect(within(frame.rectOf(lineId(259)).?, frame.rectOf(log_body_id).?));
    try testing.expect(frame.rectOf(latest_id) == null);

    _ = try driver.focus(&console, Console.declare, log_body_id);
    _ = try driver.pressKeys(&console, Console.declare, &.{.up});
    try testing.expect(!console.following);
    _ = try driver.pressKeys(&console, Console.declare, &.{.end});
    try testing.expect(console.following);
}

const sparkline_id: zui.Id = .of("latency");

const Readings = struct {
    values: []const f32,
    shade_area: bool = true,
    baseline: ?f32 = null,
    width: f32 = 240,

    fn declare(readings: *Readings, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(readings.width + 60), .height = .fixed(200) } } });
        views.sparkline(ui, sparkline_id, readings.values, .{ .shade_area = readings.shade_area, .baseline = readings.baseline, .label = "Latency", .width = .fixed(readings.width), .height = 40 });
        ui.close();
    }
};

fn sparklineFrame(fixture: *Fixture, readings: *Readings) !*const Ui.Frame {
    _ = try fixture.driver.frame(readings, Readings.declare, &.{});
    return fixture.driver.frame(readings, Readings.declare, &.{});
}

test "a sparkline's line spans its width from the lowest value at the bottom to the highest at the top, its endpoint at the last" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var readings: Readings = .{ .values = &.{ 1, 5, 3 }, .shade_area = false };
    const frame = try sparklineFrame(&fixture, &readings);
    const box = frame.rectOf(sparkline_id).?;
    const endpoint = widgets.skin.zuiStyle(.sparkline_endpoint, .idle, &.{});
    const inset = endpoint.size[0] / 2;
    const line = extentOf(frame, skinColor(.sparkline_line), endpoint.size[0]).?;
    const stroke = widgets.skin.zuiStyle(.sparkline_line, .idle, &.{}).size[0];
    try testing.expectApproxEqAbs(box.x + inset, line.x, 0.5);
    try testing.expectApproxEqAbs(box.x + box.width - inset, line.x + line.width, 0.5);
    try testing.expectApproxEqAbs(box.y + inset - stroke / 2, line.y, 0.5);
    try testing.expectApproxEqAbs(box.y + box.height - inset + stroke / 2, line.y + line.height, 0.5);
    const last_y = box.y + inset + (box.height - 2 * inset) * 0.5;
    try testing.expectEqual(endpoint.background.?, rectangleColorAt(frame, .{ .x = box.x + box.width - inset - endpoint.size[0] / 2, .y = last_y - endpoint.size[0] / 2, .width = endpoint.size[0], .height = endpoint.size[0] }).?);

    const node = try nodeOf(frame, sparkline_id);
    try testing.expectEqual(zui.SemanticRole.image, node.role);
    try testing.expectEqualStrings("latest 3.00, lowest 1.00, highest 5.00", node.value.text);
}

test "a sparkline shades the area beneath its line and dashes its baseline, each in its own boxes" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var readings: Readings = .{ .values = &.{ 4, 6, 5, 8 }, .shade_area = false };
    const bare = (try sparklineFrame(&fixture, &readings)).commands().len;
    readings.shade_area = true;
    const shaded = (try sparklineFrame(&fixture, &readings)).commands().len;
    try testing.expect(shaded > bare);
    readings.baseline = 5;
    const frame = try sparklineFrame(&fixture, &readings);
    const dash = widgets.skin.zuiStyle(.sparkline_baseline, .idle, &.{});
    const dashes = rectanglesOf(frame, dash.background.?);
    try testing.expectEqual(@as(usize, @intFromFloat(@ceil(240 / (dash.size[0] + dash.gap)))), dashes);
}

test "a sparkline's line, area and baseline clip in a few layers at any width and for any number of values" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var values: [300]f32 = undefined;
    for (&values, 0..) |*value, index| value.* = @floatFromInt(index % 17);
    var readings: Readings = .{ .values = &values, .baseline = 8 };
    for ([_]f32{ 120, 240, 600, 2000 }) |width| {
        readings.width = width;
        const frame = try sparklineFrame(&fixture, &readings);
        var clips: usize = 0;
        for (frame.commands()) |command| clips += @intFromBool(command.payload == .clip_begin);
        const baseline_area_line_and_endpoint = 4;
        try testing.expect(clips <= baseline_area_line_and_endpoint + 1);
        try testing.expect(rectanglesOf(frame, skinColor(.sparkline_line)) >= 50);
    }
}

test "a sparkline of a flat series draws a level line at any magnitude, mid-height alone and at its value beside a baseline" {
    const Case = struct { value: f32, baseline: ?f32, share_down: f32 };
    const cases = [_]Case{
        .{ .value = 0, .baseline = null, .share_down = 0.5 },
        .{ .value = 50, .baseline = null, .share_down = 0.5 },
        .{ .value = 1e6, .baseline = null, .share_down = 0.5 },
        .{ .value = -1e6, .baseline = null, .share_down = 0.5 },
        .{ .value = 0, .baseline = 0, .share_down = 0.5 },
        .{ .value = 50, .baseline = 0, .share_down = 0 },
        .{ .value = 1e6, .baseline = 0, .share_down = 0 },
        .{ .value = -1e6, .baseline = 0, .share_down = 1 },
        .{ .value = 50, .baseline = 50, .share_down = 0.5 },
        .{ .value = 1e6, .baseline = 1e6, .share_down = 0.5 },
    };
    const endpoint = widgets.skin.zuiStyle(.sparkline_endpoint, .idle, &.{});
    const inset = endpoint.size[0] / 2;
    for (cases) |case| {
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        const values = [_]f32{ case.value, case.value, case.value };
        var readings: Readings = .{ .values = &values, .baseline = case.baseline };
        const frame = try sparklineFrame(&fixture, &readings);
        try testing.expectEqual(null, frame.sweep());
        for (frame.commands()) |command| {
            const drawn = command.bounds;
            for ([_]f32{ drawn.x, drawn.y, drawn.width, drawn.height }) |coordinate| try testing.expect(std.math.isFinite(coordinate));
        }
        const box = frame.rectOf(sparkline_id).?;
        const line = extentOf(frame, skinColor(.sparkline_line), endpoint.size[0]).?;
        const level = box.y + inset + (box.height - 2 * inset) * case.share_down;
        try testing.expectApproxEqAbs(level, line.y + line.height / 2, 0.5);
        try testing.expectApproxEqAbs(box.x + inset, line.x, 0.5);
        try testing.expectApproxEqAbs(box.x + box.width - inset, line.x + line.width, 0.5);
    }
}

const chart_id: zui.Id = .of("quarters");
const plot_id = chart_id.child("plot");

const quarter_series = [_]zui_widgets_views.Series{
    .{ .name = "Revenue", .values = &.{ 42, 51, 48, 60 } },
    .{ .name = "Costs", .values = &.{ 30, 33, 35, 36 } },
};

const Ledger = struct {
    kind: zui_widgets_views.ChartKind = .bar,
    shown: ?usize = null,

    fn declare(ledger: *Ledger, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(600), .height = .fixed(400) }, .padding = .all(40) } });
        ledger.shown = views.chart(ui, chart_id, &quarter_series, .{ .kind = ledger.kind, .x_labels = &.{ "Q1", "Q2", "Q3", "Q4" }, .label = "Quarters", .height = .fixed(300) });
        ui.close();
    }
};

test "a chart's grid lines fall at round values, four to six of them, each named along its side" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var ledger: Ledger = .{};
    _ = try fixture.driver.frame(&ledger, Ledger.declare, &.{});
    const frame = try fixture.driver.frame(&ledger, Ledger.declare, &.{});
    for ([_][]const u8{ "0", "20", "40", "60" }) |value| try testing.expect(textCommand(frame, value) != null);
    try testing.expectEqual(4, rectanglesOf(frame, skinColor(.chart_grid)));
    const plot = frame.rectOf(plot_id).?;
    const top_label = textCommand(frame, "60").?.bounds;
    try testing.expectApproxEqAbs(plot.y, top_label.y + top_label.height / 2, 0.5);
    for ([_][]const u8{ "Q1", "Q2", "Q3", "Q4", "Revenue", "Costs" }) |name| try testing.expect(textCommand(frame, name) != null);
}

test "each series' bars take the palette in order, the accent first and violet next" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var ledger: Ledger = .{};
    _ = try fixture.driver.frame(&ledger, Ledger.declare, &.{});
    const frame = try fixture.driver.frame(&ledger, Ledger.declare, &.{});
    try testing.expectEqual(tokens.colors.get(.idle).get(.accent), skinColor(.chart_series_1));
    try testing.expectEqual(tokens.categories.get(.violet).fill, skinColor(.chart_series_2));
    try testing.expectEqual(tokens.categories.get(.green).fill, skinColor(.chart_series_6));
    const bars_and_legend_swatch = 4 + 1;
    try testing.expectEqual(bars_and_legend_swatch, rectanglesOf(frame, skinColor(.chart_series_1)));
    try testing.expectEqual(bars_and_legend_swatch, rectanglesOf(frame, skinColor(.chart_series_2)));
    const plot = frame.rectOf(plot_id).?;
    const band = plot.width / 4;
    const tallest = plot.y + plot.height * (1 - 60.0 / 60.0);
    try testing.expect(paintedAt(frame, .{ plot.x + band * 3 + band * 0.25, tallest + 1 }, skinColor(.chart_series_1)));
    try testing.expect(!paintedAt(frame, .{ plot.x + band * 3 + band * 0.25, tallest - 1 }, skinColor(.chart_series_1)));
}

test "the pointer over a point shows a tooltip of each series' value beside its swatch" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var ledger: Ledger = .{};
    _ = try driver.frame(&ledger, Ledger.declare, &.{});
    _ = try driver.frame(&ledger, Ledger.declare, &.{});
    try testing.expectEqual(null, ledger.shown);
    _ = try hoverAt(driver, &ledger, Ledger.declare, plot_id, .{ 0.6, 0.9 });
    const frame = try driver.frame(&ledger, Ledger.declare, &.{});
    try testing.expectEqual(2, ledger.shown);
    try testing.expect(textCommand(frame, "Revenue: 48") != null);
    try testing.expect(textCommand(frame, "Costs: 35") != null);
    const tooltip = frame.rectOf(chart_id.child("tooltip")).?;
    try testing.expectEqual(zui.SemanticRole.tooltip, (try nodeOf(frame, chart_id.child("tooltip"))).role);
    const swatch = widgets.skin.zuiStyle(.chart_tooltip_swatch, .idle, &.{});
    const costs = textCommand(frame, "Costs: 35").?.bounds;
    try testing.expect(paintedAt(frame, .{ costs.x - swatch.size[0] / 2 - 1, costs.y + costs.height / 2 }, skinColor(.chart_series_2)));
    try testing.expect(costs.x > tooltip.x and costs.x + costs.width < tooltip.x + tooltip.width);
}

test "Left and Right move a focused chart's point, Home and End to the ends, and it names the point it is on" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var ledger: Ledger = .{};
    _ = try driver.frame(&ledger, Ledger.declare, &.{});
    _ = try driver.tabTo(&ledger, Ledger.declare, plot_id);
    try testing.expectEqual(0, ledger.shown);
    _ = try driver.pressKeys(&ledger, Ledger.declare, &.{.right});
    try testing.expectEqual(1, ledger.shown);
    _ = try driver.pressKeys(&ledger, Ledger.declare, &.{.end});
    try testing.expectEqual(3, ledger.shown);
    _ = try driver.pressKeys(&ledger, Ledger.declare, &.{.right});
    try testing.expectEqual(3, ledger.shown);
    _ = try driver.pressKeys(&ledger, Ledger.declare, &.{.home});
    try testing.expectEqual(0, ledger.shown);
    const frame = try driver.pressKeys(&ledger, Ledger.declare, &.{.left});
    try testing.expectEqual(0, ledger.shown);
    const node = try nodeOf(frame, plot_id);
    try testing.expectEqual(zui.SemanticRole.image, node.role);
    try testing.expectEqualStrings("Q1: Revenue 42, Costs 30", node.value.text);
}

test "a line chart draws a line per series and a ringed dot on each at the point shown" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var ledger: Ledger = .{ .kind = .line };
    _ = try driver.frame(&ledger, Ledger.declare, &.{});
    _ = try driver.tabTo(&ledger, Ledger.declare, plot_id);
    const frame = try driver.pressKeys(&ledger, Ledger.declare, &.{.right});
    const plot = frame.rectOf(plot_id).?;
    const band = plot.width / 4;
    const point = widgets.skin.zuiStyle(.chart_point, .idle, &.{});
    const revenue_y = plot.y + plot.height * (1 - 51.0 / 60.0);
    try testing.expectEqual(skinColor(.chart_series_1), rectangleColorAt(frame, .{ .x = plot.x + band * 1.5 - point.size[0] / 2, .y = revenue_y - point.size[0] / 2, .width = point.size[0], .height = point.size[0] }).?);
    const line = extentOf(frame, skinColor(.chart_series_2), 3).?;
    try testing.expectApproxEqAbs(plot.x + band / 2, line.x, 0.5);
    try testing.expectApproxEqAbs(plot.x + band * 3.5, line.x + line.width, 1);
}

const timeline_id: zui.Id = .of("clip");
const track_id = timeline_id.child("track");

const Clip = struct {
    playhead: f64 = 10,
    changes: u32 = 0,

    fn declare(clip: *Clip, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(600), .height = .fixed(200) } } });
        if (views.timeline(ui, timeline_id, &clip.playhead, .{ .duration = 120, .markers = &.{ 30, 90 }, .ranges = &.{.{ .start = 40, .end = 60 }}, .label = "Clip" })) clip.changes += 1;
        ui.close();
    }
};

test "a press on a timeline's track places the playhead, and a drag scrubs it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var clip: Clip = .{};
    _ = try driver.frame(&clip, Clip.declare, &.{});
    _ = try driver.clickAt(&clip, Clip.declare, track_id, .{ 0.5, 0.5 });
    try testing.expectApproxEqAbs(60, clip.playhead, 0.01);
    try testing.expectEqual(1, clip.changes);
    _ = try driver.drag(&clip, Clip.declare, track_id, .{ 0.25, 0.5 }, .{ 0.75, 0.5 });
    try testing.expectApproxEqAbs(90, clip.playhead, 0.01);
    _ = try driver.drag(&clip, Clip.declare, track_id, .{ 0.5, 0.5 }, .{ 2, 0.5 });
    try testing.expectEqual(120, clip.playhead);
}

test "the arrows step a timeline's playhead, Page Up and Down ten steps, Home and End to its ends, and with Ctrl to the next marker" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var clip: Clip = .{};
    _ = try driver.frame(&clip, Clip.declare, &.{});
    _ = try driver.focus(&clip, Clip.declare, track_id);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.right});
    try testing.expectApproxEqAbs(11.2, clip.playhead, 1e-9);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.page_up});
    try testing.expectApproxEqAbs(23.2, clip.playhead, 1e-9);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{ .left, .page_down });
    try testing.expectApproxEqAbs(10, clip.playhead, 1e-9);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.end});
    try testing.expectEqual(120, clip.playhead);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.home});
    try testing.expectEqual(0, clip.playhead);
    driver.modifiers = .{ .control = true };
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.right});
    try testing.expectEqual(30, clip.playhead);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.right});
    try testing.expectEqual(90, clip.playhead);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.right});
    try testing.expectEqual(90, clip.playhead);
    _ = try driver.pressKeys(&clip, Clip.declare, &.{.left});
    try testing.expectEqual(30, clip.playhead);
}

test "an adjust action steps a timeline's playhead, which it reports as a slider" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var clip: Clip = .{};
    _ = try driver.frame(&clip, Clip.declare, &.{});
    _ = try driver.action(&clip, Clip.declare, track_id, .{ .adjust = 2 });
    try testing.expectApproxEqAbs(12.4, clip.playhead, 1e-9);
    const frame = try driver.frame(&clip, Clip.declare, &.{});
    const node = try nodeOf(frame, track_id);
    try testing.expectEqual(zui.SemanticRole.slider, node.role);
    try testing.expectApproxEqAbs(12.4, node.value.range.value, 1e-9);
    try testing.expectEqual(120, node.value.range.max);
}

test "a timeline draws its playhead and handle in the accent, its ranges, its markers and the times under its major ticks" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var clip: Clip = .{ .playhead = 30 };
    _ = try driver.frame(&clip, Clip.declare, &.{});
    const frame = try driver.frame(&clip, Clip.declare, &.{});
    const track = frame.rectOf(track_id).?;
    const quarter = track.x + track.width / 4;
    try testing.expect(paintedAt(frame, .{ quarter, track.y + track.height / 2 }, skinColor(.timeline_playhead)));
    try testing.expect(paintedAt(frame, .{ quarter, track.y - 2 }, skinColor(.timeline_playhead_handle)));
    const range = widgets.skin.zuiStyle(.timeline_range, .idle, &.{});
    try testing.expectEqual(range.background.?, rectangleColorAt(frame, .{ .x = track.x + track.width / 3, .y = track.y, .width = track.width / 6, .height = track.height }).?);
    try testing.expect(paintedAt(frame, .{ track.x + track.width * 0.75, track.y + track.height / 2 }, skinColor(.timeline_marker)));
    for ([_][]const u8{ "0:30", "1:00", "1:30" }, [_]f32{ 0.25, 0.5, 0.75 }) |time, share| {
        const bounds = textCommand(frame, time).?.bounds;
        try testing.expectApproxEqAbs(track.x + track.width * share, bounds.x + bounds.width / 2, 1);
    }
    try testing.expectApproxEqAbs(track.x, textCommand(frame, "0:00").?.bounds.x, 1);
    const last = textCommand(frame, "2:00").?.bounds;
    try testing.expectApproxEqAbs(track.x + track.width, last.x + last.width, 1);
}

const graph_id: zui.Id = .of("shader");

fn graphNodeId(index: usize) zui.Id {
    return graph_id.indexedChild("node", index);
}

const workshop_nodes = [_]zui_widgets_views.GraphNode{
    .{ .title = "Texture", .top_left = .{ 40, 40 }, .outputs = &.{"Color"} },
    .{ .title = "Mix", .top_left = .{ 280, 60 }, .inputs = &.{ "A", "B" }, .outputs = &.{"Out"} },
    .{ .title = "Output", .top_left = .{ 480, 40 }, .inputs = &.{"Color"}, .width = 100 },
};

const workshop_edges = [_]zui_widgets_views.GraphEdge{
    .{ .from = .{ .node = 0, .port = 0 }, .to = .{ .node = 1, .port = 0 } },
    .{ .from = .{ .node = 1, .port = 0 }, .to = .{ .node = 2, .port = 0 } },
    .{ .from = .{ .node = 1, .port = 3 }, .to = .{ .node = 7, .port = 0 } },
};

const Workshop = struct {
    nodes: [workshop_nodes.len]zui_widgets_views.GraphNode = workshop_nodes,
    view: zui_widgets_views.GraphView = .{},
    selection_changes: u32 = 0,

    fn declare(workshop: *Workshop, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(800), .height = .fixed(600) } } });
        const result = views.nodeGraph(ui, graph_id, .{ .nodes = &workshop.nodes, .edges = &workshop_edges }, &workshop.view, .{ .label = "Shader", .width = .fixed(640), .height = .fixed(400) });
        if (result.selection_changed) workshop.selection_changes += 1;
        ui.close();
    }
};

fn workshopFrame(fixture: *Fixture, workshop: *Workshop) !*const Ui.Frame {
    _ = try fixture.driver.frame(workshop, Workshop.declare, &.{});
    return fixture.driver.frame(workshop, Workshop.declare, &.{});
}

test "a graph's nodes stand at the view's pan plus their position times its zoom" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var workshop: Workshop = .{ .view = .{ .pan = .{ 10, 20 } } };
    var frame = try workshopFrame(&fixture, &workshop);
    const canvas = frame.rectOf(graph_id).?;
    var texture = frame.rectOf(graphNodeId(0)).?;
    try testing.expectEqual(canvas.x + 50, texture.x);
    try testing.expectEqual(canvas.y + 60, texture.y);
    try testing.expectEqual(160, texture.width);
    try testing.expectEqual(zui.SemanticRole.button, (try nodeOf(frame, graphNodeId(0))).role);
    try testing.expectEqual(.{ 640, 400 }, workshop.view.canvas_size);

    workshop.view.zoom = 2;
    frame = try workshopFrame(&fixture, &workshop);
    texture = frame.rectOf(graphNodeId(0)).?;
    try testing.expectEqual(canvas.x + 90, texture.x);
    try testing.expectEqual(320, texture.width);
}

test "a graph's edges run in segments from the outer rim of an output's port to an input's, and one naming a missing port is left out" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var workshop: Workshop = .{};
    const frame = try workshopFrame(&fixture, &workshop);
    const canvas = frame.rectOf(graph_id).?;
    const edge = widgets.skin.zuiStyle(.node_graph_edge, .idle, &.{});
    const port = widgets.skin.zuiStyle(.node_graph_port, .idle, &.{});
    const drawn = extentOf(frame, edge.background.?, port.size[0]).?;
    const port_radius = port.size[0] / 2;
    try testing.expectApproxEqAbs(canvas.x + 200 + port_radius - edge.size[0] / 2, drawn.x, 0.5);
    try testing.expectApproxEqAbs(canvas.x + 480 - port_radius + edge.size[0] / 2, drawn.x + drawn.width, 0.5);
    const texture = frame.rectOf(graphNodeId(0)).?;
    try testing.expect(drawn.x > texture.x + texture.width);
    try testing.expect(paintedAt(frame, .{ texture.x + texture.width, texture.y + texture.height * 0.6 }, port.background.?));
}

const LabeledPort = struct { label: []const u8, row: usize, side: zui_widgets_views.PortSide };
const mix_ports = [_]LabeledPort{
    .{ .label = "A", .row = 0, .side = .input },
    .{ .label = "B", .row = 1, .side = .input },
    .{ .label = "Out", .row = 0, .side = .output },
};

const PortFinder = struct {
    workshop: Workshop,
    mix_centers: [mix_ports.len][2]f32 = undefined,

    fn declare(finder: *PortFinder, ui: *Ui) void {
        finder.workshop.declare(ui);
        for (&finder.mix_centers, mix_ports) |*center, port| center.* = views.portOnCanvas(ui, &finder.workshop.view, finder.workshop.nodes[1], port.row, port.side);
    }
};

test "among a terminal's cells each port is in its label's row, wherever its node lands and at every zoom" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const cell: [2]f32 = .{ 8, 16 };
    fixture.driver.scale = .{ 1 / cell[0], 1 / cell[1] };
    const port_color = skinColor(.node_graph_port);
    for ([_]f32{ 0.8, 1, 1.06, 1.25, 2 }) |zoom| for (0..8) |offset| {
        const pan_y = @as(f32, @floatFromInt(offset)) * cell[1] / 8;
        var finder: PortFinder = .{ .workshop = .{ .view = .{ .pan = .{ -200 * zoom, pan_y }, .zoom = zoom } } };
        _ = try fixture.driver.frame(&finder, PortFinder.declare, &.{});
        const frame = try fixture.driver.frame(&finder, PortFinder.declare, &.{});
        const canvas = frame.rectOf(graph_id).?;
        for (mix_ports, finder.mix_centers) |port, port_center| {
            const label = textCommand(frame, port.label).?.bounds;
            try testing.expectEqual(label.y + cell[1] / 2, canvas.y + port_center[1]);
            try testing.expect(paintedAt(frame, .{ canvas.x + port_center[0], label.y + cell[1] / 2 }, port_color));
        }
    };
}

test "dragging a node moves it, and dragging the canvas pans the view" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var workshop: Workshop = .{};
    var frame = try workshopFrame(&fixture, &workshop);
    const texture = frame.rectOf(graphNodeId(0)).?;
    _ = try driver.drag(&workshop, Workshop.declare, graphNodeId(0), .{ 0.5, 0.5 }, .{ 0.5 + 50 / texture.width, 0.5 + 30 / texture.height });
    try testing.expectApproxEqAbs(90, workshop.nodes[0].top_left[0], 0.01);
    try testing.expectApproxEqAbs(70, workshop.nodes[0].top_left[1], 0.01);
    frame = try driver.frame(&workshop, Workshop.declare, &.{});
    const canvas = frame.rectOf(graph_id).?;
    _ = try driver.drag(&workshop, Workshop.declare, graph_id, .{ 0.05, 0.95 }, .{ 0.05 + 30 / canvas.width, 0.95 - 20 / canvas.height });
    try testing.expectApproxEqAbs(30, workshop.view.pan[0], 0.01);
    try testing.expectApproxEqAbs(-20, workshop.view.pan[1], 0.01);
    try testing.expectApproxEqAbs(90, workshop.nodes[0].top_left[0], 0.01);
}

const StillUi = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .gestures = false } });
const still_tokens = still: {
    @setEvalBranchQuota(10_000_000);
    var resolved: zui.design.Tokens(StillUi, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &resolved);
    break :still resolved;
};
const still_views = zui_widgets_views.of(zui_widgets.Widgets(StillUi, zui_widgets.DesignSkin(StillUi)){ .skin = .{ .tokens = &still_tokens } });

const StillWorkshop = struct {
    nodes: [workshop_nodes.len]zui_widgets_views.GraphNode = workshop_nodes,
    view: zui_widgets_views.GraphView = .{},

    fn declare(workshop: *StillWorkshop, ui: *StillUi) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(800), .height = .fixed(600) } } });
        _ = still_views.nodeGraph(ui, graph_id, .{ .nodes = &workshop.nodes, .edges = &workshop_edges }, &workshop.view, .{ .width = .fixed(640), .height = .fixed(400) });
        ui.close();
    }
};

test "in a context without gestures the pointer still drags a node and pans the canvas" {
    var text: Text = .{};
    var ui: StillUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var driver: zui_testing.Driver(StillUi) = .{ .ui = &ui };
    var workshop: StillWorkshop = .{};
    _ = try driver.frame(&workshop, StillWorkshop.declare, &.{});
    _ = try driver.frame(&workshop, StillWorkshop.declare, &.{});
    const texture = ui.rectOf(graphNodeId(0)).?;
    _ = try driver.drag(&workshop, StillWorkshop.declare, graphNodeId(0), .{ 0.5, 0.5 }, .{ 0.5 + 50 / texture.width, 0.5 });
    try testing.expectApproxEqAbs(90, workshop.nodes[0].top_left[0], 0.01);
    _ = try driver.frame(&workshop, StillWorkshop.declare, &.{});
    const canvas = ui.rectOf(graph_id).?;
    _ = try driver.drag(&workshop, StillWorkshop.declare, graph_id, .{ 0.05, 0.95 }, .{ 0.05 + 30 / canvas.width, 0.95 });
    try testing.expectApproxEqAbs(30, workshop.view.pan[0], 0.01);
    try testing.expectApproxEqAbs(90, workshop.nodes[0].top_left[0], 0.01);
}

test "a click selects a node, whose edges turn the accent, and a click on the canvas clears it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var workshop: Workshop = .{};
    var frame = try workshopFrame(&fixture, &workshop);
    try testing.expectEqual(0, rectanglesOf(frame, skinColor(.node_graph_edge_selected)));
    _ = try driver.click(&workshop, Workshop.declare, graphNodeId(2));
    try testing.expectEqual(2, workshop.view.selected);
    try testing.expectEqual(1, workshop.selection_changes);
    frame = try driver.frame(&workshop, Workshop.declare, &.{});
    try testing.expect(rectanglesOf(frame, skinColor(.node_graph_edge_selected)) > 0);
    try testing.expect((try nodeOf(frame, graphNodeId(2))).state.selected);
    const output = frame.rectOf(graphNodeId(2)).?;
    try testing.expect(paintedAt(frame, .{ output.x + output.width / 2, output.y + output.height / 2 }, widgets.skin.zuiStyle(.node_graph_node_selected, .hovered, &.{}).background.?));
    _ = try driver.clickAt(&workshop, Workshop.declare, graph_id, .{ 0.05, 0.95 });
    try testing.expectEqual(null, workshop.view.selected);
    try testing.expectEqual(2, workshop.selection_changes);
}

test "the arrows pan a focused canvas, + and - zoom about its middle and 0 resets it; a focused node moves a step of the grid and Enter selects it" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var workshop: Workshop = .{};
    _ = try workshopFrame(&fixture, &workshop);
    _ = try driver.focus(&workshop, Workshop.declare, graph_id);
    _ = try driver.pressKeys(&workshop, Workshop.declare, &.{ .right, .down });
    try testing.expectEqual(.{ -48, -48 }, workshop.view.pan);
    _ = try driver.pressKeys(&workshop, Workshop.declare, &.{.equals});
    try testing.expectEqual(1.25, workshop.view.zoom);
    try testing.expectApproxEqAbs(320 - (320 + 48) * 1.25, workshop.view.pan[0], 0.01);
    _ = try driver.pressKeys(&workshop, Workshop.declare, &.{.minus});
    try testing.expectApproxEqAbs(1, workshop.view.zoom, 1e-6);
    _ = try driver.pressKeys(&workshop, Workshop.declare, &.{.digit_0});
    try testing.expectEqual(1, workshop.view.zoom);
    try testing.expectEqual(.{ 0, 0 }, workshop.view.pan);

    _ = try driver.focus(&workshop, Workshop.declare, graphNodeId(1));
    _ = try driver.pressKeys(&workshop, Workshop.declare, &.{ .right, .up });
    try testing.expectEqual(.{ 304, 36 }, workshop.nodes[1].top_left);
    _ = try driver.pressKeys(&workshop, Workshop.declare, &.{.numpad_enter});
    try testing.expectEqual(1, workshop.view.selected);
}

test "a graph view's visible part follows its pan and zoom, and showing a part pans to it" {
    var view: zui_widgets_views.GraphView = .{ .pan = .{ -100, -50 }, .zoom = 2, .canvas_size = .{ 400, 300 } };
    try testing.expectEqual(zui.Rect{ .x = 50, .y = 25, .width = 200, .height = 150 }, view.visible());
    view.show(.{ .x = 10, .y = 20, .width = 200, .height = 150 });
    try testing.expectEqual(.{ -20, -40 }, view.pan);
    view.fit(.{ .width = 800, .height = 300 });
    try testing.expectEqual(0.5, view.zoom);
    try testing.expectEqual(.{ 0, 75 }, view.pan);
    view.zoomAbout(100, .{ 0, 0 });
    try testing.expectEqual(zui_widgets_views.GraphView.greatest_zoom, view.zoom);
}

const minimap_id: zui.Id = .of("overview");

const atlas_blocks = [_]zui.Rect{
    .{ .x = 100, .y = 100, .width = 400, .height = 300 },
    .{ .x = 900, .y = 500, .width = 500, .height = 400 },
};

const Atlas = struct {
    view: zui.Rect = .{ .x = 0, .y = 0, .width = 300, .height = 200 },
    moves: u32 = 0,

    fn declare(atlas: *Atlas, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400), .height = .fixed(300) }, .padding = .all(20) } });
        if (views.minimap(ui, minimap_id, .{ .size = .{ 1600, 1000 }, .items = &atlas_blocks }, &atlas.view, .{})) atlas.moves += 1;
        ui.close();
    }
};

test "a minimap draws the content and its viewport over it at one scale" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var atlas: Atlas = .{ .view = .{ .x = 200, .y = 100, .width = 300, .height = 200 } };
    _ = try fixture.driver.frame(&atlas, Atlas.declare, &.{});
    const frame = try fixture.driver.frame(&atlas, Atlas.declare, &.{});
    const map = frame.rectOf(minimap_id).?;
    try testing.expectEqual(160, map.width);
    try testing.expectEqual(100, map.height);
    try testing.expectEqual(skinColor(.minimap_viewport), rectangleColorAt(frame, .{ .x = map.x + 20, .y = map.y + 10, .width = 30, .height = 20 }).?);
    try testing.expectEqual(skinColor(.minimap_item), rectangleColorAt(frame, .{ .x = map.x + 90, .y = map.y + 50, .width = 50, .height = 40 }).?);
    const node = try nodeOf(frame, minimap_id);
    try testing.expectEqualStrings("showing 13% to 31% across, 10% to 30% down", node.value.text);
}

test "a press beside a minimap's viewport centers it there, and a drag of the viewport moves it, kept inside the content" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atlas: Atlas = .{};
    _ = try driver.frame(&atlas, Atlas.declare, &.{});
    _ = try driver.clickAt(&atlas, Atlas.declare, minimap_id, .{ 0.5, 0.5 });
    try testing.expectEqual(zui.Rect{ .x = 650, .y = 400, .width = 300, .height = 200 }, atlas.view);
    _ = try driver.drag(&atlas, Atlas.declare, minimap_id, .{ 0.45, 0.45 }, .{ 0.55, 0.45 });
    try testing.expectApproxEqAbs(810, atlas.view.x, 0.01);
    try testing.expectApproxEqAbs(400, atlas.view.y, 0.01);
    _ = try driver.drag(&atlas, Atlas.declare, minimap_id, .{ 0.55, 0.45 }, .{ 2, 2 });
    try testing.expectEqual(zui.Rect{ .x = 1300, .y = 800, .width = 300, .height = 200 }, atlas.view);
}

test "the arrows move a focused minimap's viewport a tenth of the content, Home to its start, and an adjust action moves it up" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var atlas: Atlas = .{};
    _ = try driver.frame(&atlas, Atlas.declare, &.{});
    _ = try driver.focus(&atlas, Atlas.declare, minimap_id);
    _ = try driver.pressKeys(&atlas, Atlas.declare, &.{ .right, .down, .down });
    try testing.expectEqual(160, atlas.view.x);
    try testing.expectEqual(200, atlas.view.y);
    _ = try driver.pressKeys(&atlas, Atlas.declare, &.{.left});
    try testing.expectEqual(0, atlas.view.x);
    _ = try driver.pressKeys(&atlas, Atlas.declare, &.{.left});
    try testing.expectEqual(0, atlas.view.x);
    _ = try driver.action(&atlas, Atlas.declare, minimap_id, .{ .adjust = 1 });
    try testing.expectEqual(100, atlas.view.y);
    _ = try driver.pressKeys(&atlas, Atlas.declare, &.{.home});
    try testing.expectEqual(0, atlas.view.y);
}

const Recorded = struct {
    var asked: std.EnumArray(zui_widgets.Part, bool) = .initFill(false);

    pub fn zuiStyle(_: *const Recorded, part: zui_widgets.Part, _: zui.WidgetState, _: *const zui.Environment) zui_widgets.Style(Ui) {
        asked.set(part, true);
        return .{ .size = .{ 12, 24 } };
    }
};

test "every part the views draw reaches the skin" {
    const RecordedWidgets = zui_widgets.Widgets(Ui, Recorded);
    inline for (zui_widgets_views.previews.all) |Component| {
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
            _ = try fixture.driver.pressKeys(&app, Shown.declare, &.{ .tab, .right });
            _ = try fixture.driver.frame(&app, Shown.declare, &.{});
        }
    }
    for (zui_widgets.views_parts) |part| {
        if (!Recorded.asked.get(part)) {
            std.debug.print("never asked for {t}\n", .{part});
            return error.PartNeverStyled;
        }
    }
}

const page_room = 16;

fn auditGlance(comptime Component: type, permutation: zui_design.Permutation, preview: anytype) !void {
    try auditGlanceWithPointer(Component, permutation, preview, .away);
}

const Pointer = union(enum) { away, hovering: zui.Id, clicked: zui.Id };

fn auditGlanceWithPointer(comptime Component: type, permutation: zui_design.Permutation, preview: anytype, pointer: Pointer) !void {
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
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.driver.frame(&shown, Shown.declare, &events);
    _ = try fixture.driver.frame(&shown, Shown.declare, &.{});
    switch (pointer) {
        .away => {},
        .hovering => |element_id| _ = try fixture.driver.hover(&shown, Shown.declare, element_id),
        .clicked => |element_id| _ = try fixture.driver.click(&shown, Shown.declare, element_id),
    }
    const frame = try fixture.driver.pressKeys(&shown, Shown.declare, &.{.tab});
    const options: zui_design.AuditOptions = .fromTokens(&resolved, permutation.axes.contrast);
    var room: [page_room]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    for (findings.slice()) |finding| std.debug.print("{s} {d} {any}: element {?d} {any}\n", .{ @typeName(Component), permutation.preview, permutation.axes, finding.element, finding.measured });
    try testing.expectEqual(0, findings.slice().len + findings.dropped);
}

test "every view's glance permutations audit clean" {
    inline for (zui_widgets_views.previews.all) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            try auditGlance(Component, permutation, Glance.preview(permutation));
        }
    }
}

test "every view audits clean in every scheme and density" {
    inline for (zui_widgets_views.previews.all) |Component| {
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

test "a node graph audits clean with its selected node hovered, another hovered, and an unselected one clicked and tabbed past, in every scheme and density" {
    const NodeGraph = zui_widgets_views.previews.NodeGraph;
    const preview_graph_id: zui.Id = .of("preview.node_graph");
    const selected_node_index = 1;
    const unselected_node_index = 0;
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        for (std.enums.values(zui.design.Density)) |density| {
            const permutation: zui_design.Permutation = .{
                .axes = .{ .theme = if (scheme == .light or scheme == .light_high_contrast) .light else .dark, .contrast = scheme.environmentContrast(), .spacing = density },
                .preview = 0,
            };
            const pointers = [_]Pointer{
                .{ .hovering = preview_graph_id.indexedChild("node", selected_node_index) },
                .{ .hovering = preview_graph_id.indexedChild("node", unselected_node_index) },
                .{ .clicked = preview_graph_id.indexedChild("node", unselected_node_index) },
            };
            for (pointers) |pointer| try auditGlanceWithPointer(NodeGraph, permutation, NodeGraph.Content{ .selected = true }, pointer);
        }
    }
}

fn visibleLines(frame: *const Ui.Frame, lines: usize) struct { first: usize, last: usize } {
    const body = frame.rectOf(log_body_id).?;
    var first: usize = lines;
    var last: usize = 0;
    for (0..lines) |index| {
        const line = frame.rectOf(lineId(index)) orelse continue;
        if (line.y + line.height <= body.y + 0.5 or line.y >= body.y + body.height - 0.5) continue;
        first = @min(first, index);
        last = @max(last, index);
    }
    return .{ .first = first, .last = last };
}

test "Page Down in a code view 400 high scrolls by its height less a line" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var console: Console = .{ .log = .{ .lines = 200 } };
    _ = try driver.frame(&console, Console.declare, &.{});
    _ = try driver.focus(&console, Console.declare, log_body_id);
    const expected = [_]struct { first: usize, last: usize, offset: f32 }{
        .{ .first = 14, .last = 30, .offset = 352 },
        .{ .first = 29, .last = 44, .offset = 704 },
        .{ .first = 44, .last = 59, .offset = 1056 },
    };
    for (expected) |page| {
        _ = try driver.pressKeys(&console, Console.declare, &.{.page_down});
        const frame = try driver.frame(&console, Console.declare, &.{});
        const visible = visibleLines(frame, 200);
        try testing.expectEqual(page.first, visible.first);
        try testing.expectEqual(page.last, visible.last);
        try testing.expectApproxEqAbs(page.offset, fixture.ui.scrollOffset(log_body_id)[1], 0.5);
    }
}

test "a focused code view draws the focus ring alike a button and a table row, in the focus color and the ring width" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var console: Console = .{ .log = .{ .lines = 40 } };
    _ = try driver.frame(&console, Console.declare, &.{});
    var frame = try driver.tabTo(&console, Console.declare, log_body_id);
    const view = frame.rectOf(log_id).?;
    var rings: usize = 0;
    for (frame.commands()) |command| {
        if (command.id != log_id.hash or command.payload != .border) continue;
        rings += 1;
        try testing.expectEqual(tokens.colors.get(.focused).get(.focus), command.payload.border.color);
        try testing.expectEqual(zui.Edges.all(tokens.focus_ring_width), command.payload.border.widths);
        try testing.expectApproxEqAbs(view.x - 4, command.bounds.x, 0.5);
        try testing.expectApproxEqAbs(view.y - 4, command.bounds.y, 0.5);
        try testing.expectApproxEqAbs(view.width + 8, command.bounds.width, 0.5);
        try testing.expectApproxEqAbs(view.height + 8, command.bounds.height, 0.5);
    }
    try testing.expectEqual(1, rings);

    _ = try driver.click(&console, Console.declare, lineId(2));
    frame = try driver.focus(&console, Console.declare, log_body_id);
    for (frame.commands()) |command| {
        if (command.id == log_id.hash and command.payload == .border) try testing.expect(!command.payload.border.color.eql(tokens.colors.get(.focused).get(.focus)));
    }
}

test "a chart's tooltip is in its first frame where it stays, whole in the window, over every point at each edge of it" {
    const Edged = struct {
        views: @TypeOf(views),
        at: zui.Alignment2,

        fn declare(app: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = app.at } });
            _ = app.views.chart(ui, chart_id, &quarter_series, .{ .x_labels = &.{ "Q1", "Q2", "Q3", "Q4" }, .label = "Quarters", .width = .fixed(360), .height = .fixed(240) });
            ui.close();
        }
    };
    inline for ([_]f32{ 1, 2 }) |text_scale| {
        const scaled_tokens = comptime TokensIn(.{ .theme = .dark, .text_scale = text_scale });
        for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (std.enums.values(zui.Alignment)) |across| for (std.enums.values(zui.Alignment)) |down| for (0..4) |point| {
            errdefer std.debug.print("{d} {t} {t} {t} {d}\n", .{ text_scale, direction, across, down, point });
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            const driver = &fixture.driver;
            var app: Edged = .{ .views = zui_widgets_views.of(Widgets{ .skin = .{ .tokens = &scaled_tokens } }), .at = .{ .x = across, .y = down } };
            _ = try driver.frame(&app, Edged.declare, &.{.{ .environment = .{ .direction = direction } }});
            _ = try driver.frame(&app, Edged.declare, &.{});
            const tooltip = chart_id.child("tooltip");
            const band_middle = (@as(f32, @floatFromInt(point)) + 0.5) / 4;
            var frame = try hoverAt(driver, &app, Edged.declare, plot_id, .{ band_middle, 0.9 });
            if (frame.rectOf(tooltip) == null) frame = try driver.frame(&app, Edged.declare, &.{});
            const opened = frame.rectOf(tooltip) orelse return error.NotOpened;
            for (0..3) |_| try testing.expectEqual(opened, (try driver.frame(&app, Edged.declare, &.{})).rectOf(tooltip).?);
            const margin = zui_widgets.viewport_margin;
            try testing.expect(opened.x >= margin and opened.y >= margin and opened.x + opened.width <= 800 - margin and opened.y + opened.height <= 600 - margin);
            const plot = frame.rectOf(plot_id).?;
            const center = plot.x + plot.width * band_middle;
            const is_moved = opened.x == margin or opened.x + opened.width == 800 - margin;
            if (!is_moved) try testing.expectApproxEqAbs(center, opened.x + opened.width / 2, 1);
        };
    }
}
