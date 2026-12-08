const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;
const expectRect = support.expectRect;

fn fixed(width: f32, height: f32) zui.Layout {
    return .{ .sizing = .{ .width = .fixed(width), .height = .fixed(height) } };
}

fn fixedColumn(width: f32, height: f32) zui.Layout {
    return .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(width), .height = .fixed(height) } };
}

test "clipping emits a clip pair and skips what is fully hidden" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = fixedColumn(100, 50), .clip = .both });
    ui.box(.{ .layout = fixed(100, 40), .decoration = .{ .background = .rgb(0x111111) } });
    ui.box(.{ .layout = fixed(100, 40), .decoration = .{ .background = .rgb(0x222222) } }); // half visible
    ui.box(.{ .layout = fixed(100, 40), .decoration = .{ .background = .rgb(0x333333) } }); // fully below the clip
    ui.close();

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\clip 0 0 100 50
        \\rect 0 0 100 40 #111111
        \\rect 0 40 100 40 #222222
        \\clip_end
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "nested clips are intersected before they are emitted" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(100) }, .padding = .{ .left = 50 } }, .clip = .both });
    ui.box(.{ .layout = fixed(100, 20), .clip = .both });
    ui.close();

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\clip 0 0 100 100
        \\clip 50 0 50 20
        \\clip_end
        \\clip_end
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "clipping one axis leaves the other to the enclosing clip" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    harness.begin().box(.{ .layout = fixed(100, 20), .clip = .horizontal });
    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings("clip 0 0 100 600\nclip_end\n", try support.snapshot(try harness.end(), &buffer));
}

const list: zui.Id = .of("list");

/// A 100×50 vertical scroll container holding five 20-high rows: content
/// 100 high, so the largest offset is 50.
fn scrollList(ui: *Ui) void {
    ui.open(.{ .id = list, .layout = fixedColumn(100, 50), .scroll = .{} });
    for (0..5) |row| ui.box(.{ .id = .indexed("row", row), .layout = fixed(100, 20), .decoration = .{ .background = .white } });
    ui.close();
}

test "a scroll offset moves the content, clamped to its extent" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    scrollList(harness.begin());
    try expectRect(try harness.end(), .indexed("row", 0), 0, 0, 100, 20);

    var ui = harness.begin();
    ui.setScrollOffset(list, .{ 0, 30 });
    scrollList(ui);
    var frame = try harness.end();
    try expectRect(frame, .indexed("row", 0), 0, -30, 100, 20);
    try expectRect(frame, .indexed("row", 2), 0, 10, 100, 20);
    try testing.expectEqual([2]f32{ 0, 30 }, harness.ui.scrollOffset(list));
    // Row 0 (-30..-10) is outside the clip and not drawn; row 1 (-10..10) is.
    try testing.expectEqual(@as(f32, -10), frame.commands()[1].bounds.y);

    ui = harness.begin();
    ui.setScrollOffset(list, .{ 0, 500 });
    scrollList(ui);
    frame = try harness.end();
    try expectRect(frame, .indexed("row", 0), 0, -50, 100, 20);
    try testing.expectEqual([2]f32{ 0, 50 }, harness.ui.scrollOffset(list));
}

test "the wheel scrolls the innermost container that can still move" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const outer: zui.Id = .of("outer");
    const inner: zui.Id = .of("inner");
    const expected = [_][2]f32{ .{ 0, 0 }, .{ 30, 0 }, .{ 50, 0 }, .{ 50, 30 } };
    for (expected, 0..) |offsets, frame_number| {
        const ui = harness.beginWith(.{ .pointer = .{ 10, 10 }, .wheel = if (frame_number == 0) .{ 0, 0 } else .{ 0, 30 } });
        try testing.expectEqual(offsets[0], ui.scrollOffset(inner)[1]);
        try testing.expectEqual(offsets[1], ui.scrollOffset(outer)[1]);
        ui.open(.{ .id = outer, .layout = fixedColumn(200, 100), .scroll = .{} });
        ui.open(.{ .id = inner, .layout = fixedColumn(200, 50), .scroll = .{} });
        for (0..5) |_| ui.box(.{ .layout = fixed(200, 20) });
        ui.close();
        ui.box(.{ .layout = fixed(200, 200) });
        ui.close();
        _ = try harness.end();
    }
}

test "the core scales a wheel's lines, pages and steps into layout units" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const wheeled_list: zui.Id = .of("wheeled list");
    const position: [2]f32 = .{ 10, 10 };
    const Turn = struct { wheel: zui.Wheel, offset: f32 };
    const turns = [_]Turn{
        .{ .wheel = .{ .position = position, .delta = .{ 0, 0 }, .at = .zero }, .offset = 0 },
        .{ .wheel = .{ .position = position, .delta = .{ 0, 3 }, .unit = .lines, .at = .zero }, .offset = 40 },
        .{ .wheel = .{ .position = position, .delta = .{ 0, 1 }, .unit = .steps, .at = .zero }, .offset = 80 },
        .{ .wheel = .{ .position = position, .delta = .{ 0, 1 }, .unit = .pages, .at = .zero }, .offset = 180 },
        .{ .wheel = .{ .position = position, .delta = .{ 0, -0.5 }, .unit = .steps, .at = .zero }, .offset = 160 },
    };
    for (turns) |turn| {
        const ui = harness.beginEvents(&.{.{ .wheel = turn.wheel }});
        try testing.expectEqual(turn.offset, ui.scrollOffset(wheeled_list)[1]);
        declareTallList(ui, wheeled_list);
        _ = try harness.end();
    }

    const ui = harness.beginEvents(&.{
        .{ .environment = .{ .wheel_scroll = .page } },
        .{ .wheel = .{ .position = position, .delta = .{ 0, 2 }, .unit = .steps, .at = .zero } },
    });
    try testing.expectEqual(@as(f32, 360), ui.scrollOffset(wheeled_list)[1]);
    declareTallList(ui, wheeled_list);
    _ = try harness.end();
}

test "a wheel's line is the system's UI font's once the host reports one" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const wheeled_list: zui.Id = .of("wheeled list");
    declareTallList(harness.begin(), wheeled_list);
    _ = try harness.end();
    const ui = harness.beginEvents(&.{
        .{ .environment = .{ .ui_font = .{ .family = "Adwaita Sans", .size = 15 } } },
        .{ .wheel = .{ .position = .{ 10, 10 }, .delta = .{ 0, 1 }, .unit = .lines, .at = .zero } },
        .{ .wheel = .{ .position = .{ 10, 10 }, .delta = .{ 0, 1 }, .unit = .steps, .at = .zero } },
    });
    try testing.expectEqual(@as(f32, 20 + 3 * 20), ui.scrollOffset(wheeled_list)[1]);
    declareTallList(ui, wheeled_list);
    _ = try harness.end();
}

fn declareTallList(ui: *support.Ui, list_id: zui.Id) void {
    ui.open(.{ .id = list_id, .layout = fixedColumn(200, 100), .scroll = .{} });
    ui.box(.{ .layout = fixed(200, 1000) });
    ui.close();
}

test "a scrolled axis does not shrink its children" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .id = .of("strip"), .layout = .{ .sizing = .{ .width = .fixed(50) } }, .scroll = .{ .horizontal = true, .vertical = false } });
    ui.text("abcdefgh ijklmnop", .{});
    ui.close();

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\clip 0 0 50 600
        \\text 0 0 136 16 "abcdefgh ijklmnop"
        \\clip_end
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "a floating element takes no space in its parent" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .id = .of("anchor") });
    ui.box(.{ .layout = fixed(50, 20) });
    ui.box(.{ .id = .of("float"), .layout = fixed(30, 30), .floating = .{} });
    ui.close();

    const frame = try harness.end();
    try expectRect(frame, .of("anchor"), 0, 0, 50, 20);
    try expectRect(frame, .of("float"), 0, 0, 30, 30);
}

test "anchor and attach points place a tooltip under its button" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = fixed(100, 40) });
    ui.box(.{ .id = .of("tip"), .layout = fixed(60, 20), .floating = .{ .anchor = .top_center, .attach_point = .bottom_center, .offset = .{ 0, 4 } } });
    ui.close();

    try expectRect(try harness.end(), .of("tip"), 20, 44, 60, 20);
}

test "attaching to the root centers in the viewport" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    harness.begin().box(.{ .id = .of("modal"), .layout = fixed(100, 100), .floating = .{ .attach_to = .root, .anchor = .center, .attach_point = .center } });
    try expectRect(try harness.end(), .of("modal"), 350, 250, 100, 100);
}

test "attaching to another element by id" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.box(.{ .layout = fixed(800, 100) });
    ui.open(.{ .id = .of("target"), .layout = fixed(50, 50) });
    ui.close();
    ui.box(.{ .id = .of("menu"), .layout = fixed(40, 10), .floating = .{ .attach_to = .{ .element = .of("target") }, .attach_point = .bottom_right } });

    try expectRect(try harness.end(), .of("menu"), 50, 150, 40, 10);
}

test "a target declared later places the floating subtree after it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.box(.{ .layout = fixed(800, 100) });
    ui.open(.{ .id = .of("panel"), .layout = fixed(200, 60) });
    ui.open(.{
        .id = .of("menu"),
        .layout = .{ .direction = .top_to_bottom, .padding = .all(5) },
        .floating = .{ .attach_to = .{ .element = .of("later") }, .attach_point = .bottom_right },
    });
    ui.box(.{ .id = .of("item"), .layout = fixed(40, 10) });
    ui.box(.{ .id = .of("pinned"), .layout = fixed(10, 10), .floating = .{ .attach_to = .root, .anchor = .bottom_right, .attach_point = .bottom_right } });
    ui.close();
    ui.close();
    ui.box(.{ .id = .of("later"), .layout = fixed(50, 50) });

    const frame = try harness.end();
    try expectRect(frame, .of("later"), 0, 160, 50, 50);
    try expectRect(frame, .of("menu"), 50, 210, 50, 20);
    try expectRect(frame, .of("item"), 55, 215, 40, 10);
    try expectRect(frame, .of("pinned"), 790, 590, 10, 10);
}

test "a later target inside a scrolled list is followed where the scroll put it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.setScrollOffset(list, .{ 0, 30 });
    ui.box(.{ .id = .of("badge"), .layout = fixed(10, 10), .floating = .{ .attach_to = .{ .element = .indexed("row", 2) }, .anchor = .top_right, .attach_point = .top_right } });
    scrollList(ui);

    try expectRect(try harness.end(), .of("badge"), 90, 10, 10, 10);
}

test "a target inside the floating element's own subtree falls back to the parent" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.box(.{ .layout = fixed(800, 100) });
    ui.open(.{ .id = .of("panel"), .layout = fixed(200, 60) });
    ui.open(.{ .id = .of("menu"), .floating = .{ .attach_to = .{ .element = .of("inner") }, .attach_point = .bottom_right } });
    ui.box(.{ .id = .of("inner"), .layout = fixed(40, 10) });
    ui.close();
    ui.close();

    const frame = try harness.end();
    try expectRect(frame, .of("menu"), 200, 160, 40, 10);
    try expectRect(frame, .of("inner"), 200, 160, 40, 10);
}

test "a floating element clipped to its target is cut off where the target's children are" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = fixed(100, 50), .clip = .both, .decoration = .{ .background = .rgb(0x111111) } });
    ui.box(.{ .layout = fixed(20, 20), .decoration = .{ .background = .rgb(0x333333) }, .floating = .{ .offset = .{ 90, 0 }, .clip = .target } });
    ui.close();

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 100 50 #111111
        \\clip 0 0 100 50
        \\clip_end
        \\clip 0 0 100 50
        \\rect 90 0 20 20 #333333
        \\clip_end
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "a floating element clipped to a row in a scrolled list keeps its own clip and border inside the list's" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.setScrollOffset(list, .{ 0, 30 });
    scrollList(ui);
    ui.box(.{
        .layout = fixed(10, 10),
        .clip = .both,
        .decoration = .{ .background = .rgb(0x333333), .border = .{ .color = .rgb(0x444444), .widths = .all(1) } },
        .floating = .{ .attach_to = .{ .element = .indexed("row", 2) }, .anchor = .top_right, .attach_point = .top_right, .offset = .{ 0, -15 }, .clip = .target },
    });

    var buffer: [1024]u8 = undefined;
    try testing.expectEqualStrings(
        \\clip 0 0 800 50
        \\rect 0 -10 100 20 #ffffff
        \\rect 0 10 100 20 #ffffff
        \\rect 0 30 100 20 #ffffff
        \\clip_end
        \\clip 90 0 10 5
        \\rect 90 -5 10 10 #333333
        \\border 90 -5 10 10 #444444
        \\clip_end
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "a floating element clipped to a target outside every clip is cut off by the viewport alone" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.box(.{ .id = .of("target"), .layout = fixed(50, 50) });
    ui.box(.{ .layout = fixed(20, 20), .decoration = .{ .background = .rgb(0x333333) }, .floating = .{ .attach_to = .{ .element = .of("target") }, .attach_point = .bottom_right, .clip = .target } });

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\clip 0 0 800 600
        \\rect 50 50 20 20 #333333
        \\clip_end
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "grow on a root-attached floating element fills the viewport" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = fixed(10, 10) });
    ui.box(.{ .id = .of("overlay"), .layout = .{ .sizing = .grow_both }, .floating = .{ .attach_to = .root } });
    ui.close();
    try expectRect(try harness.end(), .of("overlay"), 0, 0, 800, 600);
}

test "floating layers paint last and escape their ancestors' clip" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = fixed(100, 50), .clip = .both, .decoration = .{ .background = .rgb(0x111111) } });
    ui.box(.{ .layout = fixed(20, 20), .decoration = .{ .background = .rgb(0x333333) }, .floating = .{ .offset = .{ 200, 0 } } });
    ui.close();
    ui.box(.{ .layout = fixed(10, 10), .decoration = .{ .background = .rgb(0x222222) } });

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 100 50 #111111
        \\clip 0 0 100 50
        \\clip_end
        \\rect 0 50 10 10 #222222
        \\rect 200 0 20 20 #333333
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "layers paint in order of z, each in declaration order, whatever order they are declared in" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.box(.{ .layout = fixed(1, 1), .decoration = .{ .background = .rgb(0x000003) }, .floating = .{ .z = 3 } });
    ui.box(.{ .layout = fixed(2, 2), .decoration = .{ .background = .rgb(0x000001) }, .floating = .{ .z = 1 } });
    ui.box(.{ .layout = fixed(3, 3), .decoration = .{ .background = .rgb(0x000000) } });
    ui.box(.{ .layout = fixed(4, 4), .decoration = .{ .background = .rgb(0x0000fe) }, .floating = .{ .z = -2 } });
    ui.box(.{ .layout = fixed(5, 5), .decoration = .{ .background = .rgb(0x000000) } });
    ui.box(.{ .layout = fixed(6, 6), .decoration = .{ .background = .rgb(0x000001) }, .floating = .{ .z = 1 } });
    ui.box(.{ .layout = fixed(7, 7), .decoration = .{ .background = .rgb(0x0000ff) }, .floating = .{ .z = -1 } });
    ui.box(.{ .layout = fixed(8, 8), .decoration = .{ .background = .rgb(0x0000fe) }, .floating = .{ .z = -2 } });

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 4 4 #0000fe
        \\rect 0 0 8 8 #0000fe
        \\rect 0 0 7 7 #0000ff
        \\rect 0 0 3 3 #000000
        \\rect 0 3 5 5 #000000
        \\rect 0 0 2 2 #000001
        \\rect 0 0 6 6 #000001
        \\rect 0 0 1 1 #000003
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "a frame of many short layers sorts the same as one of few" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    for (0..200) |index| {
        const z: i16 = @intCast(index % 5);
        const layer: ?zui.Floating = if (z == 0) null else .{ .z = 3 - z };
        ui.box(.{ .id = .indexed("box", @intCast(index)), .layout = fixed(1, 1), .decoration = .{ .background = .black }, .floating = layer });
    }
    const frame = try harness.end();

    var previous_z: i16 = std.math.minInt(i16);
    var previous_index: u32 = 0;
    for (frame.commands()) |command| {
        const index: u32 = for (0..200) |candidate| {
            if (zui.Id.indexed("box", @intCast(candidate)).hash == command.id) break @intCast(candidate);
        } else return error.TestUnexpectedResult;
        if (command.z == previous_z) try testing.expect(index > previous_index);
        try testing.expect(command.z >= previous_z);
        previous_z = command.z;
        previous_index = index;
    }
    try testing.expectEqual(@as(usize, 200), frame.commands().len);
    try testing.expect(frame.diagnostics.sorted_whole_frame);
    try testing.expect(frame.diagnostics.ok());
}

const dialog: zui.Id = .of("dialog");
const dialog_part: zui.Id = .of("dialog part");
const dialog_button: zui.Id = .of("dialog button");

/// A page, a dialog over it with a part floating at `z = 1` in its corner
/// and a button filling it declared after the part, and a badge at
/// `z = 10` declared after the dialog.
fn declareDialog(ui: *Ui) void {
    ui.box(.{ .layout = fixed(200, 200), .decoration = .{ .background = .rgb(0x000000) } });
    ui.open(.{ .id = dialog, .layout = fixed(100, 100), .decoration = .{ .background = .rgb(0x000032) }, .floating = .{ .attach_to = .root, .z = 50, .stack = .frame } });
    ui.box(.{ .id = dialog_part, .interactive = true, .layout = fixed(40, 40), .decoration = .{ .background = .rgb(0x000033) }, .floating = .{} });
    ui.box(.{ .id = dialog_button, .interactive = true, .layout = fixed(100, 100), .decoration = .{ .background = .rgb(0x000034) } });
    ui.close();
    ui.box(.{ .layout = fixed(10, 10), .decoration = .{ .background = .rgb(0x00000a) }, .floating = .{ .attach_to = .root, .z = 10 } });
}

test "a floating element with z = 1 inside a dialog paints and is hit above the dialog, with no layer counted from the dialog's" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    declareDialog(harness.beginWith(.{ .pointer = .{ 5, 5 } }));
    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 200 200 #000000
        \\rect 0 0 10 10 #00000a
        \\rect 0 0 100 100 #000032
        \\rect 0 0 100 100 #000034
        \\rect 0 0 40 40 #000033
        \\
    , try support.snapshot(try harness.end(), &buffer));

    const ui = harness.beginWith(.{ .pointer = .{ 5, 5 } });
    try testing.expect(ui.hovered(dialog_part));
    try testing.expect(!ui.hovered(dialog_button));
    declareDialog(ui);
    _ = try harness.end();
}

const tooltip: zui.Id = .of("tooltip");
const card_sibling: zui.Id = .of("card sibling");

/// An isolated card holding a part at `z = 1` and a tooltip that leaves
/// for the root's context, which reaches over the card's sibling below it.
fn declareIsolatedCard(ui: *Ui) void {
    ui.open(.{ .isolate = true, .layout = fixedColumn(100, 100), .decoration = .{ .background = .rgb(0x000010) } });
    ui.box(.{ .layout = fixed(30, 30), .decoration = .{ .background = .rgb(0x000011) }, .floating = .{} });
    ui.box(.{ .id = tooltip, .interactive = true, .layout = fixed(20, 20), .decoration = .{ .background = .rgb(0x000012) }, .floating = .{ .offset = .{ 0, 100 }, .stack = .frame } });
    ui.box(.{ .layout = fixed(100, 100), .decoration = .{ .background = .rgb(0x000013) } });
    ui.close();
    ui.box(.{ .id = card_sibling, .interactive = true, .layout = fixed(100, 100), .decoration = .{ .background = .rgb(0x000014) } });
}

test "an element with .stack = .frame inside an isolated card paints and is hit above the card's siblings, while the card's own part stays in the card" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    declareIsolatedCard(harness.beginWith(.{ .pointer = .{ 5, 105 } }));
    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 100 100 #000010
        \\rect 0 0 100 100 #000013
        \\rect 0 0 30 30 #000011
        \\rect 0 100 100 100 #000014
        \\rect 0 100 20 20 #000012
        \\
    , try support.snapshot(try harness.end(), &buffer));

    const ui = harness.beginWith(.{ .pointer = .{ 5, 105 } });
    try testing.expect(ui.hovered(tooltip));
    try testing.expect(!ui.hovered(card_sibling));
    declareIsolatedCard(ui);
    _ = try harness.end();
}

test "a negative z paints beneath its context's own content, and above what comes before the context" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.box(.{ .layout = fixed(10, 10), .decoration = .{ .background = .rgb(0x000020) } });
    ui.open(.{ .layout = fixed(50, 50), .decoration = .{ .background = .rgb(0x000021) }, .floating = .{} });
    ui.box(.{ .layout = fixed(5, 5), .decoration = .{ .background = .rgb(0x000022) }, .floating = .{ .z = -1 } });
    ui.box(.{ .layout = fixed(6, 6), .decoration = .{ .background = .rgb(0x000023) } });
    ui.close();
    ui.box(.{ .layout = fixed(10, 10), .decoration = .{ .background = .rgb(0x000024) } });

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 10 10 #000020
        \\rect 0 10 10 10 #000024
        \\rect 0 0 5 5 #000022
        \\rect 0 0 50 50 #000021
        \\rect 0 0 6 6 #000023
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "each context's commands stay together, whatever the z of what floats inside it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = fixed(10, 10), .decoration = .{ .background = .rgb(0x0000a0) }, .floating = .{ .z = 2 } });
    ui.box(.{ .layout = fixed(1, 1), .decoration = .{ .background = .rgb(0x0000a1) }, .floating = .{ .z = -3 } });
    ui.box(.{ .layout = fixed(2, 2), .decoration = .{ .background = .rgb(0x0000a2) }, .floating = .{ .z = 7 } });
    ui.close();
    ui.open(.{ .layout = fixed(20, 20), .decoration = .{ .background = .rgb(0x0000b0) }, .floating = .{ .z = 1 } });
    ui.box(.{ .layout = fixed(3, 3), .decoration = .{ .background = .rgb(0x0000b1) }, .floating = .{ .z = 5 } });
    ui.open(.{ .layout = fixed(4, 4), .decoration = .{ .background = .rgb(0x0000b2) }, .floating = .{ .z = 0 } });
    ui.box(.{ .layout = fixed(5, 5), .decoration = .{ .background = .rgb(0x0000b3) }, .floating = .{ .z = -1 } });
    ui.close();
    ui.box(.{ .layout = fixed(6, 6), .decoration = .{ .background = .rgb(0x0000b4) } });
    ui.close();
    ui.box(.{ .layout = fixed(30, 30), .decoration = .{ .background = .rgb(0x000000) } });

    var buffer: [512]u8 = undefined;
    try testing.expectEqualStrings(
        \\rect 0 0 30 30 #000000
        \\rect 0 0 20 20 #0000b0
        \\rect 0 0 5 5 #0000b3
        \\rect 0 0 4 4 #0000b2
        \\rect 0 0 6 6 #0000b4
        \\rect 0 0 3 3 #0000b1
        \\rect 0 0 1 1 #0000a1
        \\rect 0 0 10 10 #0000a0
        \\rect 0 0 2 2 #0000a2
        \\
    , try support.snapshot(try harness.end(), &buffer));
}

test "a floating element that draws nothing still takes the pointer above what its context paints after it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const backdrop: zui.Id = .of("backdrop");
    const later: zui.Id = .of("later");
    for (0..2) |frame_number| {
        const ui = harness.beginWith(.{ .pointer = .{ 5, 5 } });
        if (frame_number == 1) {
            try testing.expect(ui.hovered(backdrop));
            try testing.expect(!ui.hovered(later));
        }
        ui.box(.{ .id = backdrop, .interactive = true, .layout = fixed(50, 50), .floating = .{ .z = 3 } });
        ui.box(.{ .id = later, .interactive = true, .layout = fixed(50, 50), .decoration = .{ .background = .rgb(0x000001) } });
        _ = try harness.end();
    }
}

test "floating children add no gap to their parent's flow" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .id = .of("row"), .layout = .{ .child_gap = 10 } });
    ui.box(.{ .layout = fixed(20, 20) });
    ui.box(.{ .layout = fixed(5, 5), .floating = .{} });
    ui.box(.{ .layout = fixed(20, 20) });
    ui.close();

    try expectRect(try harness.end(), .of("row"), 0, 0, 50, 20);
}

test "alignment centers children inside the padding" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(60) }, .padding = .all(10), .child_alignment = .{ .x = .center, .y = .end } } });
    ui.box(.{ .id = .of("child"), .layout = fixed(20, 10) });
    ui.close();

    try expectRect(try harness.end(), .of("child"), 40, 40, 20, 10);
}

test "a row scrolls vertically to its tallest child" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    scrollingRow(harness.begin());
    _ = try harness.end();
    const ui = harness.begin();
    ui.setScrollOffset(strip, .{ 0, 1000 });
    scrollingRow(ui);
    _ = try harness.end();
    try testing.expectEqual([2]f32{ 0, 55 }, harness.ui.scrollOffset(strip));
}

const strip: zui.Id = .of("strip");

fn scrollingRow(ui: *Ui) void {
    ui.open(.{ .id = strip, .scroll = .{}, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(30) }, .padding = .{ .bottom = 5 } } });
    ui.box(.{ .layout = fixed(20, 50) });
    ui.box(.{ .layout = fixed(20, 80) });
    ui.close();
}
