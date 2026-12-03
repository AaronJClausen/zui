const std = @import("std");
const builtin = @import("builtin");

/// `std.debug.print` written to the page, as the test that runs prints
/// it; the page has no threads or files for anything else of `std.debug`.
pub const std_options_debug_io: std.Io = .{ .userdata = null, .vtable = &printing_to_page };

pub const panic = std.debug.FullPanic(reportPanic);

const page = struct {
    extern "zui_test" fn zuiTestStarted(name: [*]const u8, name_length: usize) void;
    extern "zui_test" fn zuiTestPrinted(text: [*]const u8, text_length: usize) void;
    extern "zui_test" fn zuiTestFinished(outcome: [*]const u8, outcome_length: usize) void;
    extern "zui_test" fn zuiTestPanicked(message: [*]const u8, message_length: usize) void;
};

export fn zuiTestCount() u32 {
    return builtin.test_functions.len;
}

/// Runs test `index`, naming it to the page before it runs and saying
/// after how it ended: `passed`, `skipped` or `failed: <why>`. A test
/// that panics names its panic, and traps.
export fn zuiRunTest(index: u32) void {
    const test_function = builtin.test_functions[index];
    page.zuiTestStarted(test_function.name.ptr, test_function.name.len);
    std.testing.allocator_instance = .{};
    const result = test_function.func();
    const leaked = std.testing.allocator_instance.deinit() == .leak;
    var buffer: [256]u8 = undefined;
    const outcome: []const u8 = if (result) |_|
        (if (leaked) "failed: it leaked memory" else "passed")
    else |err| switch (err) {
        error.SkipZigTest => "skipped",
        else => std.fmt.bufPrint(&buffer, "failed: {s}", .{@errorName(err)}) catch "failed",
    };
    page.zuiTestFinished(outcome.ptr, outcome.len);
}

fn reportPanic(message: []const u8, _: ?usize) noreturn {
    page.zuiTestPanicked(message.ptr, message.len);
    @trap();
}

const printing_to_page: std.Io.VTable = vtable: {
    var vtable = std.Io.failing.vtable.*;
    vtable.swapCancelProtection = keepCancelProtection;
    vtable.lockStderr = lockStderr;
    vtable.unlockStderr = unlockStderr;
    break :vtable vtable;
};

/// Only its `interface` and `err` are read, by `std.debug.print`.
var stderr: std.Io.File.Writer = undefined;

fn keepCancelProtection(_: ?*anyopaque, new: std.Io.CancelProtection) std.Io.CancelProtection {
    return new;
}

fn lockStderr(_: ?*anyopaque, _: ?std.Io.Terminal.Mode) std.Io.Cancelable!std.Io.LockedStderr {
    stderr.interface = .{ .vtable = &.{ .drain = drainToPage }, .buffer = &.{} };
    stderr.err = null;
    return .{ .file_writer = &stderr, .terminal_mode = .no_color };
}

fn unlockStderr(_: ?*anyopaque) void {
    stderr.interface.flush() catch {};
}

fn drainToPage(writer: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
    const buffered = writer.buffered();
    page.zuiTestPrinted(buffered.ptr, buffered.len);
    writer.end = 0;
    var written: usize = 0;
    for (data[0 .. data.len - 1]) |bytes| {
        page.zuiTestPrinted(bytes.ptr, bytes.len);
        written += bytes.len;
    }
    const pattern = data[data.len - 1];
    for (0..splat) |_| page.zuiTestPrinted(pattern.ptr, pattern.len);
    return written + pattern.len * splat;
}
