const std = @import("std");
const zui = @import("zui");
const zui_wire = @import("zui_wire");

pub const FrameStream = @import("frame_stream.zig").FrameStream;
pub const DemoUi = @import("demo_ui.zig").DemoUi;
pub const RecordStream = @import("record_stream.zig").RecordStream;
pub const SteppedIo = @import("stepped_io.zig").SteppedIo;
const host = @import("host.zig");
pub const HostOn = host.HostOn;
pub const Schedule = host.Schedule;
pub const Turns = host.Turns;
pub const AnimationFrameClock = @import("animation_frame_clock.zig").AnimationFrameClock;
pub const BrowserPointer = host.BrowserPointer;
pub const BrowserTextEdit = host.BrowserTextEdit;
pub const PageTextInput = @import("page_text_input.zig").PageTextInput;
pub const PageEnvironment = host.PageEnvironment;
const browser_host = @import("browser_host.zig");
pub const Host = browser_host.Host;
pub const ScheduleKind = browser_host.ScheduleKind;
pub const worker = @import("worker.zig");
const browser_input = @import("browser_input.zig");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("zui_draw");
const Text = @import("text.zig").Text;
const zui_fonts = @import("zui_fonts");

const testing = std.testing;

const SmallUi = zui.Context(.{
    .limits = .{ .max_elements = 16, .max_render_commands = 16, .max_text_bytes = 256 },
    .commands = .initMany(&.{.gradient}),
});
const Command = SmallUi.RenderCommand;

const ListedFrame = struct {
    number: u64,
    params: zui.FrameParams,
    list: []const Command,

    pub fn commands(self: *const ListedFrame) []const Command {
        return self.list;
    }

    pub fn textDecorations(_: *const ListedFrame) []const Command.TextDecoration {
        return &.{};
    }

    pub fn requests(_: *const ListedFrame) zui.HostRequests {
        return .{ .cursor = .pointer };
    }
};

fn at(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

const panel = [_]Command{
    .{ .bounds = .{ .x = 0, .y = 0, .width = 200, .height = 100 }, .id = 1, .payload = .{ .rectangle = .{ .color = .rgb(0x202830), .corner_radius = .all(6) } } },
    .{ .bounds = .{ .x = 8, .y = 8, .width = 120, .height = 16 }, .id = 2, .payload = .{ .text = .{ .content = "Hello, browser", .style = .{ .size = 16, .color = .white }, .line = 0 } } },
    .{ .bounds = .{ .x = 0, .y = 60, .width = 200, .height = 40 }, .id = 3, .payload = .{ .gradient = .{ .from = .black, .to = .white, .angle = 0.5 } } },
};
const scrolled = scrolled: {
    var commands = panel;
    commands[1].bounds.y = 4;
    commands[1].payload.text.content = "Hello again";
    break :scrolled commands;
};
const frames = [_]ListedFrame{
    .{ .number = 1, .params = .{ .now = at(16), .viewport = .{ 200, 100 } }, .list = &panel },
    .{ .number = 2, .params = .{ .now = at(32), .viewport = .{ 200, 100 } }, .list = &scrolled },
    .{ .number = 4, .params = .{ .now = at(64), .viewport = .{ 240, 100 } }, .list = panel[0..2] },
};

fn writeStream(out: *std.Io.Writer.Allocating, fingerprint: ?u64) !void {
    var encoder: zui_wire.Encoder(SmallUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try zui_wire.writeHeader(&out.writer, fingerprint);
    for (&frames) |*frame| try encoder.writeFrame(&out.writer, frame);
}

fn expectFrame(expected: *const ListedFrame, decoded: *const FrameStream(SmallUi).Frame) !void {
    try testing.expectEqual(expected.number, decoded.number);
    try testing.expectEqualDeep(expected.params, decoded.params);
    try testing.expectEqualDeep(expected.requests(), decoded.requests());
    try testing.expectEqualDeep(expected.commands(), decoded.commands());
}

test "a stream that arrives in pieces of any size decodes to every frame written" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeStream(&out, 0xf0f0);
    const written = out.written();

    for ([_]usize{ 1, 2, 3, 7, 64, written.len }) |piece_size| {
        var stream: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512, .fingerprint = 0xf0f0 });
        defer stream.deinit(testing.allocator);
        var next_expected: usize = 0;
        var offset: usize = 0;
        while (offset < written.len) {
            const piece = written[offset..@min(written.len, offset + piece_size)];
            offset += piece.len;
            try stream.receive(piece);
            while (try stream.nextFrame()) |frame| {
                try expectFrame(&frames[next_expected], frame);
                next_expected += 1;
            }
        }
        try testing.expectEqual(frames.len, next_expected);
    }
}

test "a transport writes the stream in place" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeStream(&out, null);
    var stream: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512 });
    defer stream.deinit(testing.allocator);
    const room = try stream.roomFor(out.written().len);
    @memcpy(room, out.written());
    stream.received(room.len);
    for (&frames) |*expected| try expectFrame(expected, (try stream.nextFrame()).?);
    try testing.expectEqual(null, try stream.nextFrame());
}

test "a stream measured with other fonts, or not a wire stream, is rejected" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeStream(&out, 0xf0f0);

    var other_fonts: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512, .fingerprint = 0x0f0f });
    defer other_fonts.deinit(testing.allocator);
    try other_fonts.receive(out.written());
    try testing.expectError(error.FontsDiffer, other_fonts.nextFrame());

    var not_wire: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512 });
    defer not_wire.deinit(testing.allocator);
    try not_wire.receive("GET / HTTP/1.1\r\n");
    try testing.expectError(error.NotAWireStream, not_wire.nextFrame());
}

fn textWith(fonts: []const []const u8) !Text {
    var text: Text = try .init(testing.allocator);
    errdefer text.deinit(testing.allocator);
    for (fonts) |font| {
        @memcpy(text.roomForFont(font.len).?, font);
        _ = try text.addTrueTypeFont(font.len);
    }
    return text;
}

test "the client rejects a stream measured with other fonts, and takes one measured with its own" {
    var drawn_with = try textWith(&.{ zui_fonts.atkinson_hyperlegible_regular, zui_fonts.atkinson_hyperlegible_bold });
    defer drawn_with.deinit(testing.allocator);
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeStream(&out, zui_wire.fingerprintOf(&drawn_with));

    var other_order = try textWith(&.{ zui_fonts.atkinson_hyperlegible_bold, zui_fonts.atkinson_hyperlegible_regular });
    defer other_order.deinit(testing.allocator);
    var fewer = try textWith(&.{zui_fonts.atkinson_hyperlegible_regular});
    defer fewer.deinit(testing.allocator);
    for ([_]*const Text{ &other_order, &fewer }) |other_fonts| {
        var stream: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512, .fingerprint = zui_wire.fingerprintOf(other_fonts) });
        defer stream.deinit(testing.allocator);
        try stream.receive(out.written());
        try testing.expectError(error.FontsDiffer, stream.nextFrame());
    }

    var same = try textWith(&.{ zui_fonts.atkinson_hyperlegible_regular, zui_fonts.atkinson_hyperlegible_bold });
    defer same.deinit(testing.allocator);
    var stream: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512, .fingerprint = zui_wire.fingerprintOf(&same) });
    defer stream.deinit(testing.allocator);
    try stream.receive(out.written());
    try expectFrame(&frames[0], (try stream.nextFrame()).?);
}

test "a record in a stream of frames is rejected" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var encoder: zui_wire.Encoder(SmallUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try zui_wire.writeHeader(&out.writer, null);
    try encoder.writeRecord(&out.writer, &.{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } } });

    var stream: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = 512 });
    defer stream.deinit(testing.allocator);
    try stream.receive(out.written());
    try testing.expectError(error.UnexpectedRecord, stream.nextFrame());
}

test "a message larger than the bytes held fails instead of waiting forever" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeStream(&out, null);
    const header_bytes = 7;

    var stream: FrameStream(SmallUi) = try .init(testing.allocator, .{ .max_pending_bytes = header_bytes + 16 });
    defer stream.deinit(testing.allocator);
    try stream.receive(out.written()[0..stream.pending.len]);
    try testing.expectEqual(null, try stream.nextFrame());
    try stream.receive(out.written()[stream.pending.len..][0..header_bytes]);
    try testing.expectError(error.CapacityExceeded, stream.nextFrame());
    try testing.expectError(error.CapacityExceeded, stream.receive("more"));
}

test "the demo's context decodes a stream" {
    var stream: FrameStream(DemoUi) = try .init(testing.allocator, .{});
    defer stream.deinit(testing.allocator);
    try testing.expectEqual(null, try stream.nextFrame());
}

const RecordReader = struct {
    decoder: zui_wire.Decoder(SmallUi),
    header_read: bool = false,

    fn init() !RecordReader {
        return .{ .decoder = try .init(testing.allocator, .of(SmallUi)) };
    }

    fn deinit(self: *RecordReader) void {
        self.decoder.deinit(testing.allocator);
    }

    fn read(self: *RecordReader, bytes: []const u8) !*const SmallUi.FrameRecord {
        var reader: std.Io.Reader = .fixed(bytes);
        if (!self.header_read) {
            try zui_wire.readHeader(&reader, null);
            self.header_read = true;
        }
        const message = (try self.decoder.next(&reader)).?;
        try testing.expectEqual(bytes.len, reader.seek);
        return message.record;
    }
};

test "a record goes back only with events, or when the canvas's size or scale changed" {
    var records: RecordStream(SmallUi) = try .init(testing.allocator, .{});
    defer records.deinit(testing.allocator);
    var reader: RecordReader = try .init();
    defer reader.deinit();

    records.measure(.{ 1280, 800 }, 1.5);
    const first = try reader.read((try records.take(at(10))).?);
    try testing.expectEqualDeep(zui.FrameParams{ .now = at(10), .viewport = .{ 1280, 800 }, .scale = @splat(1.5) }, first.params);
    try testing.expectEqual(0, first.events.len);
    try testing.expectEqual(null, try records.take(at(26)));

    const mouse: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 40, 30 }, .at = at(30) };
    records.builder.append(.{ .pointer_down = .{ .pointer = mouse } });
    records.builder.append(.{ .text = "é" });
    const pressed = try reader.read((try records.take(at(42))).?);
    try testing.expectEqual(at(42), pressed.params.now);
    try testing.expectEqualDeep(&[_]zui.Event{ .{ .pointer_down = .{ .pointer = mouse } }, .{ .text = "é" } }, pressed.events);
    try testing.expectEqual(null, try records.take(at(58)));

    records.measure(.{ 1280, 800 }, 2);
    const rescaled = try reader.read((try records.take(at(74))).?);
    try testing.expectEqualDeep(zui.FrameParams{ .now = at(74), .viewport = .{ 1280, 800 }, .scale = @splat(2) }, rescaled.params);
    records.measure(.{ 1024, 768 }, 2);
    const resized = try reader.read((try records.take(at(90))).?);
    try testing.expectEqualDeep([2]f32{ 1024, 768 }, resized.params.viewport);
    try testing.expectEqual(0, records.dropped_events);
}

const Counter = struct {
    count: ?u32 = null,

    pub const Delivery = ?u32;
    pub const View = ?u32;

    pub fn zuiSwap(_: *Counter) void {}
    pub fn zuiView(self: *Counter) ?u32 {
        return self.count;
    }
    pub fn zuiDelivery(self: *const Counter, delivery: *?u32) void {
        delivery.* = self.count;
    }
    pub fn zuiInject(self: *Counter, delivery: *const ?u32) void {
        self.count = delivery.*;
    }
};

const CountingUi = zui.Context(.{ .Sources = struct { counter: Counter = .{} } });

test "the demo's records are read by an application with sources of its own" {
    var records: RecordStream(DemoUi) = try .init(testing.allocator, .{});
    defer records.deinit(testing.allocator);
    var decoder: zui_wire.Decoder(CountingUi) = try .init(testing.allocator, .of(CountingUi));
    defer decoder.deinit(testing.allocator);

    records.measure(.{ 640, 480 }, 1);
    records.builder.append(.{ .key_down = .{ .key = .tab, .at = at(4) } });
    var reader: std.Io.Reader = .fixed((try records.take(at(5))).?);
    try zui_wire.readHeader(&reader, null);
    const record = (try decoder.next(&reader)).?.record;
    try testing.expectEqual(reader.end, reader.seek);
    try testing.expectEqual(null, record.deliveries);
    try testing.expectEqualDeep(&[_]zui.Event{.{ .key_down = .{ .key = .tab, .at = at(4) } }}, record.events);
}

test "a record of every event the demo's records hold, each as large as it is written, fits" {
    var records: RecordStream(DemoUi) = try .init(testing.allocator, .{ .fingerprint = std.math.maxInt(u64) });
    defer records.deinit(testing.allocator);
    const farthest: zui.Instant = .fromNanoseconds(std.math.maxInt(u64));
    const widest: zui.Pointer = .{ .id = @enumFromInt(std.math.maxInt(u32)), .kind = .pen, .position = .{ -1e30, 1e30 }, .at = farthest, .buttons = .{ .mask = std.math.maxInt(u32) }, .modifiers = .{ .shift = true, .num_lock = true }, .pressure = 0.5, .tilt = .{ 1, -1 }, .twist = 3, .contact = .{ 1e30, 1e30 } };
    const largest = [_]zui.Event{
        .{ .pointer_down = .{ .pointer = widest, .button = .middle } },
        .{ .key_down = .{ .key = .unidentified, .physical = .meta_right, .modifiers = .{ .shift = true, .super = true }, .repeat = true, .scancode = std.math.maxInt(u32), .at = farthest } },
        .{ .environment = .{ .locale = comptime zui.Locale.parse("x" ** zui.Locale.capacity) catch unreachable } },
        .{ .wheel = .{ .position = .{ 1, 2 }, .delta = .{ 3, 4 }, .unit = .pages, .modifiers = .{ .control = true }, .at = farthest } },
        .{ .composition = .{ .field = std.math.maxInt(u64), .text = "", .caret = 0, .replace = @splat(std.math.maxInt(u32)), .at = farthest } },
        .{ .text_edit = .{ .field = std.math.maxInt(u64), .revision = std.math.maxInt(u32), .replace = @splat(std.math.maxInt(u32)), .text = "", .selection = @splat(std.math.maxInt(u32)), .at = farthest } },
    };
    records.builder.append(.{ .text = "x" ** DemoUi.limits.max_text_input_bytes });
    while (records.builder.event_count < records.builder.event_buffer.len) {
        records.builder.append(largest[records.builder.event_count % largest.len]);
    }
    records.measure(.{ 1e30, 1e30 }, 3);
    try testing.expect(try records.take(farthest) != null);
    try testing.expectEqual(0, records.dropped_events);
}

test "a browser's key is the one its name or its place on the keyboard means" {
    try testing.expectEqual(zui.Key.a, browser_input.logicalKey("a", "KeyA"));
    try testing.expectEqual(zui.Key.a, browser_input.logicalKey("A", "KeyA"));
    try testing.expectEqual(zui.Key.q, browser_input.logicalKey("q", "KeyA"));
    try testing.expectEqual(zui.Key.digit_1, browser_input.logicalKey("!", "Digit1"));
    try testing.expectEqual(zui.Key.digit_2, browser_input.logicalKey("é", "Digit2"));
    try testing.expectEqual(zui.Key.apostrophe, browser_input.logicalKey("Dead", "Quote"));
    try testing.expectEqual(zui.Key.page_down, browser_input.logicalKey("PageDown", "PageDown"));
    try testing.expectEqual(zui.Key.space, browser_input.logicalKey(" ", "Space"));
    try testing.expectEqual(zui.Key.super, browser_input.logicalKey("Meta", "MetaLeft"));
    try testing.expectEqual(zui.Key.volume_up, browser_input.logicalKey("AudioVolumeUp", "AudioVolumeUp"));
    try testing.expectEqual(zui.Key.f24, browser_input.logicalKey("F24", "F24"));
    try testing.expectEqual(zui.Key.numpad_1, browser_input.logicalKey("1", "Numpad1"));
    try testing.expectEqual(zui.Key.end, browser_input.logicalKey("End", "Numpad1"));
    try testing.expectEqual(zui.Key.numpad_add, browser_input.logicalKey("+", "NumpadAdd"));
    try testing.expectEqual(zui.Key.numpad_enter, browser_input.logicalKey("Enter", "NumpadEnter"));
    try testing.expectEqual(zui.Key.enter, browser_input.logicalKey("Enter", "Enter"));
    try testing.expectEqual(zui.Key.unidentified, browser_input.logicalKey("LaunchMail", "LaunchMail"));
    try testing.expectEqual(0, browser_input.scancode(""));
    try testing.expect(browser_input.scancode("KeyA") != browser_input.scancode("KeyB"));
    try testing.expectEqual(zui.Modifiers{ .control = true, .super = true }, browser_input.modifiers(0b1010));
    try testing.expectEqual(zui.Modifiers{ .shift = true, .caps_lock = true, .num_lock = true }, browser_input.modifiers(0b110_0001));
}

test "AltGr, which a Windows layout reports with Control and Alt, is AltGr alone" {
    try testing.expectEqual(zui.Modifiers{ .alt_graph = true, .shift = true }, browser_input.modifiers(0b1_0111));
    try testing.expectEqual(zui.Modifiers{ .alt_graph = true, .control = true }, browser_input.modifiers(0b1_0010));
}

test "a browser's code is the physical key of its name, whatever the layout" {
    for ([_]struct { []const u8, zui.PhysicalKey }{
        .{ "KeyW", .key_w },
        .{ "Digit1", .digit_1 },
        .{ "F13", .f13 },
        .{ "ShiftLeft", .shift_left },
        .{ "Numpad0", .numpad_0 },
        .{ "NumpadEnter", .numpad_enter },
        .{ "IntlBackslash", .intl_backslash },
        .{ "Lang1", .lang1 },
        .{ "AudioVolumeUp", .audio_volume_up },
        .{ "", .unidentified },
        .{ "LaunchMail", .unidentified },
    }) |case| try testing.expectEqual(case[1], browser_input.physicalKey(case[0]));
    const z_on_a_french_layout = browser_input.keyEvent("z", "KeyW", 0, true, 5);
    try testing.expectEqual(zui.Key.z, z_on_a_french_layout.key);
    try testing.expectEqual(zui.PhysicalKey.key_w, z_on_a_french_layout.physical);
    try testing.expect(z_on_a_french_layout.repeat);
}

test "a browser's pointers, buttons and wheel are zui's" {
    try testing.expectEqual(zui.PointerId.mouse, browser_input.pointerId(.mouse, 1));
    try testing.expect(browser_input.pointerId(.touch, 0) != .mouse);
    try testing.expect(browser_input.pointerId(.pen, std.math.maxInt(u32)) != .mouse);
    try testing.expectEqual(zui.PointerKind.touch, browser_input.pointerKind(1));
    try testing.expectEqual(zui.Button.secondary, browser_input.button(2));
    try testing.expectEqual(zui.Button.back, browser_input.button(3));
    try testing.expectEqual(null, browser_input.button(6));
    try testing.expectEqual(zui.Buttons.of(&.{ .secondary, .middle, .forward }), browser_input.buttons(0b1_0110));
    try testing.expectEqual(zui.WheelUnit.units, browser_input.wheel(.{ 0, 0 }, .{ 0, 1 }, 0, 0, 0).unit);
    try testing.expectEqual(zui.WheelUnit.lines, browser_input.wheel(.{ 0, 0 }, .{ 0, 1 }, 1, 0, 0).unit);
    try testing.expectEqual(zui.WheelUnit.pages, browser_input.wheel(.{ 0, 0 }, .{ 0, 1 }, 2, 0, 0).unit);
}

test "a pen carries its twist, its eraser presses as the primary button, and only a touch has a contact" {
    const erasing = browser_input.pointer(.{ .id = 3, .kind = 3, .position = .{ 1, 2 }, .buttons = 32, .twist_degrees = 180, .contact_css_pixels = .{ 1, 1 }, .at_milliseconds = 1 });
    try testing.expectEqual(zui.PointerKind.eraser, erasing.kind);
    try testing.expectEqual(browser_input.pointerId(.pen, 3), erasing.id);
    try testing.expectEqual(zui.Buttons.of(&.{.primary}), erasing.buttons);
    try testing.expectEqual(zui.Button.primary, browser_input.button(5));
    try testing.expectApproxEqAbs(std.math.pi, erasing.twist, 1e-6);
    try testing.expectEqualDeep([2]f32{ 0, 0 }, erasing.contact);
    try testing.expectEqualDeep([2]f32{ 20, 24 }, browser_input.pointer(.{ .id = 4, .kind = 1, .position = .{ 1, 2 }, .contact_css_pixels = .{ 20, 24 }, .at_milliseconds = 1 }).contact);
}

test "every cursor has a CSS name of its own" {
    const cursors = std.enums.values(zui.Cursor);
    for (cursors, 0..) |cursor, index| {
        try testing.expect(browser_input.cursorName(cursor).len > 0);
        for (cursors[0..index]) |earlier| try testing.expect(!std.mem.eql(u8, browser_input.cursorName(earlier), browser_input.cursorName(cursor)));
    }
    try testing.expectEqualStrings("not-allowed", browser_input.cursorName(.not_allowed));
}

const DemoCommand = DemoUi.RenderCommand;
const demo_params: zui.FrameParams = .{ .now = .zero, .viewport = .{ 200, 100 }, .scale = @splat(2) };

fn sceneOf(builder: *zui_draw.SceneBuilder(DemoCommand), text: *const Text, list: []const DemoCommand) zui_draw.SceneBuilder(DemoCommand).Scene {
    var fonts: zui_glyphs.Fonts = .of(text);
    builder.build(list, &.{}, demo_params, &fonts, .{});
    return builder.scene();
}

test "text in a font the page did not hand over is not drawn" {
    var text = try textWith(&.{zui_fonts.atkinson_hyperlegible_regular});
    defer text.deinit(testing.allocator);
    var builder: zui_draw.SceneBuilder(DemoCommand) = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    const line: DemoCommand = .{ .bounds = .{ .width = 12, .height = 16 }, .id = 1, .payload = .{ .text = .{ .content = "x", .style = .{ .size = 16, .color = .white, .font = 1 }, .line = 0 } } };
    const scene = sceneOf(&builder, &text, &.{line});
    try testing.expectEqual(0, scene.primitives.len);
    try testing.expectEqual(1, scene.diagnostics.texts_without_font);
}

test "TrueType text is a glyph primitive for each inked glyph, where the layout puts it, from the atlas" {
    var text = try textWith(&.{zui_fonts.atkinson_hyperlegible_regular});
    defer text.deinit(testing.allocator);
    var builder: zui_draw.SceneBuilder(DemoCommand) = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    const line: DemoCommand = .{ .bounds = .{ .x = 10, .y = 0, .width = 80, .height = 20 }, .id = 1, .payload = .{ .text = .{ .content = "Hi you", .style = .{ .size = 16, .color = .white, .font = 0, .letter_spacing = 1 }, .line = 0 } } };
    const glyphs = sceneOf(&builder, &text, &.{line}).primitives;
    try testing.expectEqual(5, glyphs.len);
    var layout = zui_glyphs.layOut(&text, "Hi you", line.payload.text.style, .pixel_grid).?;
    var index: usize = 0;
    while (layout.next()) |glyph| {
        if (glyph.codepoint == ' ') continue;
        try testing.expectEqual(zui_draw.Kind.glyph, glyphs[index].kind());
        const pen = @round((10 + glyph.pen_x) * demo_params.scale[0]);
        try testing.expect(@abs(glyphs[index].glyph.bounds[0] - pen) < 4);
        index += 1;
    }
}

test {
    _ = host;
    _ = browser_host;
    _ = @import("page_text_input.zig");
    _ = @import("stepped_io.zig");
    _ = @import("text.zig");
}
