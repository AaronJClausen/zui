const std = @import("std");
const builtin = @import("builtin");
const zui_app = @import("zui_app");
const SteppedIo = @import("stepped_io.zig").SteppedIo;
const shared_memory = @import("shared_memory.zig");
const browser_host = @import("browser_host.zig");

pub const Options = struct {
    /// Workers that run the application's tasks, one at a time.
    task_threads: u32,
};

var stepped: SteppedIo = undefined;
var thread_memory: shared_memory.ThreadMemory = .{};
var task_threads: u32 = 0;

/// Call once, before the worker starts the task threads. The returned `gpa`
/// never frees.
///
/// ```zig
/// pub const std_options = zui_web.worker.std_options;
/// pub const os = zui_web.worker.os;
///
/// export fn zuiWebRun() void {
///     const setup = zui_web.worker.setup(.{ .task_threads = 16 }) catch |err| return zui_web.worker.fail(err);
///     zui_app.runWith(App, setup, .{ .title = "editor" }) catch |err| zui_web.worker.fail(err);
/// }
/// ```
pub fn setup(options: Options) !zui_app.Setup {
    thread_memory = try .init(shared_memory.never_freeing_allocator, options.task_threads);
    stepped = try .init(shared_memory.never_freeing_allocator, shared_memory.futex_io, .{ .thread_count = options.task_threads });
    task_threads = options.task_threads;
    return .{ .gpa = shared_memory.never_freeing_allocator, .io = stepped.io() };
}

/// Keeps `err` for the worker to report once `zuiWebRun` returns.
pub const fail = browser_host.fail;

/// The worker's `performance.now()`. It moves within a turn, while the
/// `SteppedIo`'s clock stands still.
pub const millisecondsNow = browser_host.BrowserPlatform.zuiWebHostNow;

/// Drops logs: a worker has no stderr.
pub const std_options: std.Options = .{ .logFn = dropLog };

fn dropLog(comptime _: std.log.Level, comptime _: @EnumLiteral(), comptime _: []const u8, _: anytype) void {}

/// Makes `std.heap.page_allocator` the allocator `setup` returns, so nothing
/// else grows the memory.
pub const os = struct {
    pub const heap = struct {
        pub const page_allocator = shared_memory.never_freeing_allocator;
    };
};

comptime {
    if (builtin.cpu.arch.isWasm() and !builtin.single_threaded) _ = &exports;
}

const exports = struct {
    export fn zuiWebThreadCount() u32 {
        return task_threads;
    }

    export fn zuiWebThreadStackTop(index: u32) usize {
        return thread_memory.stackTop(index);
    }

    export fn zuiWebThreadLocalStorage(index: u32) usize {
        return thread_memory.threadLocalStorage(index);
    }

    export fn zuiWebRunThread(index: u32) void {
        stepped.runThread(index);
    }

    export fn zuiWebTasksStarted() f64 {
        return @floatFromInt(stepped.counts.started);
    }

    export fn zuiWebTasksFinished() f64 {
        return @floatFromInt(stepped.counts.finished);
    }
};
