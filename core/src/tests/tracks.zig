const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;
const expectRect = support.expectRect;

const track: zui.Id = .of("track");

fn openMember(ui: *Ui, id: zui.Id, width: zui.Sizing, share: zui.TrackWidth) void {
    ui.open(.{ .id = id, .layout = .{ .sizing = .{ .width = width } } });
    ui.shareWidth(track, share);
}

fn member(ui: *Ui, id: zui.Id, width: zui.Sizing, share: zui.TrackWidth, content_width: f32) void {
    openMember(ui, id, width, share);
    ui.box(.{ .layout = support.fixedLayout(content_width, 10) });
    ui.close();
}

fn expectWidth(frame: *const Ui.Frame, id: zui.Id, width: f32) !void {
    try testing.expectEqual(width, (frame.rectOf(id) orelse return error.ElementNotFound).width);
}

fn openColumn(ui: *Ui, width: f32) void {
    ui.open(.{ .layout = support.fixedColumn(width, 300) });
}

test "members of a track in different rows are as wide as the widest in their first frame" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    openColumn(ui, 400);
    for ([_]f32{ 30, 90, 50 }, 0..) |width, index| {
        ui.open(.{ .id = .indexed("row", index), .layout = .{ .child_gap = 5 } });
        member(ui, .indexed("label", index), .fit, .shared, width);
        ui.box(.{ .id = .indexed("field", index), .layout = support.fixedLayout(20, 10) });
        ui.close();
    }
    ui.close();

    const frame = try harness.end();
    for (0..3) |index| {
        const top: f32 = @floatFromInt(10 * index);
        try expectRect(frame, .indexed("row", index), 0, top, 115, 10);
        try expectRect(frame, .indexed("label", index), 0, top, 90, 10);
        try expectRect(frame, .indexed("field", index), 95, top, 20, 10);
    }
}

test "a member with its own width keeps it, counted by the track or not" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    for ([_]zui.TrackWidth{ .shared, .own, .own_uncounted }) |share| {
        const track_width: f32 = if (share == .own_uncounted) 40 else 120;
        const ui = harness.begin();
        openColumn(ui, 400);
        member(ui, .of("small"), .fit, .shared, 40);
        member(ui, .of("fixed"), .fixed(120), share, 10);
        ui.close();
        const frame = try harness.end();
        try expectWidth(frame, .of("small"), track_width);
        try expectWidth(frame, .of("fixed"), 120);
    }

    const ui = harness.begin();
    openColumn(ui, 400);
    member(ui, .of("widest"), .fit, .shared, 80);
    member(ui, .of("fitted"), .fit, .own, 30);
    member(ui, .of("growing"), .grow, .shared, 20);
    member(ui, .of("percent"), .percent(0.5), .shared, 20);
    ui.close();
    const frame = try harness.end();
    try expectWidth(frame, .of("widest"), 80);
    try expectWidth(frame, .of("fitted"), 30);
    try expectWidth(frame, .of("growing"), 400);
    try expectWidth(frame, .of("percent"), 200);
}

test "a member stays within its own min and max, and the track counts it so" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    openColumn(ui, 400);
    member(ui, .of("small"), .fit, .shared, 20);
    member(ui, .of("capped"), .fitBetween(0, 60), .shared, 20);
    member(ui, .of("overfull"), .fitBetween(0, 70), .shared, 200);
    member(ui, .of("preferring"), .fitPreferring(100), .shared, 20);
    ui.close();
    const frame = try harness.end();
    try expectWidth(frame, .of("small"), 100);
    try expectWidth(frame, .of("capped"), 60);
    try expectWidth(frame, .of("overfull"), 70);
    try expectWidth(frame, .of("preferring"), 100);
}

test "a member shrinks when its own row lacks the room, and the others keep the track's width" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    openColumn(ui, 400);
    member(ui, .of("widest"), .fit, .shared, 100);
    ui.open(.{ .layout = support.fixedLayout(90, 10) });
    member(ui, .of("squeezed"), .fit, .shared, 30);
    ui.box(.{ .layout = support.fixedLayout(40, 10) });
    ui.close();
    ui.close();
    const frame = try harness.end();
    try expectWidth(frame, .of("widest"), 100);
    try expectWidth(frame, .of("squeezed"), 50);
}

test "a track inside another's member is resolved first, wherever its members are" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const inner: zui.Id = .of("inner");
    const ui = harness.begin();
    openColumn(ui, 400);
    ui.open(.{ .id = .of("outer"), .layout = .{ .padding = .all(5) } });
    ui.shareWidth(track, .shared);
    ui.open(.{ .id = .of("inside") });
    ui.shareWidth(inner, .shared);
    ui.box(.{ .layout = support.fixedLayout(10, 10) });
    ui.close();
    ui.close();
    member(ui, .of("sibling"), .fit, .shared, 30);
    ui.open(.{ .id = .of("elsewhere") });
    ui.shareWidth(inner, .shared);
    ui.box(.{ .layout = support.fixedLayout(80, 10) });
    ui.close();
    ui.close();
    const frame = try harness.end();
    try expectWidth(frame, .of("inside"), 80);
    try expectWidth(frame, .of("elsewhere"), 80);
    try expectWidth(frame, .of("outer"), 90);
    try expectWidth(frame, .of("sibling"), 90);
}

test "a member inside another of its track keeps its own width" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    openColumn(ui, 400);
    ui.open(.{ .id = .of("outer"), .layout = .{ .padding = .all(5) } });
    ui.shareWidth(track, .shared);
    member(ui, .of("inside"), .fit, .shared, 20);
    ui.close();
    member(ui, .of("widest"), .fit, .shared, 60);
    ui.close();
    const frame = try harness.end();
    try expectWidth(frame, .of("inside"), 20);
    try expectWidth(frame, .of("outer"), 60);
    try expectWidth(frame, .of("widest"), 60);
}

test "tracks inside each other's members are given a width once, and the frame stays sound" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const tracks = [_]zui.Id{ .of("one"), .of("two") };
    const ui = harness.begin();
    openColumn(ui, 400);
    for (0..2) |outer| {
        ui.open(.{ .id = .indexed("outer", outer), .layout = .{ .padding = .all(5) } });
        ui.shareWidth(tracks[outer], .shared);
        ui.open(.{ .id = .indexed("inner", outer) });
        ui.shareWidth(tracks[1 - outer], .shared);
        ui.box(.{ .layout = support.fixedLayout(20, 10) });
        ui.close();
        ui.close();
    }
    ui.close();
    const frame = try harness.end();
    for (0..2) |index| {
        try expectWidth(frame, .indexed("inner", index), 30);
        try expectWidth(frame, .indexed("outer", index), 40);
    }
}

test "a wrapping row breaks its lines at the track's width, and a floating member shares it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .id = .of("row"), .layout = .{ .sizing = .{ .width = .fixed(170) } } });
    ui.wrapChildren();
    member(ui, .of("first"), .fit, .shared, 40);
    member(ui, .of("second"), .fit, .shared, 40);
    member(ui, .of("third"), .fit, .shared, 40);
    ui.open(.{ .id = .of("floating"), .floating = .{} });
    ui.shareWidth(track, .shared);
    ui.box(.{ .layout = support.fixedLayout(80, 10) });
    ui.close();
    ui.close();
    const frame = try harness.end();
    try expectRect(frame, .of("first"), 0, 0, 80, 10);
    try expectRect(frame, .of("second"), 80, 0, 80, 10);
    try expectRect(frame, .of("third"), 0, 10, 80, 10);
    try expectWidth(frame, .of("floating"), 80);
}

test "a mirrored column's members share their width from the right" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    var column = support.fixedColumn(400, 300);
    column.mirrored = .yes;
    ui.open(.{ .layout = column });
    member(ui, .of("small"), .fit, .shared, 30);
    member(ui, .of("widest"), .fit, .shared, 90);
    ui.close();
    const frame = try harness.end();
    try expectRect(frame, .of("small"), 310, 0, 90, 10);
    try expectRect(frame, .of("widest"), 310, 10, 90, 10);
}

test "an element keeps the first track it joins, even after its children" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    openColumn(ui, 400);
    ui.open(.{ .id = .of("late"), .layout = .{ .direction = .top_to_bottom } });
    ui.open(.{ .id = .of("child") });
    ui.shareWidth(.of("another"), .shared);
    ui.box(.{ .layout = support.fixedLayout(20, 10) });
    ui.close();
    ui.shareWidth(track, .shared);
    ui.shareWidth(.of("another"), .shared);
    ui.close();
    member(ui, .of("widest"), .fit, .shared, 70);
    ui.close();
    const frame = try harness.end();
    try expectWidth(frame, .of("child"), 20);
    try expectWidth(frame, .of("late"), 70);
}

test "a track shares nothing with the frame before" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    for ([_]f32{ 90, 40 }) |widest| {
        const ui = harness.begin();
        openColumn(ui, 400);
        member(ui, .of("small"), .fit, .shared, 10);
        member(ui, .of("widest"), .fit, .shared, widest);
        ui.close();
        try expectWidth(try harness.end(), .of("small"), widest);
    }
}

test "members past max_elements are dropped and reported, and those that fit share their width" {
    const SmallUi = zui.Context(.{ .limits = .{ .max_elements = 6 }, .features = .{ .safety_sweeps = true } });
    var ui = try SmallUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    ui.beginFrame(&support.record(.zero, &.{}));
    ui.open(.{ .layout = support.fixedColumn(400, 300) });
    for ([_]f32{ 20, 50, 200 }, 0..) |width, index| {
        ui.open(.{ .id = .indexed("member", index) });
        ui.shareWidth(track, .shared);
        ui.box(.{ .layout = support.fixedLayout(width, 10) });
        ui.close();
    }
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectError(error.CapacityExceeded, frame.diagnostics.check());
    try testing.expect(frame.diagnostics.exceeded.contains(.max_elements));
    try testing.expectEqual(zui.Id.indexed("member", 2).hash, frame.diagnostics.first_dropped_id);
    try testing.expectEqual(50, frame.rectOf(.indexed("member", 0)).?.width);
    try testing.expectEqual(50, frame.rectOf(.indexed("member", 1)).?.width);
}
