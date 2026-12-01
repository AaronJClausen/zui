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
pub const BrowserPointer = host.BrowserPointer;
pub const PageEnvironment = host.PageEnvironment;
const browser_host = @import("browser_host.zig");
pub const Host = browser_host.Host;
pub const ScheduleKind = browser_host.ScheduleKind;
/// The memory, threads and `Io` an application's module runs on in the
/// browser's worker.
pub const worker = @import("worker.zig");
const browser_input = @import("browser_input.zig");
const zui_webgl = @import("zui_webgl");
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

/// A header and `frames`, the first whole and the rest as changes.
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

const test_canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 100, 100 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };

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

/// The browser's text, handed `fonts` as the page hands them over.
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

/// What a `zui_wire.Host` reads of the records a `RecordStream` sent.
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
    records.builder.appendText("é");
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

/// A source of the kind the tour declares, which delivers values.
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
    const widest: zui.Pointer = .{ .id = @enumFromInt(std.math.maxInt(u32)), .kind = .pen, .position = .{ -1e30, 1e30 }, .at = farthest, .pressure = 0.5, .tilt = .{ 1, -1 } };
    const largest = [_]zui.Event{
        .{ .pointer_down = .{ .pointer = widest, .button = .middle } },
        .{ .key_down = .{ .key = .unidentified, .modifiers = .{ .shift = true, .super = true }, .repeat = true, .scancode = std.math.maxInt(u32), .at = farthest } },
        .{ .environment = .{ .locale = comptime zui.Locale.parse("x" ** zui.Locale.capacity) catch unreachable } },
        .{ .wheel = .{ .position = .{ 1, 2 }, .delta = .{ 3, 4 }, .at = farthest } },
    };
    records.builder.appendText("x" ** DemoUi.limits.max_text_input_bytes);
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
    try testing.expectEqual(zui.Key.unidentified, browser_input.logicalKey("AudioVolumeUp", "AudioVolumeUp"));
    try testing.expectEqual(0, browser_input.scancode(""));
    try testing.expect(browser_input.scancode("KeyA") != browser_input.scancode("KeyB"));
    try testing.expectEqual(zui.Modifiers{ .control = true, .super = true }, browser_input.modifiers(0b1010));
}

test "a browser's pointers, buttons and wheel are zui's" {
    try testing.expectEqual(zui.PointerId.mouse, browser_input.pointerId(.mouse, 1));
    try testing.expect(browser_input.pointerId(.touch, 0) != .mouse);
    try testing.expect(browser_input.pointerId(.pen, std.math.maxInt(u32)) != .mouse);
    try testing.expectEqual(zui.PointerKind.touch, browser_input.pointerKind(1));
    try testing.expectEqual(zui.Button.secondary, browser_input.button(2));
    try testing.expectEqual(null, browser_input.button(3));
    try testing.expectEqualDeep([2]f32{ 0, 40 }, browser_input.wheelDelta(.{ 0, 3 }, 1, .{ 800, 600 }));
    try testing.expectEqualDeep([2]f32{ -800, 600 }, browser_input.wheelDelta(.{ -1, 1 }, 2, .{ 800, 600 }));
    try testing.expectEqualDeep([2]f32{ 2.5, 120 }, browser_input.wheelDelta(.{ 2.5, 120 }, 0, .{ 800, 600 }));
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

/// A page that keeps the last frame it was handed.
const KeptPage = struct {
    frame: zui_webgl.DrawnFrame = undefined,

    pub fn blursBackdrops(_: *KeptPage, _: u32) bool {
        return true;
    }

    pub fn draw(self: *KeptPage, _: u32, frame: *const zui_webgl.DrawnFrame) void {
        self.frame = frame.*;
    }
};

const DemoFrame = struct {
    params: zui.FrameParams,
    list: []const DemoCommand,

    pub fn commands(self: *const DemoFrame) []const DemoCommand {
        return self.list;
    }
};

const DemoPrimitive = zui_draw.Primitives(zui.Color).Primitive;

fn primitivesOf(frame: zui_webgl.DrawnFrame) []const DemoPrimitive {
    std.debug.assert(frame.primitive_bytes == @sizeOf(DemoPrimitive));
    const records: [*]const DemoPrimitive = @ptrCast(@alignCast(frame.primitives));
    return records[0..frame.primitive_count];
}

test "text in a font the page did not hand over is not drawn" {
    var text = try textWith(&.{zui_fonts.atkinson_hyperlegible_regular});
    defer text.deinit(testing.allocator);
    var renderer: zui_webgl.RendererOn(KeptPage) = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = .failing, .surface = test_canvas }, &text);
    defer renderer.deinit();
    const line: DemoCommand = .{ .bounds = .{ .width = 12, .height = 16 }, .id = 1, .payload = .{ .text = .{ .content = "x", .style = .{ .size = 16, .color = .white, .font = 1 }, .line = 0 } } };
    try renderer.zuiSubmit(test_canvas, &DemoFrame{ .params = demo_params, .list = &.{line} });
    try testing.expectEqual(0, renderer.page.frame.primitive_count);
    try testing.expectEqual(1, renderer.diagnostics.texts_without_font);
}

test "TrueType text is a glyph primitive for each inked glyph, where the layout puts it, from the atlas" {
    var text = try textWith(&.{zui_fonts.atkinson_hyperlegible_regular});
    defer text.deinit(testing.allocator);
    var renderer: zui_webgl.RendererOn(KeptPage) = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = .failing, .surface = test_canvas }, &text);
    defer renderer.deinit();
    const line: DemoCommand = .{ .bounds = .{ .x = 10, .y = 0, .width = 80, .height = 20 }, .id = 1, .payload = .{ .text = .{ .content = "Hi you", .style = .{ .size = 16, .color = .white, .font = 0, .letter_spacing = 1 }, .line = 0 } } };
    try renderer.zuiSubmit(test_canvas, &DemoFrame{ .params = demo_params, .list = &.{line} });
    const drawn = renderer.page.frame;
    try testing.expect(drawn.changed_glyph_atlas != null);
    const glyphs = primitivesOf(drawn);
    try testing.expectEqual(5, glyphs.len);
    var layout = @import("zui_glyphs").layOut(&text, "Hi you", line.payload.text.style, .pixel_grid).?;
    var index: usize = 0;
    while (layout.next()) |glyph| {
        if (glyph.codepoint == ' ') continue;
        try testing.expectEqual(zui_draw.Kind.glyph, glyphs[index].kind());
        const pen = @round((10 + glyph.x) * demo_params.scale[0]);
        try testing.expect(@abs(glyphs[index].glyph.bounds[0] - pen) < 4);
        index += 1;
    }
}

test "a material is a batch of its own, its pattern's colors in sRGB's encoding" {
    var text = try textWith(&.{});
    defer text.deinit(testing.allocator);
    var renderer: zui_webgl.RendererOn(KeptPage) = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = .failing, .surface = test_canvas }, &text);
    defer renderer.deinit();
    const backdrop: DemoCommand = .{ .bounds = .{ .width = 200, .height = 100 }, .id = 1, .payload = .{ .rectangle = .{ .color = .black, .corner_radius = .zero } } };
    const material: DemoCommand = .{ .bounds = .{ .x = 10, .y = 20, .width = 40, .height = 30 }, .id = 3, .payload = .{ .material = .{
        .handle = .{ .pattern = .sheen, .first = .rgb(0x336699), .second = .white, .phase = 0.25, .scale = 32 },
        .fallback = .rgb(0x336699),
        .corner_radius = .all(6),
    } } };
    try renderer.zuiSubmit(test_canvas, &DemoFrame{ .params = demo_params, .list = &.{ backdrop, material, backdrop } });
    const drawn = renderer.page.frame;
    try testing.expectEqual(3, drawn.batch_count);
    try testing.expectEqual(zui_webgl.DrawnBatch.none, drawn.batches[0].material);
    try testing.expectEqual(0, drawn.batches[1].material);
    try testing.expectEqual(1, drawn.batches[1].primitive_count);
    try testing.expectEqual(zui_webgl.DrawnBatch.none, drawn.batches[2].material);
    const pattern = drawn.materials[0];
    try testing.expectEqualDeep([4]f32{ 0x33.0 / 255.0, 0x66.0 / 255.0, 0x99.0 / 255.0, 1 }, pattern.first_color);
    try testing.expectEqualDeep([4]f32{ 1, 1, 1, 1 }, pattern.second_color);
    try testing.expectEqualDeep([4]f32{ 40, 30, 32, 0 }, pattern.size_and_scale);
    try testing.expectEqualDeep([4]f32{ 1, 0.25, 0, 0 }, pattern.pattern_and_phase);
    try testing.expectEqualDeep([4]f32{ 20, 40, 100, 100 }, primitivesOf(drawn)[1].rectangle.bounds);
}

test {
    _ = host;
    _ = browser_host;
    _ = @import("stepped_io.zig");
    _ = @import("text.zig");
}
