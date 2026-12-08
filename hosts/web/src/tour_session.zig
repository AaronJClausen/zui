const std = @import("std");
const zui = @import("zui");
const zui_tour = @import("zui_tour");
const zui_truetype = @import("zui_truetype");
const zui_webgl = @import("zui_webgl");

const frame_stream = @import("frame_stream.zig");
const page_session = @import("page_session.zig");
const SteppedIo = TourSession.SteppedIo;

pub const kit = zui_tour.Kit(.{ .Renderer = zui_webgl.Renderer, .FontSystem = zui_truetype.Text, .inspector = false, .renderer_name = "the browser" });
pub const Ui = kit.Ui;
pub const Tour = zui_tour.Tour(kit);

pub const TourSession = page_session.PageSession(struct {
    /// The same wherever the tour runs, since it changes what is drawn: a photo
    /// tile waits to start loading while sixteen tasks hold a thread.
    pub const thread_count = 16;

    pub fn On(comptime Host: type, comptime Renderer: type) type {
        return zui_tour.App(.{ .Host = Host, .Renderer = Renderer, .Text = zui_truetype.Text, .inspector = false, .renderer_name = "the browser" });
    }

    /// Real timings differ from run to run, and the tour draws them.
    pub fn prepare(app: anytype) void {
        app.stopwatch = .{ .steady = .{} };
    }
});

const testing = std.testing;

test "the page's pointers and wheel reach the tour in layout units, as its viewport does" {
    var stepped: SteppedIo = try .init(testing.allocator, testing.io, .{ .thread_count = 1 });
    defer stepped.deinit(testing.allocator);
    const thread: std.Thread = try .spawn(.{}, SteppedIo.runThread, .{ &stepped, 0 });
    defer {
        stepped.stopThreads();
        thread.join();
    }
    const page = try testing.allocator.create(TourSession);
    defer testing.allocator.destroy(page);
    try page.init(testing.allocator, &stepped, .{});
    defer page.deinit();

    page.measured = .{ .viewport = .{ 600, 300 }, .scale = .{ 1, 1 } };
    page.received.begin(.{ .now = .zero, .viewport = .{ 0, 0 } });
    const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 30, 60 }, .at = .zero };
    page.received.append(.{ .pointer_move = .{ .pointer = pointer } });
    page.received.append(.{ .pointer_down = .{ .pointer = pointer, .button = .primary } });
    page.received.append(.{ .wheel = .{ .position = .{ 30, 60 }, .delta = .{ 0, 120 }, .at = .zero } });

    var event_buffer: [8]zui.Event = undefined;
    var text_buffer: [8]u8 = undefined;
    var record: zui.RecordBuilder = .init(&event_buffer, &text_buffer);
    record.params.zoom = 1.5;
    try testing.expect(page.session.host.zuiPoll(.main, &record));
    try testing.expectEqual([2]f32{ 400, 200 }, record.params.viewport);
    try testing.expectEqual([2]f32{ 20, 40 }, record.events()[0].pointer_move.pointer.position);
    try testing.expectEqual([2]f32{ 20, 40 }, record.events()[1].pointer_down.pointer.position);
    try testing.expectEqual([2]f32{ 20, 40 }, record.events()[2].wheel.position);
    try testing.expectEqual([2]f32{ 0, 80 }, record.events()[2].wheel.delta);
}

test "the client holds the largest frame the tour writes" {
    const FrameStream = frame_stream.FrameStream(@import("demo_ui.zig").DemoUi);
    var client: FrameStream = try .init(testing.allocator, .{});
    defer client.deinit(testing.allocator);
    const largest: TourSession.Options = .{};
    _ = try client.roomFor(largest.max_frame_bytes);
}
