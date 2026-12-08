const std = @import("std");
const zui = @import("zui");
const zui_wire = @import("zui_wire");
const tour_session = @import("tour_session");
const kit = tour_session.kit;
const Ui = tour_session.Ui;
const Screen = kit.Screen;

const rail_entry: [2]f32 = .{ 50, 284 };
const rail_entry_screen: Screen = .vessels;
const rail_entry_id: zui.Id = kit.rail_screens_id.indexedChild("item", kit.rail.rowOf(rail_entry_screen));

const ExpectedRecord = struct {
    viewport: [2]f32 = .{ 1280, 800 },
    scale: [2]f32 = @splat(1.25),
    events: []const zui.Event = &.{},
    screen_after: ?Screen = null,
    cursor_after: ?zui.Cursor = null,
};

fn mouse(position: [2]f32) zui.Pointer {
    return .{ .id = .mouse, .kind = .mouse, .position = position, .at = .zero };
}

fn key(logical: zui.Key, physical: zui.PhysicalKey, held: zui.Modifiers) zui.KeyEvent {
    return .{ .key = logical, .physical = physical, .modifiers = held, .at = .zero };
}

fn pressedMouse(position: [2]f32) zui.Pointer {
    var pressed = mouse(position);
    pressed.buttons = .of(&.{.primary});
    return pressed;
}

const field = 12345678901234567890;
const keyless_backspace: zui.KeyEvent = .{ .key = .backspace, .at = .zero };
const keyless_enter: zui.KeyEvent = .{ .key = .enter, .at = .zero };
const b_typed = [_]zui.Event{ .{ .key_down = key(.b, .key_b, .{}) }, .{ .text = "b" }, .{ .key_up = key(.b, .key_b, .{}) } };

const control: zui.Modifiers = .{ .control = true };
const wheeled_at: [2]f32 = .{ 640, 400 };
const tapped_at: [2]f32 = .{ 300, 300 };
const dragged_to: [2]f32 = .{ 200, 300 };
const dropped_at: [2]f32 = .{ 210, 300 };

const expected_records = [_]ExpectedRecord{
    .{ .cursor_after = .default },
    .{ .events = &.{.{ .pointer_move = .{ .pointer = mouse(rail_entry) } }}, .cursor_after = .pointer },
    .{
        .events = &.{ .{ .pointer_down = .{ .pointer = pressedMouse(rail_entry) } }, .{ .pointer_up = .{ .pointer = mouse(rail_entry) } } },
        .screen_after = rail_entry_screen,
    },
    .{
        .events = &.{ .{ .key_down = key(.control, .control_left, control) }, .{ .key_down = key(.digit_3, .digit_3, control) }, .{ .key_up = key(.digit_3, .digit_3, control) }, .{ .key_up = key(.control, .control_left, .{}) } },
        .screen_after = .harbour_map,
    },
    .{
        .events = &.{ .{ .key_down = key(.control, .control_left, control) }, .{ .key_down = key(.page_down, .page_down, control) }, .{ .key_up = key(.page_down, .page_down, control) }, .{ .key_up = key(.control, .control_left, .{}) } },
        .screen_after = .vessels,
    },
    .{ .events = &.{ .{ .key_down = key(.a, .key_a, .{}) }, .{ .text = "a" }, .{ .key_up = key(.a, .key_a, .{}) }, .{ .key_down = key(.digit_2, .digit_2, .{}) }, .{ .text = "é" }, .{ .key_up = key(.digit_2, .digit_2, .{}) } } },
    .{ .events = &b_typed },
    .{ .events = &.{ .{ .key_down = key(.backspace, .backspace, .{}) }, .{ .key_up = key(.backspace, .backspace, .{}) } } },
    .{ .events = &.{.{ .composition = .{ .field = field, .text = "日本", .caret = 3, .at = .zero } }} },
    .{ .events = &.{ .{ .composition = .{ .field = field, .text = "日本語", .caret = 9, .at = .zero } }, .{ .text = "日本語" } } },
    .{ .events = &.{.{ .text_edit = .{ .field = field, .revision = 9, .replace = .{ 19, 20 }, .text = "", .selection = .{ 19, 19 }, .at = .zero } }} },
    .{ .events = &.{.{ .text_edit = .{ .field = field, .revision = 9, .replace = .{ 10, 12 }, .text = "he", .selection = .{ 13, 13 }, .at = .zero } }} },
    .{ .events = &.{.{ .composition = .{ .field = field, .text = "hello", .caret = 5, .replace = .{ 14, 20 }, .at = .zero } }} },
    .{ .events = &.{ .{ .composition = .{ .field = field, .text = "", .caret = 0, .at = .zero } }, .{ .text_edit = .{ .field = field, .revision = 10, .replace = .{ 14, 20 }, .text = "", .selection = .{ 14, 14 }, .at = .zero } } } },
    .{ .events = &(b_typed ++ [_]zui.Event{ .{ .key_down = keyless_backspace }, .{ .key_up = keyless_backspace }, .{ .key_down = keyless_enter }, .{ .key_up = keyless_enter } }) },
    .{ .events = &.{.{ .wheel = .{ .position = wheeled_at, .delta = .{ 0, 120 }, .at = .zero } }} },
    .{ .events = &.{.{ .wheel = .{ .position = wheeled_at, .delta = .{ 0, -5 }, .modifiers = control, .at = .zero } }} },
    .{ .events = &.{ .{ .pointer_down = .{ .pointer = touch(tapped_at, 1) } }, .{ .pointer_up = .{ .pointer = touch(tapped_at, 0) } } } },
    .{ .events = &.{ dragOver(.entered, dragged_to, .uri), dragOver(.moved, dropped_at, .uri), dragOver(.left, dropped_at, .uri), .{ .data_dropped = .{ .position = dropped_at, .items = "\x03https://ziglang.org/\x00", .at = .zero } } } },
    .{ .events = &.{ dragOver(.entered, dragged_to, .text), dragOver(.left, dragged_to, .text) } },
    .{ .events = &.{ dragOver(.entered, dragged_to, .text), dragOver(.left, dragged_to, .text), .{ .data_dropped = .{ .position = dragged_to, .items = "\x02héllo\x00", .at = .zero } } } },
    .{ .viewport = .{ 1024, 768 }, .scale = @splat(2) },
    .{ .viewport = .{ 1024, 768 }, .scale = @splat(2), .events = &.{.{ .lifecycle = .background }} },
    .{ .viewport = .{ 1024, 768 }, .scale = @splat(2), .events = &.{.{ .lifecycle = .foreground }} },
    .{
        .viewport = .{ 1024, 768 },
        .scale = @splat(2),
        .events = &.{ .{ .key_down = key(.control, .control_left, control) }, .{ .key_down = key(.k, .key_k, control) }, .{ .key_up = key(.k, .key_k, control) }, .{ .key_up = key(.control, .control_left, .{}) } },
    },
    .{
        .viewport = .{ 1024, 768 },
        .scale = @splat(2),
        .events = &.{ .{ .key_down = .{ .key = .numpad_1, .physical = .numpad_1, .modifiers = .{ .alt_graph = true, .caps_lock = true }, .repeat = true, .at = .zero } }, .{ .text = "1" } },
    },
};

fn dragOver(phase: zui.DragOver.Phase, position: [2]f32, kind: zui.DataKind) zui.Event {
    return .{ .drag_over = .{ .phase = phase, .position = position, .kinds = .initOne(kind), .at = .zero } };
}

/// A touch lifted has no pressure.
fn touch(position: [2]f32, pressure: f32) zui.Pointer {
    return .{ .id = touch_id, .kind = .touch, .position = position, .at = .zero, .buttons = if (pressure > 0) .of(&.{.primary}) else .{}, .pressure = pressure };
}

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len != 3) {
        std.debug.print("expected <records path> <stream path>\n", .{});
        return error.UnknownArgument;
    }
    const io = init.io;
    const gpa = init.gpa;

    var text: kit.Text = undefined;
    try text.init();
    defer text.deinit();
    var ui: Ui = try .init(gpa, io, &text);
    defer ui.deinit(gpa);
    const app = try gpa.create(tour_session.Tour);
    defer gpa.destroy(app);
    app.init(io, .zero, text.fonts);
    defer app.deinit();
    app.heartbeat = false;

    const records_file = try std.Io.Dir.cwd().openFile(io, arguments[1], .{});
    defer records_file.close(io);
    var records_buffer: [64 * 1024]u8 = undefined;
    var records_reader = records_file.reader(io, &records_buffer);
    const reader = &records_reader.interface;
    var decoder: zui_wire.Decoder(Ui) = try .init(gpa, .of(Ui));
    defer decoder.deinit(gpa);
    try zui_wire.readHeader(reader, null);

    const stream_file = try std.Io.Dir.cwd().createFile(io, arguments[2], .{});
    defer stream_file.close(io);
    var stream_buffer: [64 * 1024]u8 = undefined;
    var stream_writer = stream_file.writer(io, &stream_buffer);
    var encoder: zui_wire.Encoder(Ui) = try .init(gpa);
    defer encoder.deinit(gpa);
    try zui_wire.writeHeader(&stream_writer.interface, zui_wire.fingerprintOf(&text));

    var record_index: usize = 0;
    while (try decoder.next(reader)) |message| : (record_index += 1) {
        const sent = switch (message) {
            .record => |record| record,
            .frame => return fail("message {d} is a frame, not a record", .{record_index}),
        };
        if (record_index == expected_records.len) return fail("more than the {d} records the browser was given input for", .{expected_records.len});
        const expected = expected_records[record_index];
        try expectRecord(record_index, &expected, sent);

        var events: [64]zui.Event = undefined;
        var event_count: usize = 0;
        for (app.environment_changes.drain()) |change| {
            events[event_count] = .{ .environment = change };
            event_count += 1;
        }
        for (sent.events) |event| {
            events[event_count] = event;
            event_count += 1;
        }
        ui.beginFrame(&.{ .params = sent.params, .events = events[0..event_count] }, &app.sources);
        app.declare(&ui);
        const frame = ui.endFrame();
        app.observe(&ui, frame);
        app.afterFrame(&ui);
        defer ui.release(frame);

        if (record_index == 0) {
            const entry = frame.rectOf(rail_entry_id) orelse return fail("the tour declared no rail entry for {t}", .{rail_entry_screen});
            if (!entry.contains(rail_entry)) return fail("{any} is not on the rail's entry for {t}, laid out at {any}", .{ rail_entry, rail_entry_screen, entry });
        }
        if (expected.screen_after) |screen| {
            if (app.current != screen) return fail("record {d}: the tour shows {t}, not {t}", .{ record_index, app.current, screen });
        }
        if (expected.cursor_after) |cursor| {
            if (frame.requests().cursor != cursor) return fail("record {d}: the tour asks for the {t} cursor, not {t}", .{ record_index, frame.requests().cursor, cursor });
        }
        try encoder.writeFrame(&stream_writer.interface, frame);
    }
    if (record_index != expected_records.len) return fail("{d} records of the {d} the browser was given input for", .{ record_index, expected_records.len });
    try stream_writer.interface.flush();
}

fn expectRecord(index: usize, expected: *const ExpectedRecord, sent: *const Ui.FrameRecord) !void {
    if (!std.meta.eql(sent.params.viewport, expected.viewport) or !std.meta.eql(sent.params.scale, expected.scale)) {
        return fail("record {d}: a viewport of {any} at a scale of {any}, not {any} at {any}", .{ index, sent.params.viewport, sent.params.scale, expected.viewport, expected.scale });
    }
    const matches = matches: {
        if (sent.events.len != expected.events.len) break :matches false;
        for (sent.events, expected.events) |event, wanted| {
            if (!sameEvent(event, wanted)) break :matches false;
            if (instantOf(event)) |instant| {
                if (instant.nanoseconds == 0 or sent.params.now.isBefore(instant)) return fail("record {d}: an event at {d} ns, in a record at {d} ns", .{ index, instant.nanoseconds, sent.params.now.nanoseconds });
            }
        }
        break :matches true;
    };
    if (matches) return;
    std.debug.print("record {d} holds:\n", .{index});
    for (sent.events) |event| std.debug.print("  {any} \"{s}\"\n", .{ withoutBrowserChosenValues(event), zui.RecordBuilder.borrowedBytes(event) });
    std.debug.print("but the browser was given:\n", .{});
    for (expected.events) |event| std.debug.print("  {any}\n", .{event});
    return error.RecordDiffers;
}

fn sameEvent(sent: zui.Event, wanted: zui.Event) bool {
    if (std.meta.activeTag(sent) != std.meta.activeTag(wanted)) return false;
    return switch (sent) {
        .text => |typed| std.mem.eql(u8, typed, wanted.text),
        .composition => |composition| std.mem.eql(u8, composition.text, wanted.composition.text) and std.meta.eql(withoutBrowserChosenValues(sent), withoutBrowserChosenValues(wanted)),
        .text_edit => |edit| std.mem.eql(u8, edit.text, wanted.text_edit.text) and std.meta.eql(withoutBrowserChosenValues(sent), withoutBrowserChosenValues(wanted)),
        .data_dropped => |drop| std.mem.eql(u8, drop.items, wanted.data_dropped.items) and std.meta.eql(withoutBrowserChosenValues(sent), withoutBrowserChosenValues(wanted)),
        .key_down, .key_up => |sent_key| (sent_key.scancode != 0) == (sent_key.physical != .unidentified) and std.meta.eql(withoutBrowserChosenValues(sent), wanted),
        .pointer_down, .pointer_up => |pressed| (pressed.pointer.kind == .mouse or (pressed.pointer.id != .mouse and pressed.pointer.contact[0] > 0)) and std.meta.eql(withoutBrowserChosenValues(sent), wanted),
        else => std.meta.eql(withoutBrowserChosenValues(sent), wanted),
    };
}

const no_text: []const u8 = "";
const touch_id: zui.PointerId = @enumFromInt(1);

fn withoutBrowserChosenValues(event: zui.Event) zui.Event {
    var copy = event;
    switch (copy) {
        .pointer_down, .pointer_up => |*pressed| {
            pressed.pointer.at = .zero;
            if (pressed.pointer.kind == .touch) {
                pressed.pointer.id = touch_id;
                pressed.pointer.contact = .{ 0, 0 };
            }
        },
        .pointer_move => |*moved| moved.pointer.at = .zero,
        .wheel => |*wheel| wheel.at = .zero,
        .drag_over => |*drag| drag.at = .zero,
        .data_dropped => |*drop| {
            drop.at = .zero;
            drop.items = no_text;
        },
        .composition => |*composition| {
            composition.at = .zero;
            composition.text = no_text;
        },
        .text_edit => |*edit| {
            edit.at = .zero;
            edit.text = no_text;
        },
        .key_down, .key_up => |*pressed| {
            pressed.at = .zero;
            pressed.scancode = 0;
        },
        else => {},
    }
    return copy;
}

fn instantOf(event: zui.Event) ?zui.Instant {
    return switch (event) {
        .pointer_down, .pointer_up => |pressed| pressed.pointer.at,
        .pointer_move => |moved| moved.pointer.at,
        .wheel => |wheel| wheel.at,
        .drag_over => |drag| drag.at,
        .data_dropped => |drop| drop.at,
        .composition => |composition| composition.at,
        .text_edit => |edit| edit.at,
        .key_down, .key_up => |pressed| pressed.at,
        else => null,
    };
}

fn fail(comptime format: []const u8, arguments: anytype) error{ReplayFailed} {
    std.debug.print("replay-input: " ++ format ++ "\n", arguments);
    return error.ReplayFailed;
}
