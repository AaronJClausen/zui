const std = @import("std");
const builtin = @import("builtin");

/// `wasm32-freestanding` has no threads or files to capture stack traces with.
pub const std_options_debug_io: std.Io = .failing;

/// As the default runner does when not fuzzing, runs the test once on each corpus input and once on none.
pub fn fuzz(
    context: anytype,
    comptime testOne: fn (context: @TypeOf(context), smith: *std.testing.Smith) anyerror!void,
    options: std.testing.FuzzInputOptions,
) anyerror!void {
    for (options.corpus) |input| {
        var smith: std.testing.Smith = .{ .in = input };
        try testOne(context, &smith);
    }
    var smith: std.testing.Smith = .{ .in = "" };
    try testOne(context, &smith);
}

/// Exported so the tests compile for `wasm32-freestanding`; nothing runs it.
export fn zuiRunTests() u32 {
    var failed: u32 = 0;
    for (builtin.test_functions) |test_function| {
        test_function.func() catch {
            failed += 1;
        };
    }
    return failed;
}
