const std = @import("std");
const zui = @import("../root.zig");

const testing = std.testing;

const Replies = struct {
    pub const Delivery = void;
    pub const View = void;

    pub fn publish(_: *Replies, _: zui.ServiceReply(16)) zui.Wake {
        return .needed;
    }
    pub fn zuiSwap(_: *Replies) void {}
    pub fn zuiView(_: *Replies) void {}
    pub fn zuiDelivery(_: *const Replies, _: *void) void {}
    pub fn zuiInject(_: *Replies, _: *const void) void {}
};

const Sources = struct { unrelated: Unrelated = .{}, replies: Replies = .{} };
const Unrelated = struct {
    pub const Delivery = void;
    pub const View = void;

    pub fn zuiSwap(_: *Unrelated) void {}
    pub fn zuiView(_: *Unrelated) void {}
    pub fn zuiDelivery(_: *const Unrelated, _: *void) void {}
    pub fn zuiInject(_: *Unrelated, _: *const void) void {}
};

const CallingUi = zui.Context(.{ .limits = .{ .max_elements = 8, .max_service_calls = 8 }, .Sources = Sources });
const TightUi = zui.Context(.{ .limits = .{ .max_elements = 8, .max_text_bytes = 16, .max_service_calls = 2 } });

const record: zui.FrameRecord = .{ .params = .{ .now = .zero, .viewport = .{ 100, 100 } } };

test "a frame keeps its service calls in order, with a copy of everything they point to" {
    var ui: CallingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var sources: Sources = .{};

    ui.beginFrame(&.{ .params = record.params }, &sources);
    var text: [6]u8 = "copied".*;
    _ = ui.call(.{ .write_clipboard = &text }, null);
    var extension: [3]u8 = "zon".*;
    var extensions = [_][]const u8{ "a", &extension };
    var filters = [_]zui.FileFilter{.{ .name = &text, .extensions = &extensions }};
    _ = ui.call(.{ .show_file_dialog = .{ .kind = .open_files, .title = &text, .filters = &filters } }, .replies);
    const shortcut: zui.Chord = .{ .key = .w, .modifiers = .{ .control = true } };
    var submenu = [_]zui.MenuItem{.{ .id = @enumFromInt(2), .label = &extension, .checked = true, .shortcut = shortcut }};
    var items = [_]zui.MenuItem{ .separator, .{ .label = &text, .submenu = &submenu } };
    _ = ui.call(.{ .show_popup_menu = .{ .items = &items, .position = .{ 3, 4 } } }, .replies);
    text = @splat('x');
    extension = @splat('x');
    extensions = @splat("x");
    filters = @splat(.{ .name = "x", .extensions = &.{} });
    submenu = @splat(.separator);
    items = @splat(.separator);
    const frame = ui.endFrame();
    defer ui.release(frame);

    try frame.diagnostics.check();
    try testing.expectEqual(3, frame.diagnostics.needed.get(.max_service_calls));
    const calls = frame.requests().services;
    try testing.expectEqual(3, calls.len);
    try testing.expectEqualDeep(zui.ServiceCall{ .write_clipboard = "copied" }, calls[0].call);
    try testing.expectEqual(null, calls[0].answer_source);
    try testing.expectEqualDeep(zui.ServiceCall{ .show_file_dialog = .{ .kind = .open_files, .title = "copied", .filters = &.{.{ .name = "copied", .extensions = &.{ "a", "zon" } }} } }, calls[1].call);
    try testing.expectEqual(1, calls[1].answer_source.?);
    try testing.expectEqualDeep(zui.ServiceCall{ .show_popup_menu = .{ .items = &.{ .separator, .{ .label = "copied", .submenu = &.{.{ .id = @enumFromInt(2), .label = "zon", .checked = true, .shortcut = shortcut }} } }, .position = .{ 3, 4 } } }, calls[2].call);
}

test "each service call has a request of its own, the same in a replay, and a frame repeats none of the last's" {
    var requests: [2][4]zui.ServiceRequest = undefined;
    for (&requests) |*made| {
        var ui: CallingUi = try .init(testing.allocator, testing.io);
        defer ui.deinit(testing.allocator);
        var sources: Sources = .{};
        for (0..2) |frame_index| {
            ui.beginFrame(&.{ .params = record.params }, &sources);
            for (made[frame_index * 2 ..][0..2]) |*request| request.* = ui.call(.read_clipboard, .replies);
            const frame = ui.endFrame();
            defer ui.release(frame);
            try testing.expectEqual(2, frame.requests().services.len);
        }
        ui.beginFrame(&.{ .params = record.params }, &sources);
        const quiet_frame = ui.endFrame();
        defer ui.release(quiet_frame);
        try testing.expectEqual(0, quiet_frame.requests().services.len);
    }
    try testing.expectEqual(requests[0], requests[1]);
    for (requests[0], 0..) |request, index| {
        try testing.expectEqual(null, std.mem.indexOfScalarPos(zui.ServiceRequest, &requests[0], index + 1, request));
        inline for (.{ "paste", "open", "save", "menu" }) |name| try testing.expect(request != zui.ServiceRequest.of(name));
    }
}

test "a service call that does not fit the text bytes is left out whole, and a later one that fits is kept" {
    var ui: TightUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&record);
    _ = ui.call(.{ .show_notification = .{ .title = "ten bytes.", .body = "seven.." } }, null);
    _ = ui.call(.{ .write_clipboard = "sixteen bytes..." }, null);
    const frame = ui.endFrame();
    defer ui.release(frame);

    const calls = frame.requests().services;
    try testing.expectEqual(1, calls.len);
    try testing.expectEqualStrings("sixteen bytes...", calls[0].call.write_clipboard);
    try testing.expect(frame.diagnostics.exceeded.contains(.max_text_bytes));
    try testing.expectEqual(17 + 16, frame.diagnostics.needed.get(.max_text_bytes));
    try testing.expectError(error.CapacityExceeded, frame.diagnostics.check());
}

test "a reply keeps a time zone whole, with its place where the host has one, or leaves it out and counts it" {
    const Reply = zui.ServiceReply(32);
    const zone: zui.TimeZoneAnswer = .{ .name = "Asia/Tokyo", .coordinates = .{ 35.65, 139.74 }, .tzif = "TZif\x002\x00" };
    const kept: Reply = .of(&.{ .request = .of("zone"), .outcome = .{ .time_zone = zone } });
    try testing.expectEqualDeep(zone, kept.timeZone().?);
    try testing.expectEqual(0, kept.left_out_bytes);

    const placeless: zui.TimeZoneAnswer = .{ .name = "", .tzif = "TZif" };
    try testing.expectEqualDeep(placeless, Reply.of(&.{ .request = .of("zone"), .outcome = .{ .time_zone = placeless } }).timeZone().?);

    const left_out: Reply = .of(&.{ .request = .of("zone"), .outcome = .{ .time_zone = .{ .name = "Asia/Tokyo", .tzif = "TZif" ** 4 } } });
    try testing.expectEqual(null, left_out.timeZone());
    try testing.expectEqual(8 + 10 + 1 + 16, left_out.left_out_bytes);
    try testing.expectEqual(null, Reply.of(&.{ .request = .of("zone"), .outcome = .canceled }).timeZone());
}

test "a time zone's name is parts of letters, digits, _, - and + between slashes, and never leaves its directory" {
    for ([_][]const u8{ "UTC", "Europe/Paris", "America/Argentina/Buenos_Aires", "Etc/GMT+5", "America/Port-au-Prince" }) |name| try testing.expect(zui.isTimeZoneName(name));
    for ([_][]const u8{ "", "/etc/passwd", "../passwd", "Europe/../../passwd", "Europe//Paris", "Europe/", ".", "Europe/Par is", "Europe\\Paris", "Europe/Paris\x00", "a" ** 65 }) |name| try testing.expect(!zui.isTimeZoneName(name));
}

test "service calls past max_service_calls are left out and counted" {
    var ui: TightUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&record);
    for (0..3) |_| _ = ui.call(.{ .open_url = "a:b" }, null);
    const frame = ui.endFrame();
    defer ui.release(frame);

    try testing.expectEqual(2, frame.requests().services.len);
    try testing.expect(frame.diagnostics.exceeded.contains(.max_service_calls));
    try testing.expect(!frame.diagnostics.exceeded.contains(.max_text_bytes));
    try testing.expectEqual(3, frame.diagnostics.needed.get(.max_service_calls));
}
