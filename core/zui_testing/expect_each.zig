const std = @import("std");

/// Runs `check(context, index)` for every index below `count`, beside each
/// other on as many threads as `io` gives, and returns the error of the
/// lowest index that failed. Every check runs, so each prints what it found.
///
/// ```zig
/// fn expectScreenAuditsClean(theme: zui.Environment.Theme, index: usize) !void {
///     var harness: Harness = .{}; // one each: a `Ui` belongs to one thread
///     try harness.init();
///     defer harness.deinit();
///     try harness.audit(all_screens[index], theme);
/// }
///
/// test "every screen audits clean" {
///     try zui_testing.expectEach(std.testing.io, all_screens.len, zui.Environment.Theme.dark, expectScreenAuditsClean);
/// }
/// ```
pub fn expectEach(io: std.Io, comptime count: usize, context: anytype, comptime check: fn (@TypeOf(context), usize) anyerror!void) !void {
    return expectEachReporting(.traces, io, count, context, check);
}

pub fn expectEachReporting(comptime reported: enum { traces, nothing }, io: std.Io, comptime count: usize, context: anytype, comptime check: fn (@TypeOf(context), usize) anyerror!void) !void {
    const Check = struct {
        fn run(shared: @TypeOf(context), index: usize, outcome: *anyerror!void) void {
            outcome.* = {};
            check(shared, index) catch |failure| {
                outcome.* = failure;
                if (reported == .nothing) return;
                if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            };
        }
    };
    var outcomes: [count]anyerror!void = undefined;
    var group: std.Io.Group = .init;
    for (&outcomes, 0..) |*outcome, index| group.async(io, Check.run, .{ context, index, outcome });
    try group.await(io);
    for (outcomes) |outcome| try outcome;
}
