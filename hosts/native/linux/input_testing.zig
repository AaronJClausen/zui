const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const useComposingKeyboard = @import("compose_testing.zig").useComposingKeyboard;

const testing = std.testing;

const Text = zui_testing.FixedMetricsText(u16);
const Ui = zui.Context(.{ .Text = Text });

const ScrolledList = struct {
    const id: zui.Id = .of("scrolled list");

    fn declare(_: void, ui: *Ui) void {
        ui.open(.{ .id = id, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(60) } }, .scroll = .{} });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(1000) } } });
        ui.close();
    }

    fn distanceScrolledBy(wheel: zui.Wheel) !f32 {
        var text: Text = .{};
        var ui: Ui = try .init(testing.allocator, testing.io, &text);
        defer ui.deinit(testing.allocator);
        var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
        _ = try driver.frame({}, declare, &.{});
        _ = try driver.frame({}, declare, &.{.{ .wheel = wheel }});
        return ui.scrollOffset(id)[1];
    }
};

/// `turnNotch(window_host, position)` turns the wheel one notch toward the end,
/// `position` in the display server's coordinates.
pub fn expectNotchScrollsThreeLines(window_host: anytype, comptime turnNotch: anytype) !void {
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    for ([_]f32{ 1, 1.5, 2 }) |scale| for ([_]f32{ 0.5, 1, 2 }) |zoom| {
        window_host.forced_scale = scale;
        polled.builder.params.zoom = zoom;
        _ = polled.poll(window_host);
        turnNotch(window_host, .{ 10, 10 });
        _ = polled.poll(window_host);
        const wheel = polled.find(.wheel).?;
        const three_lines: zui.Wheel = .{ .position = wheel.position, .delta = .{ 0, 3 }, .unit = .lines, .at = .zero };
        const scrolled = try ScrolledList.distanceScrolledBy(wheel);
        try testing.expect(scrolled > 0);
        try testing.expectEqual(try ScrolledList.distanceScrolledBy(three_lines), scrolled);
    };
}

const mod_shift = 1 << 0;
const mod_lock = 1 << 1;
const mod_2 = 1 << 4;
const mod_5 = 1 << 7;

const evdev_numpad_7 = 71;

/// `setModifiers(window_host, held, locked)` takes X modifier masks.
pub fn expectKeysAndLocksReported(window_host: anytype, comptime press: anytype, comptime setModifiers: anytype) !void {
    try useComposingKeyboard(window_host);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(window_host);

    const cases = [_]struct { u32, zui.Key, zui.PhysicalKey }{
        .{ 16, .q, .key_q },
        .{ 28, .enter, .enter },
        .{ 96, .numpad_enter, .numpad_enter },
        .{ 42, .shift, .shift_left },
        .{ 54, .shift, .shift_right },
        .{ evdev_numpad_7, .home, .numpad_7 },
        .{ 78, .numpad_add, .numpad_add },
        .{ 98, .numpad_divide, .numpad_divide },
        .{ 69, .num_lock, .num_lock },
        .{ 70, .scroll_lock, .scroll_lock },
        .{ 99, .print_screen, .print_screen },
        .{ 119, .pause, .pause },
        .{ 115, .volume_up, .audio_volume_up },
        .{ 163, .media_next_track, .unidentified },
        .{ 158, .browser_back, .unidentified },
        .{ 183, .f13, .f13 },
        .{ 194, .f24, .f24 },
    };
    for (cases) |case| {
        // Polling may have read the real keyboard's locks.
        setModifiers(window_host, 0, 0);
        press(window_host, case[0], true);
        press(window_host, case[0], false);
        _ = polled.poll(window_host);
        for ([_]zui.KeyEvent{ polled.find(.key_down).?, polled.find(.key_up).? }) |key| {
            errdefer std.debug.print("evdev code {d}\n", .{case[0]});
            try testing.expectEqual(case[1], key.key);
            try testing.expectEqual(case[2], key.physical);
        }
    }

    setModifiers(window_host, mod_5, mod_lock | mod_2);
    press(window_host, evdev_numpad_7, true);
    press(window_host, evdev_numpad_7, false);
    _ = polled.poll(window_host);
    const digit = polled.find(.key_down).?;
    try testing.expectEqual(zui.Key.numpad_7, digit.key);
    try testing.expectEqual(zui.Modifiers{ .alt_graph = true, .caps_lock = true, .num_lock = true }, digit.modifiers);
    setModifiers(window_host, mod_shift, 0);
    press(window_host, 16, true);
    _ = polled.poll(window_host);
    try testing.expectEqual(zui.Modifiers{ .shift = true }, polled.find(.key_down).?.modifiers);
}
