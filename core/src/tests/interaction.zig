//! Queries answer for the previous frame's layout, so each test declares a frame first.

const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;
const Harness = support.Harness;

const a: zui.Id = .of("a");
const b: zui.Id = .of("b");

const ButtonOptions = struct { disabled_a: bool = false, focusable: bool = true };

fn buttons(ui: *Ui, options: ButtonOptions) void {
    ui.open(.{});
    ui.box(.{ .id = a, .interactive = true, .focusable = options.focusable, .disabled = options.disabled_a, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    ui.box(.{ .id = b, .interactive = true, .focusable = options.focusable, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    ui.close();
}

fn step(harness: *Harness, input: zui.InputSampler.Sample, options: ButtonOptions) !*Ui {
    const ui = harness.beginWith(input);
    buttons(ui, options);
    return ui;
}

fn finish(harness: *Harness) !void {
    _ = try harness.end();
}

test "hover follows the pointer, one frame late" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = try step(&harness, .{ .pointer = .{ 10, 10 } }, .{});
    try testing.expect(!ui.hovered(a));
    try finish(&harness);

    ui = try step(&harness, .{ .pointer = .{ 10, 10 } }, .{});
    try testing.expect(ui.hovered(a));
    try testing.expect(!ui.hovered(b));
    try finish(&harness);

    ui = try step(&harness, .{ .pointer = .{ 150, 10 } }, .{});
    try testing.expect(!ui.hovered(a));
    try testing.expect(ui.hovered(b));
    try finish(&harness);

    ui = try step(&harness, .{ .pointer = null }, .{});
    try testing.expect(!ui.hovered(b));
    try finish(&harness);
}

test "a click is a press and a release on the same element" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try step(&harness, .{}, .{});
    try finish(&harness);

    var ui = try step(&harness, .{ .pointer = .{ 10, 10 }, .buttons = support.primaryDown() }, .{});
    try testing.expect(ui.pressed(a));
    try testing.expect(!ui.clicked(a));
    try testing.expectEqual(zui.WidgetState.pressed, ui.widgetState(a));
    try finish(&harness);

    ui = try step(&harness, .{ .pointer = .{ 10, 10 } }, .{});
    try testing.expect(ui.clicked(a));
    try testing.expect(!ui.pressed(a));
    try finish(&harness);

    ui = try step(&harness, .{ .pointer = .{ 10, 10 } }, .{});
    try testing.expect(!ui.clicked(a));
    try finish(&harness);
}

test "releasing over a different element is not a click" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try step(&harness, .{}, .{});
    try finish(&harness);
    _ = try step(&harness, .{ .pointer = .{ 10, 10 }, .buttons = support.primaryDown() }, .{});
    try finish(&harness);

    var ui = try step(&harness, .{ .pointer = .{ 150, 10 }, .buttons = support.primaryDown() }, .{});
    try testing.expect(ui.pressed(a));
    try testing.expect(ui.hovered(b));
    try finish(&harness);

    ui = try step(&harness, .{ .pointer = .{ 150, 10 } }, .{});
    try testing.expect(!ui.clicked(a));
    try testing.expect(!ui.clicked(b));
    try finish(&harness);
}

test "disabled elements report their state and are never pressed or clicked" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const options: ButtonOptions = .{ .disabled_a = true };
    _ = try step(&harness, .{}, options);
    try finish(&harness);
    var ui = try step(&harness, .{ .pointer = .{ 10, 10 }, .buttons = support.primaryDown() }, options);
    try testing.expectEqual(zui.WidgetState.disabled, ui.widgetState(a));
    try testing.expect(!ui.pressed(a));
    try finish(&harness);
    ui = try step(&harness, .{ .pointer = .{ 10, 10 } }, options);
    try testing.expect(!ui.clicked(a));
    try testing.expect(!ui.focused(a));
    try finish(&harness);
}

test "focus requested for a disabled element is refused, even with Enter in the same frame" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const options: ButtonOptions = .{ .disabled_a = true };
    var ui = try step(&harness, .{}, options);
    ui.requestFocus(a);
    try finish(&harness);
    ui = try step(&harness, .{ .keys_pressed = &.{.enter} }, options);
    try testing.expect(!ui.focused(a));
    try testing.expect(!ui.clicked(a));
    try finish(&harness);
}

test "focus requested for no element leaves none focused" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = try step(&harness, .{}, .{});
    ui.requestFocus(a);
    try finish(&harness);
    ui = try step(&harness, .{}, .{});
    try testing.expect(ui.focused(a));
    ui.requestFocus(.none);
    try finish(&harness);
    ui = try step(&harness, .{ .keys_pressed = &.{.enter} }, .{});
    try testing.expect(!ui.focused(a));
    try testing.expect(!ui.clicked(a));
    try finish(&harness);
}

test "the focused element's id can be kept and focused again" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = try step(&harness, .{}, .{});
    try testing.expect(ui.focusedId().isNone());
    ui.requestFocus(a);
    try finish(&harness);
    ui = try step(&harness, .{}, .{});
    const opener = ui.focusedId();
    try testing.expect(opener.eql(a));
    ui.requestFocus(.none);
    try finish(&harness);
    ui = try step(&harness, .{}, .{});
    try testing.expect(ui.focusedId().isNone());
    ui.requestFocus(opener);
    try finish(&harness);
    ui = try step(&harness, .{}, .{});
    try testing.expect(ui.focused(a));
    try finish(&harness);
}

test "hover covers interactive ancestors; the click goes to the innermost" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const card: zui.Id = .of("card");
    const inner: zui.Id = .of("inner_button");
    for (0..4) |frame_number| {
        const input: zui.InputSampler.Sample = switch (frame_number) {
            0, 1 => .{ .pointer = .{ 20, 20 } },
            2 => .{ .pointer = .{ 20, 20 }, .buttons = support.primaryDown() },
            else => .{ .pointer = .{ 20, 20 } },
        };
        const ui = harness.beginWith(input);
        if (frame_number == 1) {
            try testing.expect(ui.hovered(card));
            try testing.expect(ui.hovered(inner));
        }
        if (frame_number == 3) {
            try testing.expect(ui.clicked(inner));
            try testing.expect(!ui.clicked(card));
        }
        ui.open(.{ .id = card, .interactive = true, .layout = .{ .padding = .all(10) } });
        ui.box(.{ .id = inner, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(50), .height = .fixed(20) } } });
        ui.close();
        try finish(&harness);
    }
}

test "a floating element blocks the pointer from what it covers" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    for (0..3) |frame_number| {
        const pointer: [2]f32 = if (frame_number == 1) .{ 10, 10 } else .{ 80, 10 };
        const ui = harness.beginWith(.{ .pointer = pointer });
        if (frame_number == 1) try testing.expect(!ui.hovered(a));
        if (frame_number == 2) try testing.expect(ui.hovered(a));
        buttons(ui, .{});
        ui.box(.{ .floating = .{ .attach_to = .root }, .layout = .{ .sizing = .{ .width = .fixed(50), .height = .fixed(50) } } });
        try finish(&harness);
    }
}

test "a floating element that does not capture lets the pointer through" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    for (0..3) |frame_number| {
        const pointer: [2]f32 = if (frame_number == 2) .{ 10, 10 } else .{ 40, 30 };
        const ui = harness.beginWith(.{ .pointer = pointer });
        if (frame_number == 1) {
            try testing.expect(ui.hovered(a));
            try testing.expect(!ui.hovered(.of("chip")));
        }
        if (frame_number == 2) {
            try testing.expect(ui.hovered(.of("chip")));
            try testing.expect(!ui.hovered(a));
        }
        buttons(ui, .{});
        ui.open(.{ .floating = .{ .attach_to = .root, .capture = false }, .layout = .{ .sizing = .{ .width = .fixed(50), .height = .fixed(50) } } });
        ui.box(.{ .id = .of("chip"), .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(20), .height = .fixed(20) } } });
        ui.close();
        try finish(&harness);
    }
}

test "a floating element clipped to its target takes the pointer only inside the clip" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const flyout: zui.Id = .of("flyout");
    const pointers = [_][2]f32{ .{ 0, 0 }, .{ 120, 10 }, .{ 80, 10 } };
    for (pointers, 0..) |pointer, frame_number| {
        const ui = harness.beginWith(.{ .pointer = pointer });
        if (frame_number == 1) {
            try testing.expect(ui.hovered(b));
            try testing.expect(!ui.hovered(flyout));
        }
        if (frame_number == 2) {
            try testing.expect(ui.hovered(flyout));
            try testing.expect(!ui.hovered(a));
        }
        ui.open(.{});
        ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } }, .clip = .both });
        ui.box(.{ .id = a, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
        ui.box(.{ .id = flyout, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(40) } }, .floating = .{ .offset = .{ 60, 0 }, .clip = .target } });
        ui.close();
        ui.box(.{ .id = b, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
        ui.close();
        try finish(&harness);
    }
}

test "a floating button attached to a later target is clicked where it is drawn" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const close_button: zui.Id = .of("close");
    const samples = [_]zui.InputSampler.Sample{
        .{},
        .{ .pointer = .{ 105, 205 }, .buttons = support.primaryDown() },
        .{ .pointer = .{ 105, 205 } },
    };
    for (samples, 0..) |sample, frame_number| {
        const ui = harness.beginWith(sample);
        if (frame_number == 2) try testing.expect(ui.clicked(close_button));
        ui.box(.{ .id = close_button, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(10), .height = .fixed(10) } }, .floating = .{ .attach_to = .{ .element = .of("dialog") }, .anchor = .top_right, .attach_point = .top_right } });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(10), .height = .fixed(200) } } });
        ui.box(.{ .id = .of("dialog"), .layout = .{ .sizing = .{ .width = .fixed(110), .height = .fixed(50) } } });
        const frame = try harness.end();
        try support.expectRect(frame, close_button, 100, 200, 10, 10);
    }
}

test "a floating descendant covers its siblings but keeps its ancestor hovered" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    // A tooltip owned by `a` spans x 80..140: over `a` until 100, over `b` after.
    const pointers = [_][2]f32{ .{ 0, 0 }, .{ 120, 10 }, .{ 90, 10 } };
    for (pointers, 0..) |pointer, frame_number| {
        const ui = harness.beginWith(.{ .pointer = pointer });
        if (frame_number == 1) {
            try testing.expect(!ui.hovered(b));
            try testing.expect(!ui.hovered(a));
        }
        if (frame_number == 2) {
            try testing.expect(ui.hovered(a));
            try testing.expect(!ui.hovered(b));
        }
        ui.open(.{});
        ui.open(.{ .id = a, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(60), .height = .fixed(30) } }, .floating = .{ .offset = .{ 80, 0 } } });
        ui.close();
        ui.box(.{ .id = b, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
        ui.close();
        try finish(&harness);
    }
}

test "clicking focuses a focusable element, and clicking elsewhere blurs it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try step(&harness, .{}, .{});
    try finish(&harness);
    var ui = try step(&harness, .{ .pointer = .{ 10, 10 }, .buttons = support.primaryDown() }, .{});
    try testing.expect(ui.focused(a));
    try finish(&harness);
    _ = try step(&harness, .{ .pointer = .{ 10, 10 } }, .{});
    try finish(&harness);
    ui = try step(&harness, .{ .pointer = .{ 500, 500 }, .buttons = support.primaryDown() }, .{});
    try testing.expect(!ui.focused(a));
    try finish(&harness);
}

test "tab and shift-tab move focus in declaration order, wrapping" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try step(&harness, .{}, .{});
    try finish(&harness);
    const tab = [_]zui.Key{.tab};
    const expected = [_]zui.Id{ a, b, a };
    for (expected) |expected_focus| {
        const ui = try step(&harness, .{ .keys_pressed = &tab }, .{});
        try testing.expect(ui.focused(expected_focus));
        try finish(&harness);
    }
    const ui = try step(&harness, .{ .keys_pressed = &tab, .modifiers = .{ .shift = true } }, .{});
    try testing.expect(ui.focused(b));
    try finish(&harness);
}

test "a focus scope keeps tab inside it" {
    try expectFocusScopeHoldsTab(true);
}

test "a focus scope keeps tab inside it when it is not floating" {
    try expectFocusScopeHoldsTab(false);
}

fn expectFocusScopeHoldsTab(floating: bool) !void {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ok: zui.Id = .of("dialog_ok");
    const cancel: zui.Id = .of("dialog_cancel");
    const tab = [_]zui.Key{.tab};
    var focus_sequence: [4]u64 = undefined;
    for (0..5) |frame_number| {
        const ui = harness.beginWith(.{ .keys_pressed = if (frame_number == 0) &.{} else &tab });
        if (frame_number == 0) ui.requestFocus(ok);
        buttons(ui, .{});
        ui.open(.{ .focus_scope = true, .floating = if (floating) .{ .attach_to = .root } else null });
        ui.box(.{ .id = ok, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(10), .height = .fixed(10) } } });
        ui.box(.{ .id = cancel, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(10), .height = .fixed(10) } } });
        ui.close();
        if (frame_number > 0) focus_sequence[frame_number - 1] = if (ui.focused(ok)) ok.hash else if (ui.focused(cancel)) cancel.hash else 0;
        try finish(&harness);
    }
    // Frame 1 applies the requested focus and then tabs once.
    try testing.expectEqual([4]u64{ cancel.hash, ok.hash, cancel.hash, ok.hash }, focus_sequence);
}

test "enter or space on the focused element counts as a click" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = try step(&harness, .{}, .{});
    ui.requestFocus(b);
    try finish(&harness);
    ui = try step(&harness, .{}, .{});
    try testing.expect(ui.focused(b));
    try testing.expectEqual(zui.WidgetState.idle, ui.widgetState(b));
    try finish(&harness);
    for ([_]zui.Key{ .enter, .numpad_enter, .space }) |key| {
        ui = try step(&harness, .{ .keys_pressed = &.{key} }, .{});
        try testing.expect(ui.clicked(b));
        try testing.expectEqual(zui.WidgetState.focused, ui.widgetState(b));
        try finish(&harness);
    }
}

test "the keypad's Enter is also a press of Enter, alone and in a chord, and Enter is not a press of the keypad's" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = harness.beginEvents(&.{.{ .key_down = .{ .key = .numpad_enter, .modifiers = .{ .control = true, .num_lock = true }, .at = .zero } }});
    try testing.expect(ui.keyPressed(.enter) and ui.keyPressed(.numpad_enter));
    try testing.expect(ui.chordPressed(.{ .key = .enter, .modifiers = .{ .control = true } }));
    try testing.expect(!ui.chordPressed(.{ .key = .enter }));
    _ = try harness.end();

    ui = harness.beginEvents(&.{.{ .key_down = .{ .key = .enter, .at = .zero } }});
    try testing.expect(ui.keyPressed(.enter) and !ui.keyPressed(.numpad_enter));
    _ = try harness.end();
}

test "focus is dropped when its element disappears" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = try step(&harness, .{}, .{});
    ui.requestFocus(a);
    try finish(&harness);
    ui = harness.beginWith(.{});
    try testing.expect(ui.focused(a));
    try finish(&harness);
    ui = try step(&harness, .{}, .{});
    try testing.expect(!ui.focused(a));
    try finish(&harness);
}

test "an element that is no longer declared has no rect" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try step(&harness, .{}, .{});
    try finish(&harness);
    var ui = harness.beginWith(.{});
    try testing.expect(ui.rectOf(a) != null);
    try finish(&harness);
    ui = harness.beginWith(.{});
    try testing.expect(ui.rectOf(a) == null);
    try finish(&harness);
}

test "rectOf and pointerLocal describe the previous frame" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try step(&harness, .{}, .{});
    try finish(&harness);
    const ui = try step(&harness, .{ .pointer = .{ 130, 25 } }, .{});
    try testing.expectEqual(zui.Rect{ .x = 100, .y = 0, .width = 100, .height = 40 }, ui.rectOf(b).?);
    try testing.expectEqual([2]f32{ 30, 25 }, ui.pointerLocal(b).?);
    try testing.expectEqual(@as(?zui.Rect, null), ui.rectOf(.of("never_declared")));
    try finish(&harness);
}

test "key presses and typed text are copied for the frame" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var typed = "hi".*;
    const ui = harness.beginWith(.{ .keys_pressed = &.{ .escape, .left }, .text = &typed, .modifiers = .{ .control = true } });
    typed = "xx".*;
    try testing.expect(ui.keyPressed(.escape));
    try testing.expect(!ui.keyPressed(.tab));
    try testing.expectEqualStrings("hi", ui.typedText());
    try testing.expectEqual(@as(usize, 2), ui.keyEvents().len);
    try testing.expect(ui.keyEvents()[1].modifiers.control);
    try finish(&harness);
}

test "state persists while used and is evicted after its time to live" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const Expanded = struct { open: bool };
    var ui = harness.begin();
    ui.state(.of("panel"), Expanded).open = true;
    try finish(&harness);

    ui = harness.begin();
    try testing.expect(ui.state(.of("panel"), Expanded).open);
    try finish(&harness);

    for (0..3) |_| {
        _ = harness.begin();
        try finish(&harness);
    }
    ui = harness.begin();
    try testing.expectEqual(@as(?*Expanded, null), ui.stateIfPresent(.of("panel"), Expanded));
    try finish(&harness);
}

test "a full state table hands out scratch memory and reports it" {
    const SmallStateUi = zui.Context(.{ .limits = .{ .max_elements = 16, .state_slots = 2 } });
    var ui = try SmallStateUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    const Counter = struct { count: u32 };
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } } });
    ui.state(.of("one"), Counter).count = 1;
    ui.state(.of("two"), Counter).count = 2;
    ui.state(.of("three"), Counter).count = 3;
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectError(error.CapacityExceeded, frame.diagnostics.check());
    try testing.expect(frame.diagnostics.exceeded.contains(.state_slots));
}

fn declareButtons(harness: *Harness, events: []const zui.Event) !*Ui {
    const ui = harness.beginEvents(events);
    buttons(ui, .{});
    return ui;
}

test "a press and a release inside one frame is a click" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    const pointer = support.mouse(.{ 10, 10 });
    const ui = try declareButtons(&harness, &.{
        .{ .pointer_down = .{ .pointer = pointer } },
        .{ .pointer_up = .{ .pointer = pointer } },
    });
    try testing.expect(ui.clicked(a));
    try testing.expect(!ui.pressed(a));
    try finish(&harness);
}

test "a release then a new touch in one frame are handled in that order" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    _ = try declareButtons(&harness, &.{.{ .pointer_down = .{ .pointer = support.touch(1, .{ 10, 10 }) } }});
    try finish(&harness);
    const ui = try declareButtons(&harness, &.{
        .{ .pointer_up = .{ .pointer = support.touch(1, .{ 10, 10 }) } },
        .{ .pointer_down = .{ .pointer = support.touch(2, .{ 150, 10 }) } },
    });
    try testing.expect(ui.clicked(a));
    try testing.expect(ui.pressed(b));
    try testing.expect(!ui.pressed(a));
    try finish(&harness);
}

test "two pointers press two buttons at once" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    var ui = try declareButtons(&harness, &.{
        .{ .pointer_down = .{ .pointer = support.touch(1, .{ 10, 10 }) } },
        .{ .pointer_down = .{ .pointer = support.touch(2, .{ 150, 10 }) } },
    });
    try testing.expect(ui.pressed(a));
    try testing.expect(ui.pressed(b));
    try testing.expectEqual([2]f32{ 10, 10 }, ui.primaryPointer().?.position);
    try finish(&harness);

    ui = try declareButtons(&harness, &.{
        .{ .pointer_up = .{ .pointer = support.touch(1, .{ 10, 10 }) } },
        .{ .pointer_up = .{ .pointer = support.touch(2, .{ 150, 10 }) } },
    });
    try testing.expect(ui.clicked(a));
    try testing.expect(ui.clicked(b));
    try testing.expectEqual([2]f32{ 10, 10 }, ui.primaryPointer().?.position); // lifted, still readable this frame
    try finish(&harness);
}

test "the last press is what pressed last, a key or a pointer of its kind, until the next" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var pen = support.touch(3, .{ 10, 10 });
    pen.kind = .pen;
    const presses = [_]struct { event: zui.Event, device: zui.PressDevice }{
        .{ .event = .{ .pointer_down = .{ .pointer = support.touch(1, .{ 10, 10 }) } }, .device = .touch },
        .{ .event = .{ .key_down = .{ .key = .enter, .at = .zero } }, .device = .keyboard },
        .{ .event = .{ .pointer_down = .{ .pointer = support.mouse(.{ 10, 10 }), .button = .secondary } }, .device = .mouse },
        .{ .event = .{ .pointer_down = .{ .pointer = pen } }, .device = .pen },
    };
    var ui = try declareButtons(&harness, &.{});
    try testing.expectEqual(@as(?zui.PressDevice, null), ui.lastPressDevice());
    try finish(&harness);
    for (presses) |press| {
        ui = try declareButtons(&harness, &.{press.event});
        try testing.expectEqual(@as(?zui.PressDevice, press.device), ui.lastPressDevice());
        try finish(&harness);
        ui = try declareButtons(&harness, &.{});
        try testing.expectEqual(@as(?zui.PressDevice, press.device), ui.lastPressDevice());
        try finish(&harness);
    }
}

test "touch never hovers" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    const ui = try declareButtons(&harness, &.{.{ .pointer_down = .{ .pointer = support.touch(1, .{ 10, 10 }) } }});
    try testing.expect(ui.pressed(a));
    try testing.expect(!ui.hovered(a));
    try finish(&harness);
}

test "moves coalesce: only where a pointer ends up is hit-tested" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    var moves: [133]zui.Event = undefined;
    for (&moves, 0..) |*event, index| {
        const x: f32 = if (index == moves.len - 1) 150 else @floatFromInt(index % 100);
        event.* = .{ .pointer_move = .{ .pointer = support.mouse(.{ x, 10 }) } };
    }
    const ui = try declareButtons(&harness, &moves);
    try testing.expect(!ui.hovered(a));
    try testing.expect(ui.hovered(b));
    try finish(&harness);
}

test "chords match the modifiers held at the key" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.beginEvents(&.{
        .{ .key_down = .{ .key = .s, .modifiers = .{ .control = true }, .at = .zero } },
        .{ .key_down = .{ .key = .z, .at = .zero } },
    });
    try testing.expect(ui.chordPressed(.{ .key = .s, .modifiers = .{ .control = true } }));
    try testing.expect(!ui.chordPressed(.{ .key = .s }));
    try testing.expect(!ui.chordPressed(.{ .key = .z, .modifiers = .{ .control = true } }));
    try testing.expect(ui.keyPressed(.z));
    try finish(&harness);
}

test "a chord ignores the locks that are on" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.beginEvents(&.{.{ .key_down = .{ .key = .s, .modifiers = .{ .control = true, .caps_lock = true, .num_lock = true }, .at = .zero } }});
    try testing.expect(ui.chordPressed(.{ .key = .s, .modifiers = .{ .control = true } }));
    try testing.expect(!ui.chordPressed(.{ .key = .s, .modifiers = .{ .control = true, .alt = true } }));
    try finish(&harness);
}

test "a standard pad's D-pad moves focus and its south button clicks, once for each press" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const pad: zui.GamepadId = @enumFromInt(2);
    _ = try step(&harness, .{}, .{});
    try finish(&harness);
    var ui = harness.beginEvents(&.{
        .{ .gamepad = .{ .pad = pad, .change = .{ .connected = .{ .standard = true, .rumble = false } }, .at = .zero } },
        .{ .key_down = .{ .key = .tab, .at = .zero } },
        .{ .gamepad = .{ .pad = pad, .change = .{ .button = .{ .button = .south, .value = 1 } }, .at = .zero } },
        .{ .gamepad = .{ .pad = pad, .change = .{ .button = .{ .button = .south, .value = 0.9 } }, .at = .zero } },
    });
    buttons(ui, .{});
    try testing.expectEqual(@as(usize, 3), ui.gamepadEvents().len);
    try testing.expect(ui.clicked(a));
    try testing.expectEqual(@as(u8, 1), ui.click(a).?.count);
    try testing.expectEqual(@as(usize, 2), ui.keyEvents().len);
    try finish(&harness);

    ui = harness.beginEvents(&.{
        .{ .gamepad = .{ .pad = pad, .change = .{ .button = .{ .button = .south, .value = 0 } }, .at = .zero } },
        .{ .gamepad = .{ .pad = pad, .change = .{ .button = .{ .button = .dpad_right, .value = 1 } }, .at = .zero } },
    });
    buttons(ui, .{});
    try testing.expect(!ui.clicked(a));
    try testing.expect(ui.keyPressed(.right));
    try finish(&harness);

    ui = harness.beginEvents(&.{
        .{ .gamepad = .{ .pad = @enumFromInt(3), .change = .{ .connected = .{ .standard = false, .rumble = false } }, .at = .zero } },
        .{ .gamepad = .{ .pad = @enumFromInt(3), .change = .{ .button = .{ .button = .dpad_up, .value = 1 } }, .at = .zero } },
    });
    buttons(ui, .{});
    try testing.expect(!ui.keyPressed(.up));
    try testing.expectEqual(@as(usize, 2), ui.gamepadEvents().len);
    try finish(&harness);
}

test "the OS's touchpad gestures are reported for the frame that carries them" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = harness.beginEvents(&.{.{ .os_gesture = .{ .kind = .swipe, .phase = .ended, .position = .{ 5, 5 }, .fingers = 3, .translation = .{ -40, 0 }, .at = .zero } }});
    try testing.expectEqual(@as(usize, 1), ui.osGestures().len);
    try testing.expectEqual(@as(u8, 3), ui.osGestures()[0].fingers);
    try finish(&harness);
    ui = harness.begin();
    try testing.expectEqual(@as(usize, 0), ui.osGestures().len);
    try finish(&harness);
}

test "a key's physical position is matched whatever the layout made of it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.beginEvents(&.{.{ .key_down = .{ .key = .z, .physical = .key_w, .at = .zero } }});
    try testing.expect(ui.physicalKeyPressed(.key_w));
    try testing.expect(!ui.physicalKeyPressed(.key_z));
    try testing.expect(ui.keyPressed(.z));
    try testing.expectEqual(@as(u16, 0x1a), @intFromEnum(zui.PhysicalKey.key_w));
    try finish(&harness);
}

test "a click of any button reports the button, the modifiers held at its press and the pointer's kind" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);

    var pressed = support.mouse(.{ 10, 10 });
    pressed.modifiers = .{ .control = true };
    var ui = try declareButtons(&harness, &.{
        .{ .pointer_down = .{ .pointer = pressed, .button = .secondary } },
        .{ .pointer_up = .{ .pointer = support.mouse(.{ 10, 10 }), .button = .secondary } },
    });
    try testing.expectEqual(zui.Click{ .button = .secondary, .modifiers = .{ .control = true } }, ui.click(a).?);
    try testing.expect(!ui.clicked(a));
    try testing.expect(ui.contextRequested(a));
    try testing.expectEqual(null, ui.click(b));
    try finish(&harness);

    var pen = support.mouse(.{ 150, 10 });
    pen.kind = .pen;
    pen.modifiers = .{ .shift = true };
    ui = try declareButtons(&harness, &.{
        .{ .pointer_down = .{ .pointer = pen, .button = .middle } },
        .{ .pointer_up = .{ .pointer = pen, .button = .middle } },
        .{ .pointer_down = .{ .pointer = pen } },
        .{ .pointer_up = .{ .pointer = pen } },
    });
    try testing.expectEqual(zui.Click{ .modifiers = .{ .shift = true }, .kind = .pen }, ui.click(b).?);
    try testing.expect(ui.clicked(b));
    try testing.expectEqual(null, ui.click(a));
    try finish(&harness);
}

test "a middle press released on another element is not a click" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    const ui = try declareButtons(&harness, &.{
        .{ .pointer_down = .{ .pointer = support.mouse(.{ 10, 10 }), .button = .middle } },
        .{ .pointer_up = .{ .pointer = support.mouse(.{ 150, 10 }), .button = .middle } },
    });
    try testing.expectEqual(null, ui.click(a));
    try testing.expectEqual(null, ui.click(b));
    try finish(&harness);
}

test "a second click within the double-click interval and distance counts on" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    const Click = struct { at_ms: u64, position: [2]f32, count: u8 };
    const clicks = [_]Click{
        .{ .at_ms = 100, .position = .{ 10, 10 }, .count = 1 },
        .{ .at_ms = 300, .position = .{ 14, 12 }, .count = 2 },
        .{ .at_ms = 500, .position = .{ 14, 12 }, .count = 3 },
        .{ .at_ms = 900, .position = .{ 14, 12 }, .count = 1 },
        .{ .at_ms = 1000, .position = .{ 40, 12 }, .count = 1 },
    };
    for (clicks) |expected| {
        var pointer = support.mouse(expected.position);
        pointer.at = .fromNanoseconds(expected.at_ms * std.time.ns_per_ms);
        const ui = try declareButtons(&harness, &.{
            .{ .pointer_down = .{ .pointer = pointer } },
            .{ .pointer_up = .{ .pointer = pointer } },
        });
        try testing.expectEqual(expected.count, ui.click(a).?.count);
        try finish(&harness);
    }

    var pointer = support.mouse(.{ 40, 12 });
    pointer.at = .fromNanoseconds(1700 * std.time.ns_per_ms);
    const ui = try declareButtons(&harness, &.{
        .{ .environment = .{ .double_click_seconds = 1 } },
        .{ .pointer_down = .{ .pointer = pointer } },
        .{ .pointer_up = .{ .pointer = pointer } },
    });
    try testing.expectEqual(@as(u8, 2), ui.click(a).?.count);
    try finish(&harness);
}

test "each click and each element acted on says whose events acted" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    const on_a = support.mouse(.{ 10, 10 });
    const on_b = support.mouse(.{ 150, 10 });
    const events = [_]zui.Event{
        .{ .pointer_down = .{ .pointer = on_a } },
        .{ .pointer_up = .{ .pointer = on_a } },
        .{ .pointer_down = .{ .pointer = on_b } },
        .{ .pointer_up = .{ .pointer = on_b } },
        .{ .text = "typed" },
    };
    harness.now = harness.now.addNanoseconds(support.frame_interval_ns);
    harness.ui.beginFrame(&.{ .params = .{ .now = harness.now, .viewport = .{ 800, 600 } }, .events = &events, .origin_starts = .{ .application = 2, .agent = 4 } });
    const ui = &harness.ui;
    buttons(ui, .{});
    try testing.expectEqual(zui.EventOrigin.host, ui.click(a).?.origin);
    try testing.expectEqual(zui.EventOrigin.application, ui.click(b).?.origin);
    try testing.expectEqual(zui.EventOrigins.initOne(.host), ui.inputOrigins(a));
    try testing.expectEqual(zui.EventOrigins.initMany(&.{ .application, .agent }), ui.inputOrigins(b));
    try testing.expectEqual(zui.EventOrigins.initEmpty(), ui.inputOrigins(.of("elsewhere")));
    try finish(&harness);

    _ = try declareButtons(&harness, &.{});
    try testing.expectEqual(zui.EventOrigins.initEmpty(), harness.ui.inputOrigins(b));
    try finish(&harness);
}

test "Enter clicks the focused element with the key's modifiers" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    harness.ui.requestFocus(b);
    _ = try declareButtons(&harness, &.{});
    try finish(&harness);
    const ui = try declareButtons(&harness, &.{.{ .key_down = .{ .key = .enter, .modifiers = .{ .shift = true }, .at = .zero } }});
    try testing.expectEqual(zui.Click{ .modifiers = .{ .shift = true } }, ui.click(b).?);
    try testing.expect(ui.clicked(b));
    try finish(&harness);
}

test "events and contacts beyond their limits are dropped and reported" {
    const SmallInputUi = zui.Context(.{ .limits = .{ .max_elements = 16, .max_events_per_frame = 2, .max_input_contacts = 1, .max_text_input_bytes = 4 } });
    var ui = try SmallInputUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } }, .events = &.{
        .{ .text = "abc" },
        .{ .text = "def" },
        .{ .text = "ghi" },
    } });
    try testing.expectEqualStrings("abcd", ui.typedText());
    var frame = ui.endFrame();
    try testing.expect(frame.diagnostics.exceeded.contains(.max_events_per_frame));
    try testing.expectEqual(@as(u32, 3), frame.diagnostics.needed.get(.max_events_per_frame));
    try testing.expect(frame.diagnostics.exceeded.contains(.max_text_input_bytes));
    try testing.expectEqual(@as(u32, 6), frame.diagnostics.needed.get(.max_text_input_bytes));
    ui.release(frame);

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } }, .events = &.{
        .{ .pointer_down = .{ .pointer = support.touch(1, .{ 1, 1 }) } },
        .{ .pointer_down = .{ .pointer = support.touch(2, .{ 2, 2 }) } },
    } });
    try testing.expectEqual([2]f32{ 1, 1 }, ui.primaryPointer().?.position);
    frame = ui.endFrame();
    try testing.expect(frame.diagnostics.exceeded.contains(.max_input_contacts));
    ui.release(frame);
}

fn cursorScene(ui: *Ui) void {
    ui.open(.{ .id = .of("toolbar"), .interactive = true, .cursor = .move });
    ui.box(.{ .id = a, .interactive = true, .cursor = .pointer, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    ui.box(.{ .id = b, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    ui.close();
    ui.box(.{ .id = .of("label"), .cursor = .text, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
}

fn cursorAt(harness: *Harness, pointer: ?[2]f32) !zui.Cursor {
    cursorScene(harness.beginWith(.{ .pointer = pointer }));
    return (try harness.end()).requests().cursor;
}

test "the cursor request follows hover to the innermost element that sets one" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    try testing.expectEqual(zui.Cursor.default, try cursorAt(&harness, .{ 10, 10 }));
    try testing.expectEqual(zui.Cursor.pointer, try cursorAt(&harness, .{ 10, 10 }));
    try testing.expectEqual(zui.Cursor.move, try cursorAt(&harness, .{ 150, 10 }));
    try testing.expectEqual(zui.Cursor.default, try cursorAt(&harness, .{ 10, 50 }));
    try testing.expectEqual(zui.Cursor.default, try cursorAt(&harness, null));
}

test "a touch never changes the cursor" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    cursorScene(harness.begin());
    _ = try harness.end();
    const press: zui.Event = .{ .pointer_down = .{ .pointer = support.touch(1, .{ 10, 10 }) } };
    cursorScene(harness.beginEvents(&.{press}));
    try testing.expectEqual(zui.Cursor.default, (try harness.end()).requests().cursor);
}

/// A row of parts 100×40, then a map 200×40 with a 50×40 marker at its
/// left, a node 50×40 inside it whose recognizer claims every press, and
/// nothing past 700.
const HeldScene = struct {
    const card: zui.Id = .of("card");
    const map: zui.Id = .of("map");
    const node: zui.Id = .of("node");

    card_declared: bool = true,
    card_cursor: zui.Cursor = .grab,

    fn declare(scene: HeldScene, ui: *Ui) void {
        const part = support.fixedLayout(100, 40);
        ui.open(.{ .layout = .{ .direction = .left_to_right } });
        ui.open(.{ .id = .of("row"), .interactive = true, .cursor = .help, .layout = .{ .direction = .left_to_right } });
        if (scene.card_declared) {
            ui.open(.{ .id = card, .gestures = .{ .drag = true }, .cursor = scene.card_cursor, .layout = part });
            ui.box(.{ .id = .of("card's handle"), .interactive = true, .layout = support.fixedLayout(20, 40) });
            ui.close();
        } else ui.box(.{ .layout = part });
        ui.box(.{ .id = .of("button"), .interactive = true, .cursor = .text, .layout = part });
        ui.box(.{ .id = .of("slider"), .gestures = .{ .pan = .horizontal }, .cursor = .pointer, .layout = part });
        ui.box(.{ .id = .of("divider"), .focusable = true, .cursor = .resize_horizontal, .layout = part });
        ui.close();
        ui.box(.{ .id = .of("plain"), .interactive = true, .layout = part });
        ui.open(.{ .id = map, .gestures = .{ .pan = .both }, .cursor = .grab, .layout = .{ .direction = .left_to_right, .sizing = support.fixedSizing(200, 40) } });
        ui.box(.{ .id = .of("marker"), .interactive = true, .cursor = .pointer, .layout = support.fixedLayout(50, 40) });
        ui.open(.{ .id = node, .gestures = .{ .custom = true }, .cursor = .crosshair, .layout = support.fixedLayout(50, 40) });
        ui.box(.{ .id = .of("node's port"), .interactive = true, .cursor = .pointer, .layout = support.fixedLayout(10, 40) });
        ui.close();
        ui.close();
        ui.close();
        var events = ui.pointerEvents(node);
        while (events.next()) |event| if (event == .pointer_down) ui.claim(event.pointer_down.pointer.id);
    }

    fn cursorAfter(scene: HeldScene, harness: *Harness, events: []const zui.Event) !zui.Cursor {
        scene.declare(harness.beginEvents(events));
        return (try harness.end()).requests().cursor;
    }
};

fn mouseDown(x: f32) zui.Event {
    return .{ .pointer_down = .{ .pointer = support.mouse(.{ x, 10 }) } };
}

fn mouseMove(x: f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = support.mouse(.{ x, 10 }) } };
}

fn mouseUp(x: f32) zui.Event {
    return .{ .pointer_up = .{ .pointer = support.mouse(.{ x, 10 }) } };
}

const over_card = 50;
const over_button = 150;
const over_slider = 250;
const over_divider = 350;
const over_plain = 450;
const over_marker = 520;
const over_map = 650;
const over_nothing = 750;

test "an open hand closes at the press and stays closed wherever the drag goes, until the release" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const scene: HeldScene = .{};

    _ = try scene.cursorAfter(&harness, &.{});
    try testing.expectEqual(zui.Cursor.grab, try scene.cursorAfter(&harness, &.{mouseMove(over_card)}));
    try testing.expectEqual(zui.Cursor.grabbing, try scene.cursorAfter(&harness, &.{mouseDown(over_card)}));
    for ([_]f32{ over_card + 2, over_button, over_nothing, over_button }) |x| {
        try testing.expectEqual(zui.Cursor.grabbing, try scene.cursorAfter(&harness, &.{mouseMove(x)}));
    }
    try testing.expectEqual(zui.Cursor.grabbing, try scene.cursorAfter(&harness, &.{.{ .pointer_leave = .mouse }}));
    try testing.expectEqual(zui.Cursor.text, try scene.cursorAfter(&harness, &.{mouseUp(over_button)}));
    try testing.expectEqual(zui.Cursor.grab, try scene.cursorAfter(&harness, &.{mouseMove(over_card)}));
}

test "a held slider and a held divider keep their own cursors away from them" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const scene: HeldScene = .{};

    _ = try scene.cursorAfter(&harness, &.{});
    const Held = struct { from: f32, cursor: zui.Cursor };
    for ([_]Held{ .{ .from = over_slider, .cursor = .pointer }, .{ .from = over_divider, .cursor = .resize_horizontal } }) |held| {
        try testing.expectEqual(held.cursor, try scene.cursorAfter(&harness, &.{mouseDown(held.from)}));
        for ([_]f32{ held.from + 10, over_button, over_card, over_nothing }) |x| {
            try testing.expectEqual(held.cursor, try scene.cursorAfter(&harness, &.{mouseMove(x)}));
        }
        try testing.expectEqual(zui.Cursor.default, try scene.cursorAfter(&harness, &.{mouseUp(over_nothing)}));
    }
}

test "the cursor of a held element stays when the element is no longer declared" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try (HeldScene{}).cursorAfter(&harness, &.{});
    _ = try (HeldScene{}).cursorAfter(&harness, &.{mouseDown(over_card)});
    const without_card: HeldScene = .{ .card_declared = false };
    for ([_]f32{ over_button, over_nothing, over_card }) |x| {
        try testing.expectEqual(zui.Cursor.grabbing, try without_card.cursorAfter(&harness, &.{mouseMove(x)}));
    }
    try testing.expectEqual(zui.Cursor.text, try without_card.cursorAfter(&harness, &.{mouseUp(over_button)}));
}

test "a held element without a cursor takes the nearest around it that has one, and follows a change of it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const over_handle = 10;

    _ = try (HeldScene{}).cursorAfter(&harness, &.{});
    try testing.expectEqual(zui.Cursor.grabbing, try (HeldScene{}).cursorAfter(&harness, &.{mouseDown(over_handle)}));
    try testing.expectEqual(zui.Cursor.crosshair, try (HeldScene{ .card_cursor = .crosshair }).cursorAfter(&harness, &.{mouseMove(over_button)}));
    _ = try (HeldScene{}).cursorAfter(&harness, &.{mouseUp(over_button)});

    try testing.expectEqual(zui.Cursor.default, try (HeldScene{}).cursorAfter(&harness, &.{mouseDown(over_plain)}));
    try testing.expectEqual(zui.Cursor.default, try (HeldScene{}).cursorAfter(&harness, &.{mouseMove(over_button)}));
}

test "the cursor goes to what takes the pointer: a pan's owner, or a recognizer that claims it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const scene: HeldScene = .{};
    const over_port = 555;

    _ = try scene.cursorAfter(&harness, &.{});
    try testing.expectEqual(zui.Cursor.pointer, try scene.cursorAfter(&harness, &.{mouseDown(over_marker)}));
    try testing.expectEqual(zui.Cursor.grabbing, try scene.cursorAfter(&harness, &.{mouseMove(over_marker + 20)}));
    try testing.expectEqual(zui.Cursor.grabbing, try scene.cursorAfter(&harness, &.{mouseMove(over_button)}));
    _ = try scene.cursorAfter(&harness, &.{mouseUp(over_nothing)});

    try testing.expectEqual(zui.Cursor.pointer, try scene.cursorAfter(&harness, &.{mouseDown(over_port)}));
    try testing.expectEqual(zui.Cursor.crosshair, try scene.cursorAfter(&harness, &.{mouseMove(over_button)}));
    _ = try scene.cursorAfter(&harness, &.{mouseUp(over_nothing)});
}

test "another button holds what it pressed, whatever the primary button panned before" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const scene: HeldScene = .{};

    _ = try scene.cursorAfter(&harness, &.{});
    _ = try scene.cursorAfter(&harness, &.{ mouseDown(over_map), mouseMove(over_map + 20), mouseUp(over_map + 20) });
    const secondary_down: zui.Event = .{ .pointer_down = .{ .pointer = support.mouse(.{ over_marker, 10 }), .button = .secondary } };
    try testing.expectEqual(zui.Cursor.pointer, try scene.cursorAfter(&harness, &.{secondary_down}));
    try testing.expectEqual(zui.Cursor.pointer, try scene.cursorAfter(&harness, &.{mouseMove(over_button)}));
    const secondary_up: zui.Event = .{ .pointer_up = .{ .pointer = support.mouse(.{ over_button, 10 }), .button = .secondary } };
    try testing.expectEqual(zui.Cursor.text, try scene.cursorAfter(&harness, &.{secondary_up}));
}

test "a press on nothing, or one Escape cancelled, holds nothing, so the cursor follows the hover" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const scene: HeldScene = .{};

    _ = try scene.cursorAfter(&harness, &.{});
    _ = try scene.cursorAfter(&harness, &.{mouseDown(over_nothing)});
    try testing.expectEqual(zui.Cursor.text, try scene.cursorAfter(&harness, &.{mouseMove(over_button)}));
    _ = try scene.cursorAfter(&harness, &.{mouseUp(over_button)});

    _ = try scene.cursorAfter(&harness, &.{mouseDown(over_divider)});
    _ = try scene.cursorAfter(&harness, &.{.{ .key_down = .{ .key = .escape, .at = .zero } }});
    try testing.expectEqual(zui.Cursor.text, try scene.cursorAfter(&harness, &.{mouseMove(over_button)}));
}

test "a held touch never changes the cursor" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    const scene: HeldScene = .{};

    _ = try scene.cursorAfter(&harness, &.{});
    try testing.expectEqual(zui.Cursor.default, try scene.cursorAfter(&harness, &.{.{ .pointer_down = .{ .pointer = support.touch(1, .{ over_card, 10 }) } }}));
    try testing.expectEqual(zui.Cursor.default, try scene.cursorAfter(&harness, &.{.{ .pointer_move = .{ .pointer = support.touch(1, .{ over_button, 10 }) } }}));
}

test "environment events change only the settings they name, and the change lasts" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = harness.begin();
    try testing.expectEqual(zui.Environment{}, ui.environment().*);
    _ = try harness.end();

    ui = harness.beginEvents(&.{
        .{ .environment = .{ .theme = .dark } },
        .{ .environment = .{ .reduced_motion = true } },
    });
    try testing.expectEqual(zui.Environment.Theme.dark, ui.environment().theme);
    _ = try harness.end();

    ui = harness.begin();
    try testing.expectEqual(zui.Environment{ .theme = .dark, .reduced_motion = true }, ui.environment().*);
    _ = try harness.end();
}

test "lifecycle events are reported for the frame that carries them" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = harness.beginEvents(&.{ .{ .lifecycle = .@"suspend" }, .{ .lifecycle = .background }, .{ .lifecycle = .terminate_requested } });
    try testing.expectEqual(zui.LifecycleSet.initMany(&.{ .@"suspend", .background, .terminate_requested }), ui.lifecycle());
    _ = try harness.end();

    ui = harness.begin();
    try testing.expectEqual(zui.LifecycleSet.initEmpty(), ui.lifecycle());
    _ = try harness.end();
}

test "dropped data is copied for the frame by kind, and items beyond the limit are dropped whole" {
    const SmallDropUi = zui.Context(.{ .limits = .{ .max_elements = 16, .max_dropped_path_bytes = 16 } });
    var ui = try SmallDropUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    var host_items = "\x00/a\x00\x02note\x00\x03https://example.com\x00".*;
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } }, .events = &.{
        .{ .data_dropped = .{ .position = .{ 1, 2 }, .items = &host_items, .at = .zero } },
    } });
    host_items = @splat('x');
    const drops = ui.dataDropped();
    try testing.expectEqual(@as(usize, 1), drops.len);
    try testing.expectEqual([2]f32{ 1, 2 }, drops[0].position);
    var items = drops[0].iterator();
    const path = items.next().?;
    try testing.expectEqual(zui.DataKind.path, path.kind);
    try testing.expectEqualStrings("/a", path.bytes);
    const note = items.next().?;
    try testing.expectEqual(zui.DataKind.text, note.kind);
    try testing.expectEqualStrings("note", note.bytes);
    try testing.expectEqual(@as(?zui.DataItem, null), items.next());
    var frame = ui.endFrame();
    try testing.expect(frame.diagnostics.exceeded.contains(.max_dropped_path_bytes));
    try testing.expectEqual(@as(u32, host_items.len), frame.diagnostics.needed.get(.max_dropped_path_bytes));
    ui.release(frame);

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } } });
    try testing.expectEqual(@as(usize, 0), ui.dataDropped().len);
    frame = ui.endFrame();
    try testing.expect(frame.diagnostics.ok());
    ui.release(frame);
}

fn editable(ui: *Ui) void {
    const field: zui.Id = .of("field");
    ui.open(.{ .id = field, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) }, .padding = .{ .left = 30, .top = 12 } } });
    ui.box(.{ .id = field.child("caret"), .layout = .{ .sizing = .{ .width = .fixed(2), .height = .fixed(16) } } });
    ui.close();
    ui.requestTextInput(.{ .editable = field, .caret = field.child("caret") });
}

test "text input is requested at the caret only while its editable is focused" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    editable(harness.begin());
    try testing.expectEqual(@as(?zui.TextInputSession, null), (try harness.end()).requests().text_input);

    editable(harness.beginWith(.{ .pointer = .{ 10, 10 }, .buttons = support.primaryDown() }));
    const requested = (try harness.end()).requests().text_input orelse return error.NoTextInputRequested;
    try testing.expectEqual(zui.Rect{ .x = 30, .y = 12, .width = 2, .height = 16 }, requested.caret);

    editable(harness.beginWith(.{ .pointer = .{ 10, 10 } }));
    try testing.expect((try harness.end()).requests().text_input != null);

    editable(harness.beginWith(.{ .pointer = .{ 300, 300 }, .buttons = support.primaryDown() }));
    try testing.expectEqual(@as(?zui.TextInputSession, null), (try harness.end()).requests().text_input);
}

const session_field: zui.Id = .of("session field");

fn sessionField(ui: *Ui, request: zui.TextInputRequest) void {
    ui.box(.{ .id = session_field, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    var with_ids = request;
    with_ids.editable = session_field;
    with_ids.caret = session_field;
    ui.requestTextInput(with_ids);
}

fn focusSessionField(harness: *Harness) !void {
    sessionField(harness.begin(), .{ .editable = .none, .caret = .none });
    _ = try harness.end();
    const ui = harness.begin();
    ui.requestFocus(session_field);
    sessionField(ui, .{ .editable = .none, .caret = .none });
    _ = try harness.end();
}

test "a text-input session carries the field's text around its selection, its purpose and its bounds" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    try focusSessionField(&harness);

    var draft = "hello there".*;
    sessionField(harness.begin(), .{ .editable = .none, .caret = .none, .text = &draft, .selection = .{ 5, 11 }, .composing = .{ 0, 5 }, .revision = 4, .purpose = .email, .enter = .send });
    draft = @splat('x');
    const session = (try harness.end()).requests().text_input orelse return error.NoTextInputRequested;
    try testing.expectEqual(session_field.hash, session.field);
    try testing.expectEqualStrings("hello there", session.surrounding);
    try testing.expectEqual(@as(u32, 0), session.surrounding_start);
    try testing.expectEqual([2]u32{ 5, 11 }, session.selection);
    try testing.expectEqual(@as(?[2]u32, .{ 0, 5 }), session.composing);
    try testing.expectEqual(@as(u32, 4), session.revision);
    try testing.expectEqual(zui.TextPurpose.email, session.purpose);
    try testing.expectEqual(zui.EnterKey.send, session.enter);
    try testing.expectEqual(zui.Rect{ .width = 100, .height = 40 }, session.bounds);

    sessionField(harness.begin(), .{ .editable = .none, .caret = .none, .text = "1234", .selection = .{ 4, 4 }, .purpose = .pin });
    const concealed = (try harness.end()).requests().text_input.?;
    try testing.expect(concealed.hints.concealed);
    try testing.expectEqualStrings("", concealed.surrounding);
}

test "a session sends the text around the selection, cut at characters, when the field holds more than it carries" {
    const capacity = zui.TextInputSession.surrounding_capacity;
    const text = "é" ** capacity;
    const range = zui.TextInputSession.surroundingRange(text, .{ capacity, capacity });
    try testing.expect(range[1] - range[0] <= capacity);
    try testing.expect(range[0] <= capacity and range[1] >= capacity);
    try testing.expect(std.unicode.utf8ValidateSlice(text[range[0]..range[1]]));
    try testing.expectEqual([2]u32{ 0, 5 }, zui.TextInputSession.surroundingRange("short", .{ 2, 2 }));
    const long_selection = zui.TextInputSession.surroundingRange(text, .{ 0, 2 * capacity });
    try testing.expectEqual(@as(u32, 0), long_selection[0]);
}

test "a composition cut to fit keeps its caret and its clause inside what is left" {
    const SmallInputUi = zui.Context(.{ .limits = .{ .max_elements = 16, .max_events_per_frame = 4, .max_input_contacts = 1, .max_text_input_bytes = 4 } });
    var ui: SmallInputUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    const viewport: [2]f32 = .{ 100, 100 };
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = viewport } });
    ui.box(.{ .id = session_field, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } });
    ui.requestFocus(session_field);
    ui.release(ui.endFrame());
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = viewport }, .events = &.{.{ .composition = .{ .field = session_field.hash, .text = "かな", .caret = 6, .target = .{ 3, 6 }, .at = .zero } }} });
    const composition = ui.composition().?;
    try testing.expectEqualStrings("か", composition.text);
    try testing.expectEqual(@as(u32, 3), composition.caret);
    try testing.expectEqual([2]u32{ 3, 3 }, composition.target);
    ui.release(ui.endFrame());
}

test "every environment setting has its default until a change, which applies before the declaration of the frame that carries it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const fold: zui.Fold = .{ .area = .{ .x = 400, .width = 20, .height = 600 }, .half_open = true, .separates = true };
    const changes = [_]zui.EnvironmentChange{
        .{ .theme = .dark },
        .{ .contrast = .high },
        .{ .reduced_motion = true },
        .{ .reduced_transparency = true },
        .{ .text_scale = 1.25 },
        .{ .locale = try .parse("fr-CA") },
        .{ .direction = .right_to_left },
        .{ .hour_cycle = .h23 },
        .{ .first_weekday = .sunday },
        .{ .hdr_headroom = 4 },
        .{ .power = .saver },
        .{ .window_focused = false },
        .{ .system_material = true },
        .{ .system_material_range = .{ .darkest = .rgb(0x101010), .lightest = .rgb(0x303050) } },
        .{ .custom_title_bar = true },
        .{ .window_state = .fullscreen },
        .{ .accent = .rgb(0x3366ff) },
        .{ .ui_font = .{ .family = "Adwaita Sans", .size = 15 } },
        .{ .popup_surfaces = true },
        .{ .pointer_lock = .confined },
        .{ .safe_area = .{ .top = 44, .bottom = 34 } },
        .{ .keyboard_area = .{ .y = 400, .width = 800, .height = 200 } },
        .{ .pointing = .{ .fine = false, .hover = false, .any_coarse = true } },
        .{ .device = .tablet },
        .{ .device_mode = .slate },
        .{ .idiom_choice = .touch },
        .{ .viewing_distance = .hand },
        .{ .fold = fold },
        .{ .monitors = .{ .count = 3, .current = @enumFromInt(2) } },
        .{ .assistive_technology = true },
        .{ .double_click_seconds = 0.4 },
        .{ .double_click_distance = 4 },
        .{ .drag_threshold = 4 },
        .{ .long_press_seconds = 0.6 },
        .{ .caret_blink_seconds = 0.53 },
        .{ .wheel_scroll = .page },
        .{ .key_repeat_delay_seconds = 0.25 },
        .{ .key_repeat_interval_seconds = 0.02 },
        .{ .scroll_bars = .always },
        .{ .reduced_motion_choice = .some },
    };
    try testing.expectEqual(std.meta.tags(std.meta.Tag(zui.EnvironmentChange)).len, changes.len);
    for (changes, std.meta.tags(std.meta.Tag(zui.EnvironmentChange))) |change, setting| {
        try testing.expectEqual(setting, std.meta.activeTag(change));
        const ui = harness.beginEvents(&.{.{ .environment = change }});
        switch (change) {
            .ui_font => |font| {
                try testing.expectEqualStrings(font.family, ui.environment().ui_font.family());
                try testing.expectEqual(font.size, ui.environment().ui_font.size);
            },
            inline else => |value, tag| {
                const default = @field(zui.Environment{}, @tagName(tag));
                try testing.expect(!std.meta.eql(default, value));
                try testing.expectEqual(value, @field(ui.environment(), @tagName(tag)));
            },
        }
        _ = try harness.end();
    }
}

test "a composition lasts until it ends, is committed or focus moves, and a host's edits reach the focused field alone" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    try focusSessionField(&harness);

    var preedit = "かな".*;
    var ui = harness.beginEvents(&.{
        .{ .composition = .{ .field = session_field.hash, .text = &preedit, .caret = 3, .target = .{ 0, 3 }, .at = .zero } },
        .{ .text_edit = .{ .field = session_field.hash, .revision = 2, .replace = .{ 0, 5 }, .text = "Hello", .at = .zero } },
        .{ .text_edit = .{ .field = 0xdead, .revision = 2, .replace = .{ 0, 1 }, .text = "x", .at = .zero } },
        .{ .text = "ab" },
    });
    preedit = @splat('x');
    sessionField(ui, .{ .editable = .none, .caret = .none });
    try testing.expectEqual(@as(?zui.Composition, null), ui.composition());
    try testing.expectEqualStrings("ab", ui.typedText());
    try testing.expectEqual(@as(usize, 1), ui.textEdits().len);
    try testing.expectEqualStrings("Hello", ui.textEdits()[0].text);
    try testing.expectEqual([2]u32{ 0, 5 }, ui.textEdits()[0].replace);
    _ = try harness.end();

    ui = harness.beginEvents(&.{.{ .composition = .{ .field = session_field.hash, .text = "かな", .caret = 6, .at = .zero } }});
    sessionField(ui, .{ .editable = .none, .caret = .none });
    try testing.expectEqualStrings("かな", ui.composition().?.text);
    _ = try harness.end();

    ui = harness.begin();
    sessionField(ui, .{ .editable = .none, .caret = .none });
    try testing.expectEqualStrings("かな", ui.composition().?.text);
    try testing.expectEqual(@as(usize, 0), ui.textEdits().len);
    _ = try harness.end();

    ui = harness.beginEvents(&.{.{ .composition = .{ .field = session_field.hash, .text = "", .caret = 0, .at = .zero } }});
    sessionField(ui, .{ .editable = .none, .caret = .none });
    try testing.expectEqual(@as(?zui.Composition, null), ui.composition());
    _ = try harness.end();
}

const silent_id: zui.Id = .of("silent");
const live_id: zui.Id = .of("live");

fn askAboutBoth(ui: *Ui) void {
    ui.open(.{});
    ui.box(.{ .id = silent_id, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    ui.box(.{ .id = live_id, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
    ui.close();
    inline for (.{ silent_id, live_id }) |asked| {
        _ = ui.clicked(asked);
        _ = ui.contextRequested(asked);
    }
}

test "asking clicked or contextRequested of an element with no hit region names it in the frame's diagnostics" {
    if (@FieldType(zui.Diagnostics, "silent_input_queries") == void) return error.SkipZigTest;
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    askAboutBoth(harness.begin());
    const first = try harness.end();
    try testing.expectEqual(@as(u8, 1), first.diagnostics.silent_input_queries);
    try testing.expectEqualSlices(u64, &.{silent_id.hash}, first.silentInputQueryIds());
    try testing.expect(first.diagnostics.ok());

    askAboutBoth(harness.begin());
    const second = try harness.end();
    try testing.expectEqual(@as(u8, 1), second.diagnostics.silent_input_queries);
    try testing.expectEqualSlices(u64, &.{silent_id.hash}, second.silentInputQueryIds());
}

test "asking input queries only of elements with a hit region reports nothing" {
    if (@FieldType(zui.Diagnostics, "silent_input_queries") == void) return error.SkipZigTest;
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    for (0..2) |_| {
        const ui = harness.begin();
        ui.open(.{});
        ui.box(.{ .id = live_id, .interactive = true });
        ui.box(.{ .id = silent_id, .disabled = true });
        ui.close();
        _ = ui.clicked(live_id);
        _ = ui.pressed(live_id);
        _ = ui.contextRequested(silent_id);
        _ = ui.clicked(.of("not declared"));
        const frame = try harness.end();
        try testing.expectEqual(@as(u8, 0), frame.diagnostics.silent_input_queries);
        try testing.expectEqual(@as(usize, 0), frame.silentInputQueryIds().len);
    }
}

test "a frame that asks about more ids than the record holds counts those it left unchecked" {
    if (@FieldType(zui.Diagnostics, "silent_input_queries") == void) return error.SkipZigTest;
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = harness.begin();
    for (0..300) |index| _ = ui.clicked(.indexed("hidden", @intCast(index)));
    const frame = try harness.end();
    try testing.expectEqual(@as(u8, 44), frame.diagnostics.unchecked_input_queries);
    try testing.expectEqual(@as(u8, 0), frame.diagnostics.silent_input_queries);
}
