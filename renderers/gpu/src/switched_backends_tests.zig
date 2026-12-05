const std = @import("std");
const builtin = @import("builtin");
const zui_gpu = @import("zui_gpu");
const zui_glyphs = @import("zui_glyphs");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const BackendsSwitchedForTest = @import("backends_switched_for_test.zig").BackendsSwitchedForTest;

const testing = std.testing;

test "with Vulkan switched off by ZUI_GPU_BACKENDS, the renderer on Linux's backends starts OpenGL" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const switched: BackendsSwitchedForTest = .set("vulkan");
    defer switched.restore();
    var renderer: zui_gpu_renderer.Default = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const report = renderer.startReport();
    try testing.expectEqual(zui_gpu.Api.vulkan, report.attempts[0].api);
    try testing.expectEqual(zui_gpu.Outcome.switched_off, report.attempts[0].outcome);
    const opengl = report.attempts[1];
    if (opengl.outcome == .failed and (opengl.outcome.failed == error.DriverMissing or opengl.outcome.failed == error.NoSuitableAdapter)) {
        std.debug.print("skipped, as OpenGL did not start ({t})\n", .{opengl.outcome.failed});
        return error.SkipZigTest;
    }
    try testing.expectEqual(zui_gpu_renderer.DrawingThrough.gpu_backend, renderer.drawing_through);
    try testing.expectEqual(zui_gpu.Api.opengl, report.startedApi().?);
}

test "with Direct3D 12 switched off by ZUI_GPU_BACKENDS, the renderer on Windows' backends starts Vulkan" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    const switched: BackendsSwitchedForTest = .set("direct3d12");
    defer switched.restore();
    var renderer: zui_gpu_renderer.Default = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const report = renderer.startReport();
    try testing.expectEqual(zui_gpu.Api.direct3d12, report.attempts[0].api);
    try testing.expectEqual(zui_gpu.Outcome.switched_off, report.attempts[0].outcome);
    const vulkan = report.attempts[1];
    if (vulkan.outcome == .failed and (vulkan.outcome.failed == error.DriverMissing or vulkan.outcome.failed == error.NoSuitableAdapter)) {
        std.debug.print("skipped, as Vulkan did not start ({t})\n", .{vulkan.outcome.failed});
        return error.SkipZigTest;
    }
    try testing.expectEqual(zui_gpu_renderer.DrawingThrough.gpu_backend, renderer.drawing_through);
    try testing.expectEqual(zui_gpu.Api.vulkan, report.startedApi().?);
}

test "with every one of this target's backends switched off by name, the renderer draws through the CPU renderer, its report naming each" {
    const switched: BackendsSwitchedForTest = .set(comptime defaultBackendNames());
    defer switched.restore();
    var renderer: zui_gpu_renderer.Default = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectEqual(zui_gpu_renderer.DrawingThrough.cpu_renderer, renderer.drawing_through);
    const report = renderer.startReport();
    try testing.expectEqual(zui_gpu_renderer.default_backends.len, report.attempts.len);
    for (report.attempts) |attempt| try testing.expectEqual(zui_gpu.Outcome.switched_off, attempt.outcome);
}

fn defaultBackendNames() []const u8 {
    var names: []const u8 = "";
    for (zui_gpu_renderer.default_backends, 0..) |Backend, index| names = names ++ (if (index == 0) "" else ",") ++ @tagName(Backend.zui_api);
    return names;
}
