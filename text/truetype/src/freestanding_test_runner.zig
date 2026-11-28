const std = @import("std");
const builtin = @import("builtin");

/// `wasm32-freestanding` has no threads or files for `std.debug` to
/// capture stack traces with.
pub const std_options_debug_io: std.Io = .failing;

/// What `std.testing.fuzz` calls: as the default runner does when it is not
/// fuzzing, the test runs once on each input of the corpus and on none.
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

/// Exported so that every test compiles for `wasm32-freestanding`; nothing
/// runs it, since the tests run natively.
export fn zuiRunTests() u32 {
    var failed: u32 = 0;
    for (builtin.test_functions) |test_function| {
        test_function.func() catch {
            failed += 1;
        };
    }
    return failed;
}
