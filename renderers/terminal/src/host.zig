const std = @import("std");
const zui = @import("zui");
const Terminal = @import("terminal.zig").Terminal;
const InputDecoder = @import("input.zig").InputDecoder;
const cell_scale = @import("cells.zig").scale;
const presentation = @import("presentation.zig");

/// What a `HostWith` host does beyond the contract.
pub const HostOptions = struct {
    /// Chords that end the run after the frame they arrive in. They still
    /// reach the application as keys first.
    closing_chords: []const zui.Chord = &.{},
};

/// zui's host contract on the terminal the process runs in, with no
/// closing chords: `HostWith(.{})`.
pub const Host = HostWith(.{});

/// zui's host contract on the terminal the process runs in: raw mode on
/// the alternate screen, input decoded from the bytes the terminal sends,
/// waits until input, a resize, a wake or the instant `nextFrame` names.
/// It keeps a frame clock at 60 Hz: a terminal reports no vblank, so a tick
/// is every sixtieth of a second from `init`, a record predicts the next
/// one, `.next_display_frame` waits for it, and a frame is shown when its
/// bytes are flushed, inside synchronized output so the terminal shows it
/// whole. A resize appends `.redraw` to the next record. Its surface is
/// `.terminal`: the window's size in cells and a writer on stdout, which `zui_terminal.Renderer` draws through. Its records declare
/// the cell as their scale, `zui_terminal.scale`, and a viewport of the
/// cells at that scale and the record's zoom. Ctrl+C reaches the
/// application as a key and a `.terminate_requested` lifecycle event, and
/// the run ends after the record that carries it; so it does after one of
/// `options.closing_chords` and after `close`. The window's title, size
/// and visibility are the terminal's own.
///
/// ```zig
/// const App = struct {
///     pub const Host = zui_terminal.HostWith(.{ .closing_chords = &.{.{ .key = .q, .modifiers = .{ .control = true } }} });
///     pub const Renderer = zui_terminal.Renderer;
///     pub const Text = zui_truetype.Text;
///     // ...
/// };
/// ```
pub fn HostWith(comptime options: HostOptions) type {
    return struct {
        const Self = @This();

        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.terminal);
        pub const zui_capabilities: zui.HostCapabilities = .{};

        io: std.Io,
        terminal: Terminal,
        decoder: InputDecoder = .{},
        output: presentation.StampedOutput,
        frame_clock: presentation.TickClock = .{},
        output_buffer: [64 * 1024]u8 = undefined,
        read_buffer: [4096]u8 = undefined,
        closed: bool = false,

        pub fn init(self: *Self, io: std.Io, window: zui.WindowOptions) !void {
            _ = window;
            self.initOn(io, try Terminal.enter(io));
        }

        /// `init` on a terminal that `Terminal.attach` made, which a program
        /// drives over pipes or a pseudo-terminal.
        pub fn initOn(self: *Self, io: std.Io, terminal: Terminal) void {
            self.* = .{ .io = io, .terminal = terminal, .output = undefined };
            self.output = .init(terminal.stdout, io, &self.output_buffer);
            self.frame_clock = .{ .origin = terminal.now() };
        }

        pub fn deinit(self: *Self) void {
            self.terminal.leave();
            self.* = undefined;
        }

        /// Ends the run after this frame.
        pub fn close(self: *Self) void {
            self.closed = true;
        }

        pub fn zuiPoll(self: *Self, window: zui.WindowId, record: *zui.RecordBuilder) bool {
            std.debug.assert(window == .main);
            const at = self.terminal.now();
            self.decoder.feed(self.terminal.readAvailable(&self.read_buffer), at);
            if (!self.recordDecoded(at, self.terminal.size(), record)) return false;
            if (self.terminal.takeResize()) record.append(.redraw);
            return true;
        }

        /// Ends a wait from any thread; a wake while the loop is not waiting
        /// ends its next one.
        pub fn zuiWaker(self: *Self) zui.Waker {
            return self.terminal.waker();
        }

        /// Returns at once once the run is ending, so the poll that ends it
        /// comes without waiting for input.
        pub fn zuiWait(self: *Self, next: zui.NextFrame) void {
            if (self.closed) return;
            self.terminal.wait(switch (next) {
                .next_display_frame => .{ .at = self.frame_clock.nextTickAfter(self.terminal.now()) },
                else => next,
            });
        }

        /// A fixed 60 Hz: the next tick, the interval and the last frame
        /// flushed. A terminal is always ready for a frame; a write to a slow
        /// one blocks the submit instead.
        pub fn zuiFrameClock(self: *Self, window: zui.WindowId) zui.FrameClock {
            std.debug.assert(window == .main);
            return .{
                .predicted = self.frame_clock.nextTickAfter(self.terminal.now()),
                .refresh_ns = presentation.refresh_ns,
                .shown = self.output.lastShown(),
            };
        }

        /// Names the frame the next flush of the output shows.
        pub fn zuiPresenting(self: *Self, window: zui.WindowId, frame: zui.PresentedFrame) void {
            std.debug.assert(window == .main);
            self.output.expectFlushOf(frame.frame);
        }

        pub fn zuiSurface(self: *Self, window: zui.WindowId) zui.Surface {
            std.debug.assert(window == .main);
            return self.terminal.surface(self.output.writer());
        }

        /// A terminal has no cursor shapes, and the renderer puts its cursor at the text input's caret.
        pub fn zuiApply(_: *Self, window: zui.WindowId, _: zui.HostRequests) void {
            std.debug.assert(window == .main);
        }

        fn recordDecoded(self: *Self, at: zui.Instant, size_in_cells: [2]u16, record: *zui.RecordBuilder) bool {
            if (self.closed) return false;
            const zoom = record.params.zoom;
            record.begin(.{ .now = at, .predicted = self.frame_clock.nextTickAfter(at), .scale = cell_scale, .viewport = .{
                @as(f32, @floatFromInt(size_in_cells[0])) / (cell_scale[0] * zoom),
                @as(f32, @floatFromInt(size_in_cells[1])) / (cell_scale[1] * zoom),
            } });
            record.dropped_events +|= self.decoder.dropped_events;
            record.dropped_text_bytes +|= self.decoder.dropped_text_bytes;
            for (self.decoder.take()) |event| {
                switch (event) {
                    .text => |text| record.appendText(text),
                    else => record.append(zoomedOut(event, zoom)),
                }
                if (endsTheRun(event)) self.closed = true;
            }
            return true;
        }

        fn zoomedOut(decoded: zui.Event, zoom: f32) zui.Event {
            var event = decoded;
            switch (event) {
                .pointer_down, .pointer_up => |*press| press.pointer.position = .{ press.pointer.position[0] / zoom, press.pointer.position[1] / zoom },
                .pointer_move => |*move| move.pointer.position = .{ move.pointer.position[0] / zoom, move.pointer.position[1] / zoom },
                .wheel => |*wheel| wheel.position = .{ wheel.position[0] / zoom, wheel.position[1] / zoom },
                else => {},
            }
            return event;
        }

        fn endsTheRun(event: zui.Event) bool {
            return switch (event) {
                .lifecycle => |change| change == .terminate_requested,
                .key_down => |key| for (options.closing_chords) |chord| {
                    if (chord.key == key.key and chord.modifiers == key.modifiers) break true;
                } else false,
                else => false,
            };
        }
    };
}

fn testHost(comptime options: HostOptions) HostWith(options) {
    return .{ .io = std.testing.io, .terminal = undefined, .output = undefined };
}

test "a poll records what was typed in a viewport of whole cells" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    host.decoder.feed("hé", .zero);
    try std.testing.expect(host.recordDecoded(.fromNanoseconds(5), .{ 10, 3 }, &builder));
    try std.testing.expectEqual([2]f32{ 80, 48 }, builder.params.viewport);
    try std.testing.expectEqual([2]f32{ 1.0 / 8.0, 1.0 / 16.0 }, builder.params.scale);
    try std.testing.expectEqual(zui.Instant.fromNanoseconds(5), builder.params.now);
    const recorded = builder.events();
    try std.testing.expectEqual(zui.Key.h, recorded[0].key_down.key);
    try std.testing.expectEqualStrings("hé", recorded[recorded.len - 1].text);
    try std.testing.expect(recorded[recorded.len - 1].text.ptr == builder.text_buffer.ptr);
}

test "a record predicts the next tick of its frame clock, after the instant it was polled" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    try std.testing.expect(host.recordDecoded(.fromNanoseconds(5), .{ 10, 3 }, &builder));
    try std.testing.expectEqual(zui.Instant.fromNanoseconds(presentation.refresh_ns), builder.params.predicted.?);
    host.frame_clock.origin = .fromNanoseconds(100);
    try std.testing.expect(host.recordDecoded(.fromNanoseconds(100 + presentation.refresh_ns), .{ 10, 3 }, &builder));
    try std.testing.expectEqual(zui.Instant.fromNanoseconds(100 + 2 * presentation.refresh_ns), builder.params.predicted.?);
}

test "close ends the run at the next poll" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    try std.testing.expect(host.recordDecoded(.zero, .{ 10, 3 }, &builder));
    host.close();
    try std.testing.expect(!host.recordDecoded(.zero, .{ 10, 3 }, &builder));
}

test "Ctrl+C reaches the application, then ends the run" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    host.decoder.feed("\x03", .zero);
    try std.testing.expect(host.recordDecoded(.zero, .{ 10, 3 }, &builder));
    const recorded = builder.events();
    try std.testing.expectEqual(zui.Key.c, recorded[0].key_down.key);
    try std.testing.expectEqual(zui.Lifecycle.terminate_requested, recorded[1].lifecycle);
    try std.testing.expect(!host.recordDecoded(.zero, .{ 10, 3 }, &builder));
}

test "Ctrl+Q is only a key, unless it is a closing chord" {
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    var plain = testHost(.{});
    plain.decoder.feed("\x11", .zero);
    try std.testing.expect(plain.recordDecoded(.zero, .{ 10, 3 }, &builder));
    try std.testing.expectEqual(zui.Key.q, builder.events()[0].key_down.key);
    try std.testing.expect(plain.recordDecoded(.zero, .{ 10, 3 }, &builder));

    var closing = testHost(.{ .closing_chords = &.{.{ .key = .q, .modifiers = .{ .control = true } }} });
    closing.decoder.feed("q\x11", .zero);
    try std.testing.expect(closing.recordDecoded(.zero, .{ 10, 3 }, &builder));
    try std.testing.expectEqual(zui.Key.q, builder.events()[2].key_down.key);
    try std.testing.expect(!closing.recordDecoded(.zero, .{ 10, 3 }, &builder));
}

test "text the decoder could not hold is counted in the record" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    host.decoder.feed("\x1b[200~", .zero);
    for (0..InputDecoder.text_capacity + 5) |_| host.decoder.feed("a", .zero);
    host.decoder.feed("\x1b[201~", .zero);
    try std.testing.expect(host.recordDecoded(.zero, .{ 10, 3 }, &builder));
    try std.testing.expectEqual(@as(u32, 5 + InputDecoder.text_capacity - text.len), builder.dropped_text_bytes);
}

test "at a zoom, a wheel notch stays one step and only its position shrinks" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    builder.params.zoom = 2;
    host.decoder.feed("\x1b[<65;3;2M", .zero);
    try std.testing.expect(host.recordDecoded(.zero, .{ 10, 3 }, &builder));
    const wheel = builder.events()[0].wheel;
    try std.testing.expectEqual([2]f32{ 10, 12 }, wheel.position);
    try std.testing.expectEqual([2]f32{ 0, 1 }, wheel.delta);
    try std.testing.expectEqual(zui.WheelUnit.steps, wheel.unit);
}

test "at a zoom, the viewport and the pointer shrink by it, over the same cells" {
    var host = testHost(.{});
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    builder.params.zoom = 2;
    host.decoder.feed("\x1b[<35;3;2M", .zero);
    try std.testing.expect(host.recordDecoded(.zero, .{ 10, 3 }, &builder));
    try std.testing.expectEqual([2]f32{ 40, 24 }, builder.params.viewport);
    try std.testing.expectEqual([2]f32{ 10, 12 }, builder.events()[0].pointer_move.pointer.position);
}
