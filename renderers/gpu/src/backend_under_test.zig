const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_gpu_renderer = @import("zui_gpu_renderer");

/// Whether this target's renderer tries `Backend`; a test of one it does not
/// is skipped before the renderer on it is compiled:
///
/// ```zig
/// if (comptime !backend_under_test.isTriedHere(Backend)) return backend_under_test.skipNotTried(Backend);
/// ```
pub fn isTriedHere(comptime Backend: type) bool {
    return std.mem.indexOfScalar(type, zui_gpu_renderer.default_backends, Backend) != null;
}

pub fn skipNotTried(comptime Backend: type) error{SkipZigTest} {
    std.debug.print("skipped, as {t} is not among this target's backends\n", .{Backend.zui_api});
    return error.SkipZigTest;
}

/// Starts `renderer`, built on one backend, with the backend's validation,
/// or skips the test, saying why, where that backend's API is not on this
/// machine: no driver, no adapter (WARP among Direct3D 12's), or OpenGL ES
/// missing from a display that has OpenGL. A backend that failed otherwise
/// is `error.NoBackendStarted`, though the renderer would draw through the
/// CPU renderer.
pub fn initOrSkip(renderer: anytype, gpa: std.mem.Allocator, io: std.Io, surface: ?zui.Surface, text: anytype) !void {
    try renderer.init(.{ .gpa = gpa, .io = io, .surface = surface, .preferences = .{ .validation = true } }, text);
    if (renderer.drawing_through == .gpu_backend) return;
    renderer.deinit();
    const attempt = renderer.startReport().attempts[0];
    switch (attempt.outcome) {
        .failed => |failure| if (isAbsent(attempt.api, failure)) {
            std.debug.print("skipped, as {t} did not start ({t})\n", .{ attempt.api, failure });
            return error.SkipZigTest;
        },
        .not_tried => if (renderer.backends_switched_off) {
            std.debug.print("skipped, as every backend is switched off\n", .{});
            return error.SkipZigTest;
        },
        .started => {},
    }
    return error.NoBackendStarted;
}

fn isAbsent(api: zui_gpu.Api, failure: anyerror) bool {
    return failure == error.DriverMissing or failure == error.NoSuitableAdapter or (api == .opengl_es and failure == error.FeatureMissing);
}

/// Fails, printing them, where the backend's debug layer reported errors;
/// a backend with no such layer passes.
pub fn expectNoValidationErrors(renderer: anytype) !void {
    const backend = renderer.gpu.backendAt(0).?;
    if (!@hasDecl(@TypeOf(backend.*), "validationErrorCount")) return;
    const errors = backend.validationErrorCount();
    if (errors == 0) return;
    std.debug.print("the debug layer reported {d} errors: {s}\n", .{ errors, backend.failureMessage() });
    return error.TestUnexpectedResult;
}
