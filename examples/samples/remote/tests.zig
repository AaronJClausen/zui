const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const support = @import("support");
const Served = @import("served.zig").Served;
const Viewer = @import("viewer.zig").Viewer;
const ui_types = @import("ui.zig");

const testing = std.testing;
const Io = std.Io;

/// The longest any test here waits for the other end of a connection.
const patience_ns = 10 * std.time.ns_per_s;

fn awakeNow(io: Io) zui.Instant {
    return .fromTimestamp(Io.Timestamp.now(io, .awake));
}

/// A window's host that reports what a test posts, and waits at most a few
/// milliseconds, so a test's loop never blocks on it.
const FakeHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    io: Io,
    woken: Io.Event = .unset,
    posted: [8]zui.Event = undefined,
    posted_count: usize = 0,

    fn post(host: *FakeHost, events: []const zui.Event) void {
        @memcpy(host.posted[host.posted_count..][0..events.len], events);
        host.posted_count += events.len;
    }

    pub fn zuiPoll(host: *FakeHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        record.begin(.{ .now = awakeNow(host.io), .viewport = .{ 400, 300 } });
        for (host.posted[0..host.posted_count]) |event| record.append(event);
        host.posted_count = 0;
        return true;
    }

    pub fn zuiWaker(host: *FakeHost) zui.Waker {
        return .{ .context = host, .wakeFn = wake };
    }

    pub fn zuiWait(host: *FakeHost, _: zui.NextFrame) void {
        const deadline = awakeNow(host.io).addNanoseconds(20 * std.time.ns_per_ms);
        host.woken.waitTimeout(host.io, .{ .deadline = .{ .raw = .{ .nanoseconds = deadline.nanoseconds }, .clock = .awake } }) catch {};
        host.woken.reset();
    }

    pub fn zuiSurface(_: *FakeHost, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 400, 300 } });
    }

    pub fn zuiApply(_: *FakeHost, _: zui.WindowId, _: zui.HostRequests) void {}

    fn wake(context: *anyopaque) void {
        const host: *FakeHost = @ptrCast(@alignCast(context));
        host.woken.set(host.io);
    }
};

/// Keeps the texts of the last frame it was given, whichever side drew it.
const FakeRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    frames: u32 = 0,
    texts: [2048]u8 = undefined,
    texts_len: usize = 0,

    pub fn zuiSubmit(renderer: *FakeRenderer, _: zui.Surface, frame: anytype) !void {
        renderer.frames += 1;
        renderer.texts_len = 0;
        for (frame.commands()) |command| switch (command.payload) {
            .text => |text| {
                if (renderer.texts_len + text.content.len + 1 > renderer.texts.len) continue;
                @memcpy(renderer.texts[renderer.texts_len..][0..text.content.len], text.content);
                renderer.texts[renderer.texts_len + text.content.len] = 0;
                renderer.texts_len += text.content.len + 1;
            },
            else => {},
        };
    }

    fn shows(renderer: *const FakeRenderer, content: []const u8) bool {
        var texts = std.mem.splitScalar(u8, renderer.texts[0..renderer.texts_len], 0);
        while (texts.next()) |text| if (std.mem.eql(u8, text, content)) return true;
        return false;
    }
};

const Rig = struct {
    io: Io,
    host: FakeHost,
    renderer: FakeRenderer = .{},
    text: ui_types.Text = .{},
    viewer: Viewer = undefined,

    fn start(rig: *Rig, address: Io.net.IpAddress) !void {
        try rig.viewer.start(testing.allocator, rig.io, &rig.text, address, rig.host.zuiWaker());
    }

    fn turnUntil(rig: *Rig, comptime what: []const u8, done: *const fn (*Rig) bool) !void {
        const started = awakeNow(rig.io);
        while (!done(rig)) {
            if (awakeNow(rig.io).nanoseconds -| started.nanoseconds > patience_ns) {
                std.debug.print("gave up waiting for {s}; the viewer is {t}\n", .{ what, rig.viewer.state });
                return error.NeverHappened;
            }
            if (!try rig.viewer.turn(&rig.host, &rig.renderer)) return error.WindowClosed;
        }
    }

    fn showing(rig: *Rig, comptime content: []const u8) !void {
        try rig.turnUntil("\"" ++ content ++ "\"", struct {
            fn done(waiting: *Rig) bool {
                return waiting.renderer.shows(content);
            }
        }.done);
    }

    /// Posts `events` and turns until a frame has come back and been drawn.
    fn post(rig: *Rig, events: []const zui.Event) !void {
        const before = rig.viewer.client.framesReceived();
        rig.host.post(events);
        const started = awakeNow(rig.io);
        while (rig.viewer.client.framesReceived() == before) {
            if (awakeNow(rig.io).nanoseconds -| started.nanoseconds > patience_ns) return error.NoAnswer;
            if (!try rig.viewer.turn(&rig.host, &rig.renderer)) return error.WindowClosed;
        }
        if (!try rig.viewer.turn(&rig.host, &rig.renderer)) return error.WindowClosed;
    }

    /// Where the application drew `content`, which is where a pointer reaches the button around it.
    fn centerOf(rig: *Rig, content: []const u8) ?[2]f32 {
        for (rig.viewer.client.shownFrame().commands()) |command| {
            if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) {
                return .{ command.bounds.x + command.bounds.width / 2, command.bounds.y + command.bounds.height / 2 };
            }
        }
        return null;
    }

    fn click(rig: *Rig, content: []const u8) !void {
        const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = rig.centerOf(content) orelse return error.NothingDrawnThere, .at = awakeNow(rig.io) };
        try rig.post(&.{.{ .pointer_move = .{ .pointer = pointer } }});
        try rig.post(&.{.{ .pointer_down = .{ .pointer = pointer } }});
        try rig.post(&.{.{ .pointer_up = .{ .pointer = pointer } }});
    }
};

fn listener(io: Io) !Io.net.Server {
    var address: Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    return address.listen(io, .{});
}

/// The served application's side: it takes the viewer's connection, which the viewer makes while the test turns it, and runs until it ends.
fn serve(session: *zui_app.Session(Served), server: *Io.net.Server, io: Io) void {
    const connection = server.accept(io) catch return;
    session.host.attach(testing.allocator, connection) catch return;
    while (session.frame() catch false) {}
}

test "the application runs in one process, is drawn in another, and takes clicks back" {
    const io = testing.io;
    var server = try listener(io);
    defer server.deinit(io);

    var session: zui_app.Session(Served) = undefined;
    try session.start(.{ .gpa = testing.allocator, .io = io }, .{});
    var session_stopped = false;
    defer if (!session_stopped) session.stop();

    var rig: Rig = .{ .io = io, .host = .{ .io = io } };
    try rig.start(server.socket.address);
    var viewer_stopped = false;
    defer if (!viewer_stopped) rig.viewer.stop();
    try testing.expectEqual(.connecting, rig.viewer.state);

    var application: Io.Group = .init;
    try application.concurrent(io, serve, .{ &session, &server, io });
    defer application.cancel(io);

    try rig.showing("Target 21.0 degrees");
    try testing.expectEqual(.live, rig.viewer.state);

    try rig.click("Warmer");
    try rig.showing("Target 21.5 degrees");
    try testing.expectEqual(215, session.app.target_tenths);

    rig.viewer.stop();
    viewer_stopped = true;
    try application.await(io);
    try testing.expect(!session.host.connected());
    session.stop();
    session_stopped = true;
}

test "nothing listening is told in the window, not by a crash" {
    const io = testing.io;
    var server = try listener(io);
    const address = server.socket.address;
    server.deinit(io);

    var rig: Rig = .{ .io = io, .host = .{ .io = io } };
    try rig.start(address);
    defer rig.viewer.stop();
    try rig.showing("Could not connect");
    try testing.expectEqual(.failed, rig.viewer.state);
}

test "a connection that never draws is waited on, and one that ends is told" {
    const io = testing.io;
    var server = try listener(io);
    defer server.deinit(io);

    var rig: Rig = .{ .io = io, .host = .{ .io = io } };
    try rig.start(server.socket.address);
    defer rig.viewer.stop();
    const accepted = try server.accept(io);
    try rig.showing("Waiting for the first frame");
    try testing.expectEqual(.waiting_for_first_frame, rig.viewer.state);

    accepted.close(io);
    try rig.showing("Connection closed");
    try testing.expectEqual(.closed, rig.viewer.state);
}

test "an application measured with other fonts is refused in the window" {
    const io = testing.io;
    var server = try listener(io);
    defer server.deinit(io);

    var session: zui_app.Session(Served) = undefined;
    try session.start(.{ .gpa = testing.allocator, .io = io }, .{});
    defer session.stop();
    session.host.fingerprint = 1;

    var rig: Rig = .{ .io = io, .host = .{ .io = io } };
    try rig.start(server.socket.address);
    var viewer_stopped = false;
    defer if (!viewer_stopped) rig.viewer.stop();
    var application: Io.Group = .init;
    try application.concurrent(io, serve, .{ &session, &server, io });
    defer application.cancel(io);

    try rig.showing("The fonts differ");
    try testing.expectEqual(.failed, rig.viewer.state);
    rig.viewer.stop();
    viewer_stopped = true;
    try application.await(io);
}

test "the served panel is legible, fits, can be hit and goes idle in every view" {
    const Harness = support.Harness(Served);
    var harness: Harness = .{ .gpa = testing.allocator, .io = testing.io };
    try harness.app.setUp(&harness.text);
    try harness.open();
    defer harness.close();
    try harness.expectGoodInEveryView();
    try testing.expect(harness.shows("Target 21.0 degrees"));

    try harness.click(Served.warmer_id);
    try harness.settle();
    try testing.expect(harness.shows("Target 21.5 degrees"));
    harness.app.target_tenths = 120;
    try harness.settle();
    try testing.expect(harness.shows("Idle"));
    try harness.expectGood();
}
