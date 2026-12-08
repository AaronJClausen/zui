const std = @import("std");
const zui_terminal = @import("zui_terminal");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_app = @import("zui_app");
const builtin = @import("builtin");

const posix = std.posix;

/// Draws into a screen it never shows, and reads each pixel back as the
/// cell that covers it: a cell holding a glyph shows its foreground, an
/// empty one its background.
const ScreenHarness = struct {
    pub const config = zui_terminal.config(.{});

    discarded: std.Io.Writer.Discarding,
    drawn: zui_terminal.Renderer,
    text_contract: zui_terminal.Text = .{},

    fn init(self: *ScreenHarness, gpa: std.mem.Allocator, buffer: []u8) void {
        self.* = .{ .discarded = .init(buffer), .drawn = .{ .gpa = gpa } };
    }

    fn deinit(self: *ScreenHarness) void {
        self.drawn.deinit();
    }

    pub fn renderer(self: *ScreenHarness) *zui_terminal.Renderer {
        return &self.drawn;
    }

    pub fn text(self: *ScreenHarness) *zui_terminal.Text {
        return &self.text_contract;
    }

    pub const scale = zui_terminal.scale;

    pub fn beginDraw(self: *ScreenHarness, size: [2]u32) zui.Surface {
        return .cells(
            .main,
            @intFromFloat(@as(f32, @floatFromInt(size[0])) * scale[0]),
            @intFromFloat(@as(f32, @floatFromInt(size[1])) * scale[1]),
            &self.discarded.writer,
        );
    }

    /// The cell that covers the pixel, a layout unit at the suite's size.
    pub fn pixel(self: *ScreenHarness, x: u32, y: u32) zui.Color {
        const column: i32 = @intFromFloat(@as(f32, @floatFromInt(x)) * scale[0]);
        const row: i32 = @intFromFloat(@as(f32, @floatFromInt(y)) * scale[1]);
        const cell = self.drawn.screen.back.at(column, row);
        return if (cell.codepoint == ' ') cell.background else cell.foreground;
    }
};

test "the renderer passes zui's renderer suite" {
    var discard_buffer: [256]u8 = undefined;
    var harness: ScreenHarness = undefined;
    harness.init(std.testing.allocator, &discard_buffer);
    defer harness.deinit();
    try zui_testing.expectRendererConforms(zui_terminal.Renderer, &harness, .{ .gpa = std.testing.allocator, .io = std.testing.io, .tolerance = 0 });
}

test "the host, its renderer and its text make a zui_app application" {
    const App = struct {
        pub const Host = zui_terminal.Host;
        pub const Renderer = zui_terminal.Renderer;
        pub const Text = zui_terminal.Text;
        const Ui = zui.Context(zui_terminal.config(.{ .limits = .{ .max_elements = 8 } }));

        pub fn zuiDeclare(_: *@This(), _: *Ui) void {}
    };
    comptime zui_app.checkApp(App);
    _ = zui_app.Session(App);
}

/// A host on pipes: what the application types is written to `input`, and
/// each frame presented reads back from `output` as the terminal would
/// receive it.
const PipedHost = struct {
    const Host = zui_terminal.Host;

    terminal_host: Host = undefined,
    screen: zui_terminal.Screen = .{},
    input: [2]posix.fd_t,
    output: [2]posix.fd_t,
    frames_presented: u32 = 0,
    frames_inside_synchronized_output: u32 = 0,
    stray_bytes: usize = 0,

    const begin_synchronized_output = "\x1b[?2026h";
    const end_synchronized_output = "\x1b[?2026l";

    fn init(self: *PipedHost, io: std.Io) !void {
        var input: [2]posix.fd_t = undefined;
        var output: [2]posix.fd_t = undefined;
        if (posix.errno(posix.system.pipe(&input)) != .SUCCESS) return error.PipeFailed;
        errdefer closeAll(&input);
        if (posix.errno(posix.system.pipe(&output)) != .SUCCESS) return error.PipeFailed;
        errdefer closeAll(&output);
        self.* = .{ .input = input, .output = output };
        const terminal = try zui_terminal.Terminal.attach(io, descriptorFile(input[0]), descriptorFile(output[1]));
        self.terminal_host.initOn(io, terminal);
    }

    fn deinit(self: *PipedHost) void {
        self.terminal_host.terminal.leave();
        self.screen.deinit(std.testing.allocator);
        closeAll(&self.input);
        closeAll(&self.output);
    }

    fn descriptorFile(descriptor: posix.fd_t) std.Io.File {
        return .{ .handle = descriptor, .flags = .{ .nonblocking = false } };
    }

    fn closeAll(descriptors: *[2]posix.fd_t) void {
        for (descriptors) |descriptor| _ = posix.system.close(descriptor);
    }

    pub fn host(self: *PipedHost) *Host {
        return &self.terminal_host;
    }

    /// Draws a different cell each frame through the host's writer, as the
    /// renderer does, then counts the frames that arrived whole inside
    /// synchronized output.
    pub fn present(self: *PipedHost, window: zui.WindowId, frame: zui.PresentedFrame) void {
        const surface = self.terminal_host.zuiSurface(window);
        const buffer = self.screen.begin(std.testing.allocator, .{ 4, 2 }, .black) catch return;
        buffer.at(@intCast(frame.frame % 4), 0).codepoint = 'x';
        self.screen.present(surface.path.cells.output) catch return;
        self.frames_presented += 1;

        var arrived: [4096]u8 = undefined;
        const length = posix.read(self.output[0], &arrived) catch return;
        const frame_bytes = arrived[0..length];
        if (std.mem.startsWith(u8, frame_bytes, begin_synchronized_output) and std.mem.endsWith(u8, frame_bytes, end_synchronized_output)) {
            self.frames_inside_synchronized_output += 1;
        } else {
            self.stray_bytes += length;
        }
    }

    fn typeBytes(self: *PipedHost, bytes: []const u8) void {
        _ = posix.system.write(self.input[1], bytes.ptr, bytes.len);
    }
};

fn expectNoPacingViolation(harness: *PipedHost, paced_frames: u32) !void {
    if (try zui_testing.findPacingViolation(zui_terminal.Host, harness, .{ .io = std.testing.io, .paced_frames = paced_frames })) |violation| {
        std.debug.print("{s}\n", .{violation.description()});
        return violation.kind;
    }
}

test "the host passes zui's pacing checks, each frame whole inside synchronized output" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var harness: PipedHost = undefined;
    try harness.init(std.testing.io);
    defer harness.deinit();
    try expectNoPacingViolation(&harness, 8);
    try std.testing.expectEqual(@as(u32, 8), harness.frames_presented);
    try std.testing.expectEqual(harness.frames_presented, harness.frames_inside_synchronized_output);
    try std.testing.expectEqual(@as(usize, 0), harness.stray_bytes);
}

test "sixty frames paced by the next display frame take a second, not more than two" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var harness: PipedHost = undefined;
    try harness.init(std.testing.io);
    defer harness.deinit();
    const started = std.Io.Timestamp.now(std.testing.io, .awake);
    try expectNoPacingViolation(&harness, 60);
    const elapsed_ns: u64 = @intCast(started.durationTo(std.Io.Timestamp.now(std.testing.io, .awake)).nanoseconds);
    const frames_a_second = @as(f64, @floatFromInt(harness.frames_presented)) * std.time.ns_per_s / @as(f64, @floatFromInt(elapsed_ns));
    std.debug.print("terminal host paced {d} frames at {d:.2} frames a second\n", .{ harness.frames_presented, frames_a_second });
    try std.testing.expect(frames_a_second < 61);
    try std.testing.expect(frames_a_second > 30);
}

test "a frame flushed is reported shown at the instant it was flushed" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var harness: PipedHost = undefined;
    try harness.init(std.testing.io);
    defer harness.deinit();
    const host = harness.host();
    try std.testing.expectEqual(null, host.zuiFrameClock(.main).shown);
    const before: zui.Instant = host.terminal.now();
    host.zuiPresenting(.main, .{ .frame = 9, .pixel_size = .{ 4, 2 } });
    harness.present(.main, .{ .frame = 9, .pixel_size = .{ 4, 2 } });
    const shown = host.zuiFrameClock(.main).shown.?;
    try std.testing.expectEqual(@as(u64, 9), shown.frame);
    try std.testing.expect(!shown.at.isBefore(before));
    try std.testing.expect(!host.terminal.now().isBefore(shown.at));
}

test "pointer and wheel reports with their modifiers and buttons reach the record through the host" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var harness: PipedHost = undefined;
    try harness.init(std.testing.io);
    defer harness.deinit();
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);

    harness.typeBytes("\x1b[<16;3;2M\x1b[<36;4;2M\x1b[<16;4;2m\x1b[<68;4;2M\x1b[<129;4;2M");
    try std.testing.expect(harness.terminal_host.zuiPoll(.main, &builder));
    const recorded = builder.events();
    try std.testing.expectEqual(@as(usize, 5), recorded.len);
    try std.testing.expectEqual(zui.Modifiers{ .control = true }, recorded[0].pointer_down.pointer.modifiers);
    try std.testing.expectEqual(zui.Buttons.of(&.{.primary}), recorded[0].pointer_down.pointer.buttons);
    try std.testing.expectEqual(zui.Modifiers{ .shift = true }, recorded[1].pointer_move.pointer.modifiers);
    try std.testing.expectEqual(zui.Buttons.of(&.{.primary}), recorded[1].pointer_move.pointer.buttons);
    try std.testing.expect(recorded[2].pointer_up.pointer.buttons.isEmpty());
    try std.testing.expectEqual(zui.WheelUnit.steps, recorded[3].wheel.unit);
    try std.testing.expectEqual([2]f32{ 0, -1 }, recorded[3].wheel.delta);
    try std.testing.expectEqual(zui.Modifiers{ .shift = true }, recorded[3].wheel.modifiers);
    try std.testing.expectEqual(zui.Button.forward, recorded[4].pointer_down.button);
}

test "a resize appends one redraw to the next record" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var harness: PipedHost = undefined;
    try harness.init(std.testing.io);
    defer harness.deinit();
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);

    try std.testing.expect(harness.terminal_host.zuiPoll(.main, &builder));
    try std.testing.expectEqual(@as(usize, 0), builder.events().len);

    try posix.raise(.WINCH);
    try std.testing.expect(harness.terminal_host.zuiPoll(.main, &builder));
    try std.testing.expectEqual(@as(usize, 1), builder.events().len);
    try std.testing.expectEqual(zui.Event.redraw, builder.events()[0]);

    try std.testing.expect(harness.terminal_host.zuiPoll(.main, &builder));
    try std.testing.expectEqual(@as(usize, 0), builder.events().len);
}

test "an idle wait sleeps through the ticks and ends at a wake or at input" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var harness: PipedHost = undefined;
    try harness.init(std.testing.io);
    defer harness.deinit();
    const host = harness.host();
    const io = std.testing.io;
    const ticks_slept_through = 6;

    var woken_later: WakeAfterDelay = .{ .waker = host.zuiWaker(), .io = io, .delay_ns = (ticks_slept_through + 1) * 16_666_667 };
    var group: std.Io.Group = .init;
    try group.concurrent(io, WakeAfterDelay.run, .{&woken_later});
    const started = host.terminal.now();
    host.zuiWait(.on_event);
    const waited_ns = host.terminal.now().nanoseconds - started.nanoseconds;
    group.await(io) catch {};
    try std.testing.expect(waited_ns >= ticks_slept_through * 16_666_667);

    harness.typeBytes("a");
    const typed_at = host.terminal.now();
    host.zuiWait(.on_event);
    try std.testing.expect(host.terminal.now().nanoseconds - typed_at.nanoseconds < 8 * std.time.ns_per_ms);

    host.zuiWaker().wake();
    const woken_at = host.terminal.now();
    host.zuiWait(.next_display_frame);
    try std.testing.expect(host.terminal.now().nanoseconds - woken_at.nanoseconds < 8 * std.time.ns_per_ms);
}

const WakeAfterDelay = struct {
    waker: zui.Waker,
    io: std.Io,
    delay_ns: u64,

    fn run(self: *WakeAfterDelay) void {
        self.io.sleep(.fromNanoseconds(self.delay_ns), .awake) catch return;
        self.waker.wake();
    }
};
