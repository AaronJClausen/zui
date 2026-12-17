const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;

const fade_id: zui.Id = .of("fade");
const drawer_id: zui.Id = .of("drawer");

const sixteen_frame_linear_tween: zui.motion.TweenOptions = .{ .duration = 16 * @as(f32, support.frame_interval_ns) / std.time.ns_per_s, .easing = .linear };

test "zui.motion.tween eases toward its target, asking for frames only while it moves" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    try testing.expectEqual(0, zui.motion.tween(harness.begin(), fade_id, f32, 0, sixteen_frame_linear_tween));
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.on_event, harness.ui.nextFrame());

    var previous: f32 = 0;
    for (0..16) |_| {
        const value = zui.motion.tween(harness.begin(), fade_id, f32, 16, sixteen_frame_linear_tween);
        _ = try harness.end();
        try testing.expect(value >= previous and value < 16);
        try testing.expectEqual(zui.NextFrame.next_display_frame, harness.ui.nextFrame());
        previous = value;
    }
    try testing.expectEqual(16, zui.motion.tween(harness.begin(), fade_id, f32, 16, sixteen_frame_linear_tween));
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.on_event, harness.ui.nextFrame());
}

test "zui.motion.spring follows its target without overshooting and comes to rest on it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const drawer: zui.motion.SpringOptions = .{ .angular_frequency = 40 };

    try testing.expectEqual(-280, zui.motion.spring(harness.begin(), drawer_id, f32, -280, drawer));
    _ = try harness.end();

    var previous: f32 = -280;
    var frames: usize = 0;
    while (frames < 120) : (frames += 1) {
        const value = zui.motion.spring(harness.begin(), drawer_id, f32, 0, drawer);
        _ = try harness.end();
        try testing.expect(value >= previous and value <= 0);
        previous = value;
        if (harness.ui.nextFrame() == .on_event) break;
    }
    try testing.expect(frames < 120);
    try testing.expectEqual(0, previous);
}

test "every easing maps 0 to 0 and 1 to 1 exactly" {
    for (std.enums.values(zui.motion.Easing)) |easing| {
        try testing.expectEqual(0, easing.apply(0));
        try testing.expectEqual(1, easing.apply(1));
    }
}

test "a token's motion is a value zui.motion takes as it is" {
    var tokens: zui.design.Tokens(support.Ui, void) = .{};
    tokens.motion.press = .{ .duration = 0.08, .easing = .ease_out };
    tokens.motion.press_scale = 0.97;
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = zui.motion.tween(harness.begin(), fade_id, f32, 1, tokens.motion.press);
    _ = try harness.end();
    const pressing = zui.motion.tween(harness.begin(), fade_id, f32, tokens.motion.press_scale, tokens.motion.press);
    _ = try harness.end();
    try testing.expectEqual(1, pressing);
    try testing.expectEqual(zui.NextFrame.next_display_frame, harness.ui.nextFrame());
}

test "a spring below critical damping passes its target, swings back and comes to rest on it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const bouncy: zui.motion.SpringOptions = .settlingIn(0.4, 0.5, .standard);

    _ = zui.motion.spring(harness.begin(), drawer_id, f32, 0, bouncy);
    _ = try harness.end();
    var furthest: f32 = 0;
    var frames: usize = 0;
    var value: f32 = 0;
    while (frames < 240) : (frames += 1) {
        value = zui.motion.spring(harness.begin(), drawer_id, f32, 100, bouncy);
        _ = try harness.end();
        furthest = @max(furthest, value);
        if (harness.ui.nextFrame() == .on_event) break;
    }
    try testing.expect(frames < 240);
    try testing.expect(furthest > 105);
    try testing.expectEqual(100, value);
}

test "a spring's settling time is the one it was made for" {
    for ([_]f32{ 1, 0.5, 0.25 }) |ratio| {
        try testing.expectApproxEqAbs(0.3, zui.motion.SpringOptions.settlingIn(0.3, ratio, .standard).settlingSeconds(), 1e-5);
    }
}

test "each degree of reduced motion drops a larger set of paces, the slowest first" {
    const paces = std.enums.values(zui.motion.Pace);
    const dropped: [4][4]bool = .{
        .{ false, false, false, false },
        .{ false, false, false, true },
        .{ false, false, true, true },
        .{ false, true, true, true },
    };
    for (std.enums.values(zui.ReducedMotion), dropped) |degree, expected| {
        for (paces, expected) |pace, drops| try testing.expectEqual(drops, degree.drops(pace));
    }
    const environment: zui.Environment = .{ .reduced_motion = true };
    try testing.expectEqual(zui.ReducedMotion.all, environment.reducedMotion());
    const chosen: zui.Environment = .{ .reduced_motion = true, .reduced_motion_choice = .some };
    try testing.expect(chosen.dropsMotion(.slow) and !chosen.dropsMotion(.standard));
    try testing.expectEqual(zui.ReducedMotion.none, (zui.Environment{}).reducedMotion());
}

test "a tween lands at once when the user's degree drops its pace, and moves when it does not" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    var slow = sixteen_frame_linear_tween;
    slow.pace = .slow;
    var quick = sixteen_frame_linear_tween;
    quick.pace = .quick;
    const quick_id: zui.Id = .of("quick fade");
    const ui = harness.beginEvents(&.{.{ .environment = .{ .reduced_motion_choice = .some } }});
    _ = zui.motion.tween(ui, fade_id, f32, 0, slow);
    _ = zui.motion.tween(ui, quick_id, f32, 0, quick);
    _ = try harness.end();
    const next = harness.begin();
    try testing.expectEqual(16, zui.motion.tween(next, fade_id, f32, 16, slow));
    try testing.expect(zui.motion.tween(next, quick_id, f32, 16, quick) < 16);
    _ = try harness.end();
}
