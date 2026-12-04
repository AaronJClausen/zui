const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");

const posix = std.posix;

/// A terminal reports no vblank, so its frames are paced at a fixed rate.
pub const refresh_ns: u64 = std.time.ns_per_s / 60;

/// The instants a terminal takes a frame: `origin` and every `refresh_ns`
/// after it.
pub const TickClock = struct {
    origin: zui.Instant = .zero,

    /// The first tick after `instant`, which is `origin` for one before it.
    pub fn nextTickAfter(self: TickClock, instant: zui.Instant) zui.Instant {
        if (instant.isBefore(self.origin)) return self.origin;
        const ticks_elapsed = (instant.nanoseconds - self.origin.nanoseconds) / refresh_ns;
        return self.origin.addNanoseconds((ticks_elapsed + 1) * refresh_ns);
    }
};

/// A writer on the terminal's output that notes the instant a frame's bytes
/// were flushed, which is when the terminal has them to show: the frame's
/// output is inside synchronized output, so it shows whole.
///
/// The thread that submits frames names each with `expectFlushOf` and
/// flushes; `lastShown` can be read from any thread.
pub const StampedOutput = struct {
    file_writer: std.Io.File.Writer,
    frame_awaiting_flush: ?u64 = null,
    /// Odd while `flushed_frame` and `flushed_at_nanoseconds` are being
    /// replaced, 0 before the first frame is flushed.
    flush_version: std.atomic.Value(u32) = .init(0),
    flushed_frame: std.atomic.Value(u64) = .init(0),
    flushed_at_nanoseconds: std.atomic.Value(u64) = .init(0),

    const vtable: std.Io.Writer.VTable = .{
        .drain = std.Io.File.Writer.drain,
        .sendFile = std.Io.File.Writer.sendFile,
        .flush = flushThenStamp,
    };

    pub fn init(file: std.Io.File, io: std.Io, buffer: []u8) StampedOutput {
        var output: StampedOutput = .{ .file_writer = .initStreaming(file, io, buffer) };
        output.file_writer.interface.vtable = &vtable;
        return output;
    }

    pub fn writer(self: *StampedOutput) *std.Io.Writer {
        return &self.file_writer.interface;
    }

    /// The next flush shows `frame`.
    pub fn expectFlushOf(self: *StampedOutput, frame: u64) void {
        self.frame_awaiting_flush = frame;
    }

    /// The last frame whose flush finished.
    pub fn lastShown(self: *const StampedOutput) ?zui.FrameShown {
        while (true) {
            const version = self.flush_version.load(.acquire);
            if (version == 0) return null;
            if (version % 2 == 1) continue;
            const shown: zui.FrameShown = .{
                .frame = self.flushed_frame.load(.acquire),
                .at = .fromNanoseconds(self.flushed_at_nanoseconds.load(.acquire)),
            };
            if (self.flush_version.load(.acquire) == version) return shown;
        }
    }

    fn flushThenStamp(output_writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try std.Io.Writer.defaultFlush(output_writer);
        const file_writer: *std.Io.File.Writer = @alignCast(@fieldParentPtr("interface", output_writer));
        const output: *StampedOutput = @fieldParentPtr("file_writer", file_writer);
        const frame = output.frame_awaiting_flush orelse return;
        output.frame_awaiting_flush = null;
        const flushed_at: zui.Instant = .fromTimestamp(std.Io.Timestamp.now(file_writer.io, .awake));
        const version = output.flush_version.load(.monotonic);
        output.flush_version.store(version + 1, .release);
        output.flushed_frame.store(frame, .release);
        output.flushed_at_nanoseconds.store(flushed_at.nanoseconds, .release);
        output.flush_version.store(version + 2, .release);
    }
};

test "ticks are a fixed interval apart, and the next one is always after the instant" {
    const clock: TickClock = .{ .origin = .fromNanoseconds(1_000) };
    try std.testing.expectEqual(clock.origin, clock.nextTickAfter(.zero));
    try std.testing.expectEqual(clock.origin.addNanoseconds(refresh_ns), clock.nextTickAfter(clock.origin));
    try std.testing.expectEqual(clock.origin.addNanoseconds(refresh_ns), clock.nextTickAfter(clock.origin.addNanoseconds(refresh_ns - 1)));
    try std.testing.expectEqual(clock.origin.addNanoseconds(2 * refresh_ns), clock.nextTickAfter(clock.origin.addNanoseconds(refresh_ns)));
    try std.testing.expectEqual(clock.origin.addNanoseconds(10 * refresh_ns), clock.nextTickAfter(clock.origin.addNanoseconds(9 * refresh_ns + refresh_ns / 2)));
}

test "a flush reports the frame it was expected to show, once" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var pipe_ends: [2]posix.fd_t = undefined;
    try std.testing.expectEqual(posix.E.SUCCESS, posix.errno(posix.system.pipe(&pipe_ends)));
    defer for (pipe_ends) |descriptor| {
        _ = posix.system.close(descriptor);
    };
    var buffer: [64]u8 = undefined;
    var output: StampedOutput = .init(.{ .handle = pipe_ends[1], .flags = .{ .nonblocking = false } }, std.testing.io, &buffer);

    try output.writer().writeAll("unexpected");
    try output.writer().flush();
    try std.testing.expectEqual(null, output.lastShown());

    const before: zui.Instant = .fromTimestamp(std.Io.Timestamp.now(std.testing.io, .awake));
    output.expectFlushOf(3);
    try output.writer().writeAll("frame");
    try output.writer().flush();
    const shown = output.lastShown().?;
    try std.testing.expectEqual(@as(u64, 3), shown.frame);
    try std.testing.expect(!shown.at.isBefore(before));

    try output.writer().writeAll("more");
    try output.writer().flush();
    try std.testing.expectEqual(shown, output.lastShown().?);
}
