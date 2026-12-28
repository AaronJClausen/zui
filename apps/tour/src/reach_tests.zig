const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;

const kit = tests.KitFor(tests.renderers[0]);
const Frame = kit.Ui.Frame;
const Index = kit.Ui.Index;

const widths = [_]f32{ 480, 640, 800 };
const heights = [_]f32{ 700, 620 };
const tolerance = 0.51;
/// How wide a bar draws in use, its margins included.
const thumb_room = 12;
const most_printed = 40;

const Span = struct {
    start: f32,
    length: f32,

    fn end(span: Span) f32 {
        return span.start + span.length;
    }

    fn holds(span: Span, inner: Span) bool {
        return inner.start >= span.start - tolerance and inner.end() <= span.end() + tolerance;
    }

    /// Where `inner` stands once `span` has scrolled to it.
    fn scrolledTo(span: Span, inner: Span) Span {
        const length = @min(inner.length, span.length);
        return .{ .start = std.math.clamp(inner.start, span.start, span.end() - length), .length = length };
    }
};

fn spanOf(frame: *const Frame, element: Index, axis: zui.Axis) Span {
    const along = @intFromEnum(axis);
    return .{ .start = frame.position[element][along], .length = frame.size[element][along] };
}

fn clipsAlong(flags: anytype, axis: zui.Axis) bool {
    return if (axis == .x) flags.clip_x else flags.clip_y;
}

/// What cuts `element` off for good along `axis`, or null where scrolling
/// brings it into sight.
fn cutOffBy(ui: *kit.Ui, frame: *const Frame, element: Index, axis: zui.Axis) ?Index {
    const along = @intFromEnum(axis);
    var shown = spanOf(frame, element, axis);
    var child = element;
    var escapes_clips = false;
    while (child != kit.Ui.root_index) {
        const view = frame.inspect(child);
        var parent = view.parent.?;
        if (view.floating) |floating| {
            if (floating.clip == .none) escapes_clips = true;
            switch (floating.attach_to) {
                .parent => {},
                .root => break,
                .element => |target| parent = frame.lookup(target.hash).?,
            }
        }
        defer child = parent;
        const flags = frame.flags[parent];
        const window = spanOf(frame, parent, axis);
        if (flags.scrolls(axis)) {
            const offset = ui.scrollOffset(.{ .hash = frame.element_id[parent] })[along];
            const content: Span = .{ .start = window.start - offset, .length = @max(frame.content_size[parent][along], window.length) };
            if (!content.holds(shown)) return parent;
            shown = window.scrolledTo(shown);
        } else if (!escapes_clips and clipsAlong(flags, axis) and !window.holds(shown)) return parent;
    }
    return if (spanOf(frame, kit.Ui.root_index, axis).holds(shown)) null else kit.Ui.root_index;
}

const Tour = tour.Tour(kit);

/// A screen as `open` leaves it, called once it has been shown.
const View = struct {
    screen: tour.Screen,
    name: []const u8 = "",
    open: *const fn (*Tour) void = leaveAsShown,
};

fn leaveAsShown(_: *Tour) void {}

const views = views: {
    var list: []const View = &.{};
    for (kit.offered_screens) |screen| list = list ++ [_]View{.{ .screen = screen }};
    for (@typeInfo(@FieldType(@FieldType(Tour, "screens"), "settings")).@"struct".fields) |field| {
        if (!std.mem.eql(u8, field.name, "section")) continue;
        for (@typeInfo(field.type).@"enum".fields) |section| list = list ++ [_]View{.{ .screen = .settings, .name = section.name, .open = Opens(section.name).settingsSection }};
    }
    for (.{ "voyage", "ship_link", "papers", "history" }) |tab| list = list ++ [_]View{.{ .screen = .vessels, .name = tab, .open = Opens(tab).vesselTab }};
    for (.{ "start_here", "berthing", "cargo", "weather", "systems", "for_developers" }) |section| list = list ++ [_]View{.{ .screen = .handbook, .name = section, .open = Opens(section).handbookSection }};
    break :views list ++ [_]View{
        .{ .screen = .vessels, .name = "dues", .open = openDues },
        .{ .screen = .schedule, .name = "timeline", .open = openTimeline },
        .{ .screen = .handbook, .name = "settings", .open = openHandbookSettings },
        .{ .screen = .handbook, .name = "example", .open = openHandbookExample },
        .{ .screen = .manifests, .name = "import", .open = openImport },
        .{ .screen = .manifests, .name = "container", .open = openContainer },
        .{ .screen = .harbour_map, .name = "vessel", .open = openMapVessel },
        .{ .screen = .request_berth, .name = "dangerous goods", .open = openDangerousGoods },
        .{ .screen = .dashboard, .name = "performance", .open = openPerformance },
    };
};

fn Opens(comptime name: []const u8) type {
    return struct {
        fn settingsSection(opened: *Tour) void {
            opened.screens.settings.section = @field(@TypeOf(opened.screens.settings.section), name);
        }

        fn vesselTab(opened: *Tour) void {
            const page = &opened.screens.vessels;
            const parts = @TypeOf(page.*).parts;
            page.open_key = parts.liveKey(opened.port_snapshot.vesselList()[0].serial);
            page.tab = @field(@TypeOf(page.tab), name);
        }

        fn handbookSection(opened: *Tour) void {
            opened.screens.handbook.section = @field(tour.handbook.Section, name);
        }
    };
}

fn openDues(opened: *Tour) void {
    Opens("papers").vesselTab(opened);
    opened.screens.vessels.master_preview = true;
}

fn openTimeline(opened: *Tour) void {
    opened.screens.schedule.tab = .timeline;
}

fn openHandbookSettings(opened: *Tour) void {
    opened.screens.handbook.view = .settings;
}

fn openHandbookExample(opened: *Tour) void {
    opened.screens.handbook.view = .example;
}

fn openImport(opened: *Tour) void {
    opened.screens.manifests.import_open = true;
}

fn openContainer(opened: *Tour) void {
    const page = &opened.screens.manifests;
    const shown = page.chosenScope(opened.port_snapshot).?;
    page.selected.only(@as(u64, shown.serial) << 32);
}

fn openMapVessel(opened: *Tour) void {
    opened.screens.harbour_map.showVessel(opened.port_snapshot.vesselList()[0].serial);
}

fn openDangerousGoods(opened: *Tour) void {
    opened.screens.captain_portal.form.dangerous_goods_open = true;
}

fn openPerformance(opened: *Tour) void {
    opened.performance_open = true;
}

const Screens = @FieldType(Tour, "screens");
const CargoFlow = @FieldType(Screens, "cargo_flow");
const HarbourMap = @FieldType(Screens, "harbour_map");

/// The graph and the map are panned and zoomed to what lies outside them.
fn isPannedTo(harness: *const tests.Harness(kit), frame: *const Frame, element: Index, cutter: Index) bool {
    const id = frame.element_id[cutter];
    if (id == HarbourMap.map.hash) {
        for (harness.tour.port_snapshot.vesselList()) |vessel| if (frame.element_id[element] == HarbourMap.vessel_id(vessel.serial).hash) return true;
    }
    return id == CargoFlow.parts.canvas_id.hash or id == CargoFlow.parts.graph_id.hash;
}

const Found = struct {
    view: View,
    window: [2]f32,
    count: usize = 0,

    /// A control across its whole row may run beneath the bar's strip, and
    /// nothing but its text's end beneath the thumb.
    fn lookBeneath(found: *Found, frame: *const Frame, scroller: Index, strip: Index) void {
        const across = spanOf(frame, scroller, .x);
        const covering = spanOf(frame, strip, .x);
        const is_at_end = covering.start > across.start + across.length / 2;
        for (scroller + 1..frame.subtree_end[scroller]) |inner_index| {
            const inner: Index = @intCast(inner_index);
            if (inner >= strip and inner < frame.subtree_end[strip]) continue;
            const looked_at = frame.inspect(inner);
            if (looked_at.flags.floating or scrollsSidewaysWithin(frame, scroller, inner)) continue;
            const placed = spanOf(frame, inner, .x);
            const covered = if (is_at_end) placed.end() - covering.start else covering.end() - placed.start;
            if (looked_at.content == .text) {
                const beneath_thumb = covered - covering.length + thumb_room;
                if (beneath_thumb > tolerance) found.print("TEXT '{s}' lies {d} beneath {s}'s bar", .{ textIn(frame, inner), beneath_thumb, nameOf(frame, scroller) });
            } else if (looked_at.flags.interactive or looked_at.flags.focusable) {
                const across_its_row = placed.length >= across.length - 2 * covering.length;
                if (!across_its_row and covered > tolerance) found.print("STRIP {s} '{s}', {d} wide, has {d} beneath {s}'s strip", .{ nameOf(frame, inner), textIn(frame, inner), placed.length, covered, nameOf(frame, scroller) });
            }
        }
    }

    fn print(found: *Found, comptime format: []const u8, arguments: anytype) void {
        found.count += 1;
        if (found.count <= most_printed) std.debug.print("{t} {s} in {d}x{d}: " ++ format ++ "\n", .{ found.view.screen, found.view.name, found.window[0], found.window[1] } ++ arguments);
    }
};

fn scrollsSidewaysWithin(frame: *const Frame, scroller: Index, element: Index) bool {
    var at = element;
    while (true) : (at = frame.parent[at]) {
        if (frame.flags[at].scroll_x) return true;
        if (at == scroller) return false;
    }
}

fn nameOf(frame: *const Frame, element: Index) []const u8 {
    if (@TypeOf(frame.element_name[0]) == void) return "";
    var at = element;
    while (at != 0) : (at = frame.parent[at]) {
        if (frame.element_name[at].len != 0) return frame.element_name[at];
    }
    return "root";
}

fn textIn(frame: *const Frame, element: Index) []const u8 {
    for (element..frame.subtree_end[element]) |index| switch (frame.inspect(@intCast(index)).content) {
        .text => |text| return text.bytes,
        else => {},
    };
    return "";
}

fn expectEverythingInReach(_: void, index: usize) !void {
    const view = views[index / (widths.len * heights.len)];
    const window: [2]f32 = .{ widths[index % widths.len], heights[index / widths.len % heights.len] };
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(view.screen, window));
    view.open(harness.tour);
    const frame = harness.settledFrame(view.screen, window);
    defer harness.ui.release(frame);
    var found: Found = .{ .view = view, .window = window };
    for (0..frame.elementCount()) |element_index| {
        const element: Index = @intCast(element_index);
        const looked_at = frame.inspect(element);
        if (looked_at.flags.focusable or looked_at.content == .text) for ([_]zui.Axis{ .x, .y }) |axis| {
            const cutter = cutOffBy(&harness.ui, frame, element, axis) orelse continue;
            if (isPannedTo(&harness, frame, element, cutter)) continue;
            const rect = looked_at.rect;
            const by = frame.inspect(cutter).rect;
            found.print("REACH {s} '{s}' at {d},{d} {d}x{d} cut off along {t} by {s} at {d},{d} {d}x{d}, its content {d}x{d}", .{ nameOf(frame, element), textIn(frame, element), rect.x, rect.y, rect.width, rect.height, axis, nameOf(frame, cutter), by.x, by.y, by.width, by.height, frame.content_size[cutter][0], frame.content_size[cutter][1] });
        };
        inline for (.{ zui.Axis.x, zui.Axis.y }, .{ "horizontal_track", "vertical_track" }) |axis, track_name| {
            const along = @intFromEnum(axis);
            const id: zui.Id = .{ .hash = looked_at.id };
            if (looked_at.flags.scrolls(axis)) {
                const overflow = looked_at.content_size[along] - frame.size[element][along];
                const track = frame.lookup(id.child(track_name).hash);
                if (overflow >= 0.5 and track == null and id.hash != tour.telemetry_paused_id.hash) found.print("BAR {s} scrolls {d} along {t} without a bar", .{ nameOf(frame, element), overflow, axis });
                if (axis == .y) if (track) |strip| found.lookBeneath(frame, element, strip);
            }
        }
    }
    try testing.expectEqual(0, found.count);
}

test "every control and text can be scrolled to in a narrow window, with a bar on each axis that overflows" {
    try zui_testing.expectEach(testing.io, views.len * widths.len * heights.len, {}, expectEverythingInReach);
}
