const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;

const StreamUi = zui.Context(.{
    .limits = .{ .max_elements = 32, .max_render_commands = 64, .max_streams = 2, .exit_ghost_commands = 16 },
    .commands = .initOne(.transform),
    .stream_paths = .initOne(.pixels_copied),
});

const minimap: zui.Id = .of("minimap");

fn handleOf(number: u32) zui.StreamHandle {
    return .{ .id = @enumFromInt(number), .layer = .none };
}

fn fixedSize(width: f32, height: f32) zui.Sizing2 {
    return .{ .width = .fixed(width), .height = .fixed(height) };
}

const Fixture = struct {
    ui: StreamUi,
    now: zui.Instant = .zero,
    scale: f32 = 1,

    fn init() !Fixture {
        return .{ .ui = try .init(testing.allocator, testing.io) };
    }

    fn deinit(self: *Fixture) void {
        self.ui.deinit(testing.allocator);
    }

    fn begin(self: *Fixture, events: []const zui.Event) *StreamUi {
        self.now = self.now.addNanoseconds(support.frame_interval_ns);
        self.ui.beginFrame(&.{ .params = .{ .now = self.now, .viewport = .{ 400, 300 }, .scale = @splat(self.scale) }, .events = events });
        return &self.ui;
    }

    /// The frame ended and released, readable until the next begins on its
    /// memory.
    fn end(self: *Fixture) *const StreamUi.Frame {
        const frame = self.ui.endFrame();
        self.ui.release(frame);
        return frame;
    }
};

fn streamCommands(frame: *const StreamUi.Frame, buffer: []StreamUi.RenderCommand) []StreamUi.RenderCommand {
    var count: usize = 0;
    for (frame.commands()) |command| if (command.payload == .stream) {
        buffer[count] = command;
        count += 1;
    };
    return buffer[0..count];
}

test "a fit stream takes its natural size, and keeps its proportions in a narrower column" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    const ui = fixture.begin(&.{});
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(96) }, .direction = .top_to_bottom } });
    ui.stream(.{ .handle = handleOf(1), .natural_size = .{ 192, 64 } }, .{ .id = minimap });
    ui.close();
    ui.stream(.{ .handle = handleOf(2), .natural_size = .{ 100, 50 } }, .{ .id = .of("camera") });
    const frame = fixture.end();
    try testing.expectEqual([2]f32{ 96, 32 }, .{ frame.rectOf(minimap).?.width, frame.rectOf(minimap).?.height });
    try testing.expectEqual(100, frame.rectOf(.of("camera")).?.width);
    try testing.expectEqual(50, frame.rectOf(.of("camera")).?.height);
}

test "a stream's placement is its box, its clip and the size that fills it, in pixels" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    fixture.scale = 2;
    const ui = fixture.begin(&.{});
    ui.open(.{ .clip = .both, .layout = .{ .sizing = fixedSize(50, 40), .padding = .all(10) } });
    ui.open(.{ .layout = .{ .sizing = fixedSize(80, 80) } });
    ui.stream(.{ .handle = .{ .id = @enumFromInt(7), .layer = .below } }, .{ .id = minimap, .layout = .{ .sizing = fixedSize(80, 80) } });
    ui.close();
    ui.close();
    const frame = fixture.end();
    var buffer: [4]StreamUi.RenderCommand = undefined;
    const placement = zui.streamPlacementOf(streamCommands(frame, &buffer)[0], frame.params).?;
    try testing.expectEqual(zui.StreamPlacement{
        .stream = @enumFromInt(7),
        .element = minimap.hash,
        .bounds = .{ .origin = .{ 20, 20 }, .size = .{ 160, 160 } },
        .clip = .{ .origin = .{ 20, 20 }, .size = .{ 80, 60 } },
        .scale = 2,
        .pixel_size = .{ 160, 160 },
        .path = .texture,
        .not_layer = .no_layer_free,
    }, placement);
}

test "a transform stretches the size a stream's producer draws at, and a turn alone does not" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    const expected = [_]struct { zui.Transform, u32 }{
        .{ .{ .rotation = 0.7 }, 64 },
        .{ .{ .scale = .{ 1.5, 1.5 }, .rotation = 0.7 }, 96 },
    };
    for (expected) |case| {
        const transform, const side = case;
        const ui = fixture.begin(&.{});
        ui.stream(.{ .handle = handleOf(1) }, .{ .id = minimap, .layout = .{ .sizing = fixedSize(64, 64) }, .effects = &.{ .transform = transform } });
        const frame = fixture.end();
        var buffer: [4]StreamUi.RenderCommand = undefined;
        const placement = zui.streamPlacementOf(streamCommands(frame, &buffer)[0], frame.params).?;
        try testing.expectEqual([2]u32{ side, side }, placement.pixel_size);
        try testing.expectEqual([2]u32{ 64, 64 }, placement.bounds.size);
        try testing.expectEqual(zui.StreamNotLayer.not_asked, placement.not_layer);
    }
}

test "a second element showing a stream is drawn without a placement, and counts once toward max_streams" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    const ui = fixture.begin(&.{});
    for ([_]u32{ 1, 1, 2, 3 }) |number| ui.stream(.{ .handle = handleOf(number) }, .{ .layout = .{ .sizing = fixedSize(10, 10) } });
    const frame = fixture.end();
    var buffer: [4]StreamUi.RenderCommand = undefined;
    const drawn = streamCommands(frame, &buffer);
    try testing.expectEqual(3, drawn.len);
    try testing.expect(zui.streamPlacementOf(drawn[0], frame.params) != null);
    try testing.expectEqual(null, zui.streamPlacementOf(drawn[1], frame.params));
    try testing.expect(zui.streamPlacementOf(drawn[2], frame.params) != null);
    try testing.expect(frame.diagnostics.exceeded.contains(.max_streams));
    try testing.expectEqual(3, frame.diagnostics.needed.get(.max_streams));
}

test "a stream outside its clip is neither drawn nor counted" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    const ui = fixture.begin(&.{});
    ui.open(.{ .clip = .both, .layout = .{ .sizing = fixedSize(20, 20), .direction = .top_to_bottom } });
    ui.box(.{ .layout = .{ .sizing = .{ .height = .{ .min = 40, .max = 40 } } } });
    ui.stream(.{ .handle = handleOf(1) }, .{ .layout = .{ .sizing = .{ .width = .fixed(20), .height = .{ .min = 20, .max = 20 } } } });
    ui.close();
    const frame = fixture.end();
    var buffer: [4]StreamUi.RenderCommand = undefined;
    try testing.expectEqual(0, streamCommands(frame, &buffer).len);
    try testing.expectEqual(0, frame.diagnostics.needed.get(.max_streams));
}

test "an element leaving with an exit animation leaves its stream at once" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    for (0..3) |frame_index| {
        const ui = fixture.begin(&.{});
        if (frame_index < 2) {
            ui.open(.{ .id = .of("panel"), .exit = .{ .seconds = 1 }, .decoration = .{ .background = .white } });
            ui.stream(.{ .handle = handleOf(1) }, .{ .layout = .{ .sizing = fixedSize(20, 20) } });
            ui.close();
        }
        const frame = fixture.end();
        var buffer: [4]StreamUi.RenderCommand = undefined;
        try testing.expectEqual(@as(usize, if (frame_index < 2) 1 else 0), streamCommands(frame, &buffer).len);
        try testing.expect(frame.commands().len != 0);
    }
}

const pointer_id: zui.PointerId = @enumFromInt(1);

fn mouseAt(position: [2]f32) zui.Pointer {
    return .{ .id = pointer_id, .kind = .mouse, .position = position, .at = .zero };
}

fn declareInputStream(ui: *StreamUi, interactive: bool) void {
    ui.open(.{ .layout = .{ .padding = .all(50) } });
    ui.stream(.{ .handle = handleOf(1) }, .{
        .id = minimap,
        .interactive = interactive,
        .focusable = interactive,
        .layout = .{ .sizing = fixedSize(100, 100) },
        .effects = &.{ .transform = .{ .scale = .{ 2, 2 }, .origin = .{ 0, 0 } } },
    });
    ui.close();
}

test "streamInput yields the events over a stream or pressed on it, in order, in its own units" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    declareInputStream(fixture.begin(&.{}), true);
    _ = fixture.end();

    const ui = fixture.begin(&.{
        .{ .pointer_move = .{ .pointer = mouseAt(.{ 10, 10 }) } },
        .{ .pointer_move = .{ .pointer = mouseAt(.{ 70, 90 }) } },
        .{ .pointer_down = .{ .pointer = mouseAt(.{ 70, 90 }) } },
        .{ .pointer_move = .{ .pointer = mouseAt(.{ 10, 50 }) } },
        .{ .pointer_up = .{ .pointer = mouseAt(.{ 10, 50 }) } },
        .{ .pointer_move = .{ .pointer = mouseAt(.{ 12, 50 }) } },
    });
    var events = ui.streamInput(minimap);
    try testing.expectApproxEqAbs(2, events.pixelsPerUnit(), 1e-4);
    const first = events.next().?.pointer_move.pointer.position;
    try testing.expectApproxEqAbs(10, first[0], 1e-4);
    try testing.expectApproxEqAbs(20, first[1], 1e-4);
    try testing.expect(events.next().? == .pointer_down);
    const dragged = events.next().?.pointer_move.pointer.position;
    try testing.expectApproxEqAbs(-20, dragged[0], 1e-4);
    try testing.expect(events.next().? == .pointer_up);
    try testing.expectEqual(null, events.next());
    declareInputStream(ui, true);
    _ = fixture.end();
}

test "streamInput yields keys and text only while the stream is focused, and nothing for one that takes no input" {
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    declareInputStream(fixture.begin(&.{}), true);
    fixture.ui.requestFocus(minimap);
    _ = fixture.end();
    {
        const ui = fixture.begin(&.{ .{ .text = "a" }, .{ .text = "bc" }, .{ .key_down = .{ .key = .tab, .at = .zero } } });
        var events = ui.streamInput(minimap);
        try testing.expectEqualStrings("a", events.next().?.text);
        try testing.expectEqualStrings("bc", events.next().?.text);
        try testing.expectEqual(zui.Key.tab, events.next().?.key_down.key);
        try testing.expectEqual(null, events.next());
        var unnamed = ui.streamInput(.none);
        try testing.expectEqual(null, unnamed.next());
        ui.requestFocus(.none);
        declareInputStream(ui, true);
        _ = fixture.end();
    }
    {
        const ui = fixture.begin(&.{.{ .text = "d" }});
        var events = ui.streamInput(minimap);
        try testing.expectEqual(null, events.next());
        declareInputStream(ui, false);
        _ = fixture.end();
    }
    const ui = fixture.begin(&.{.{ .pointer_move = .{ .pointer = mouseAt(.{ 70, 90 }) } }});
    var events = ui.streamInput(minimap);
    try testing.expectEqual(null, events.next());
    _ = fixture.end();
}

test "a stream producer of no stream is never placed nor given a frame" {
    const producer: zui.StreamProducer = .none;
    try testing.expectEqual(null, producer.placement());
    try testing.expectEqual(null, producer.acquire());
    producer.close();
}
