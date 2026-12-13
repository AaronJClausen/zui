const std = @import("std");
const builtin = @import("builtin");

/// The browser has no threads or files to capture stack traces with.
pub const std_options_debug_io: std.Io = .failing;

/// Exported so that every test compiles for the browser; nothing runs it.
export fn zuiWebglRunTests() u32 {
    var failed: u32 = 0;
    for (builtin.test_functions) |test_function| {
        test_function.func() catch {
            failed += 1;
        };
    }
    return failed;
}
