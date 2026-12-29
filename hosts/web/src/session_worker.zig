const std = @import("std");
const builtin = @import("builtin");
const SteppedIo = @import("stepped_io.zig").SteppedIo;
const shared_memory = @import("shared_memory.zig");

pub const std_options: std.Options = .{ .logFn = dropLog };
pub const os = shared_memory.os;

fn dropLog(comptime _: std.log.Level, comptime _: @EnumLiteral(), comptime _: []const u8, _: anytype) void {}

comptime {
    std.debug.assert(!builtin.single_threaded);
}

/// The worker's exports that step `Session`, a `PageSession`.
pub fn SessionWorker(comptime Session: type) type {
    return struct {
        const thread_count = Session.thread_count;
        const never_freeing_allocator = shared_memory.never_freeing_allocator;

        var stepped: SteppedIo = undefined;
        pub var session: Session = undefined;
        var thread_memory: shared_memory.ThreadMemory = .{};
        var error_name: [*:0]const u8 = "";
        var frame_bytes: []const u8 = &.{};

        export fn zuiSessionInit() bool {
            initialize() catch |err| {
                error_name = @errorName(err);
                return false;
            };
            return true;
        }

        fn initialize() !void {
            thread_memory = try .init(never_freeing_allocator, thread_count);
            stepped = try .init(never_freeing_allocator, shared_memory.futex_io, .{ .thread_count = thread_count });
            try session.init(never_freeing_allocator, &stepped, .{});
        }

        export fn zuiSessionThreadCount() u32 {
            return thread_count;
        }

        export fn zuiSessionThreadStackTop(index: u32) usize {
            return thread_memory.stackTop(index);
        }

        export fn zuiSessionThreadLocalStorage(index: u32) usize {
            return thread_memory.threadLocalStorage(index);
        }

        export fn zuiSessionRunThread(index: u32) void {
            stepped.runThread(index);
        }

        export fn zuiSessionRoomForRecords(count: usize) usize {
            const room = session.roomForRecords(count) catch |err| {
                error_name = @errorName(err);
                return 0;
            };
            return @intFromPtr(room.ptr);
        }

        export fn zuiSessionReceivedRecords(count: usize) void {
            session.receivedRecords(count);
        }

        export fn zuiSessionFrame(now_milliseconds: f64, previous_draw_milliseconds: f64) i32 {
            frame_bytes = (session.frame(now_milliseconds, previous_draw_milliseconds) catch |err| {
                error_name = @errorName(err);
                return -1;
            }) orelse &.{};
            return @intCast(frame_bytes.len);
        }

        export fn zuiSessionNextWakeMilliseconds() f64 {
            return switch (session.nextWake()) {
                .immediately, .next_display_frame => 0,
                .at => |deadline| @as(f64, @floatFromInt(deadline.nanoseconds)) / std.time.ns_per_ms,
                .on_event => std.math.inf(f64),
            };
        }

        export fn zuiSessionFrameBytes() usize {
            return @intFromPtr(frame_bytes.ptr);
        }

        export fn zuiSessionErrorName() [*:0]const u8 {
            return error_name;
        }

        export fn zuiSessionTasksStarted() f64 {
            return @floatFromInt(stepped.counts.started);
        }

        export fn zuiSessionTasksFinished() f64 {
            return @floatFromInt(stepped.counts.finished);
        }

        export fn zuiSessionTasksRefused() f64 {
            return @floatFromInt(stepped.counts.refused);
        }
    };
}
