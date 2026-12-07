const std = @import("std");
const builtin = @import("builtin");
const SteppedIo = @import("stepped_io.zig").SteppedIo;
const shared_memory = @import("shared_memory.zig");
const tour_session = @import("tour_session.zig");
const TourSession = tour_session.TourSession;

pub const std_options: std.Options = .{ .logFn = dropLog };

fn dropLog(comptime _: std.log.Level, comptime _: @EnumLiteral(), comptime _: []const u8, _: anytype) void {}

comptime {
    std.debug.assert(!builtin.single_threaded);
}

const thread_count = TourSession.thread_count;
const never_freeing_allocator = shared_memory.never_freeing_allocator;

var stepped: SteppedIo = undefined;
var session: TourSession = undefined;
var thread_memory: shared_memory.ThreadMemory = .{};
var error_name: [*:0]const u8 = "";

extern "env" fn performanceNow() f64;

export fn zuiTourInit(steady_timings: bool) bool {
    initialize(if (steady_timings) .{ .steady = .{} } else .{ .clock = performanceNow }) catch |err| {
        error_name = @errorName(err);
        return false;
    };
    return true;
}

fn initialize(stopwatch: tour_session.Stopwatch) !void {
    thread_memory = try .init(never_freeing_allocator, thread_count);
    stepped = try .init(never_freeing_allocator, shared_memory.futex_io, .{ .thread_count = thread_count });
    try session.init(never_freeing_allocator, &stepped, .{ .stopwatch = stopwatch });
}

export fn zuiTourThreadCount() u32 {
    return thread_count;
}

export fn zuiTourThreadStackTop(index: u32) usize {
    return thread_memory.stackTop(index);
}

export fn zuiTourThreadLocalStorage(index: u32) usize {
    return thread_memory.threadLocalStorage(index);
}

export fn zuiTourRunThread(index: u32) void {
    stepped.runThread(index);
}

export fn zuiTourRoomForRecords(count: usize) usize {
    const room = session.roomForRecords(count) catch |err| {
        error_name = @errorName(err);
        return 0;
    };
    return @intFromPtr(room.ptr);
}

export fn zuiTourReceivedRecords(count: usize) void {
    session.receivedRecords(count);
}

var frame_bytes: []const u8 = &.{};

export fn zuiTourFrame(now_milliseconds: f64, previous_draw_milliseconds: f64) i32 {
    frame_bytes = (session.frame(now_milliseconds, previous_draw_milliseconds) catch |err| {
        error_name = @errorName(err);
        return -1;
    }) orelse &.{};
    return @intCast(frame_bytes.len);
}

export fn zuiTourNextWakeMilliseconds() f64 {
    return switch (session.nextWake()) {
        .immediately, .next_display_frame => 0,
        .at => |deadline| @as(f64, @floatFromInt(deadline.nanoseconds)) / std.time.ns_per_ms,
        .on_event => std.math.inf(f64),
    };
}

export fn zuiTourFrameBytes() usize {
    return @intFromPtr(frame_bytes.ptr);
}

export fn zuiTourErrorName() [*:0]const u8 {
    return error_name;
}

export fn zuiTourNewestFrameMicroseconds() f64 {
    return session.perf().latest().totalMicroseconds();
}

export fn zuiTourTasksStarted() f64 {
    return @floatFromInt(stepped.counts.started);
}

export fn zuiTourTasksFinished() f64 {
    return @floatFromInt(stepped.counts.finished);
}

export fn zuiTourTasksRefused() f64 {
    return @floatFromInt(stepped.counts.refused);
}
