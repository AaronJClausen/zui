const std = @import("std");
const zui_gpu = @import("zui_gpu");
const records = @import("records.zig");
const WebGl2 = @import("web_gl2.zig").WebGl2;

const testing = std.testing;

test "the backend implements the GPU contract" {
    comptime zui_gpu.check(WebGl2);
    try testing.expectEqual(zui_gpu.Api.webgl2, WebGl2.zui_api);
}

test "off WebAssembly the backend does not start, saying why, and allocates nothing" {
    var backend: WebGl2 = .{};
    try testing.expectError(error.DriverMissing, backend.zuiStart(testing.failing_allocator, &.{}));
    try testing.expectEqualStrings("WebGL 2 is reached only from WebAssembly in a page", backend.failureMessage());
    backend.zuiStop();
}

test "zui_gpu.Gpu starts the next backend where WebGL 2 does not" {
    var gpu: zui_gpu.Gpu(.{ WebGl2, zui_gpu.Recording(.{}) }) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &.{zui_gpu.pipelines.primitives(.{})} });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Api.recording, report.startedApi().?);
    try testing.expectEqual(error.DriverMissing, report.attempts[0].outcome.failed);
}

test "the records the executor reads keep their layout" {
    try testing.expectEqual(36, @sizeOf(records.PassRecord));
    try testing.expectEqual(4, @alignOf(records.PassRecord));
    try testing.expectEqual(12, @offsetOf(records.PassRecord, "clear_color"));
    try testing.expectEqual(152, @sizeOf(records.DrawRecord));
    try testing.expectEqual(4, @alignOf(records.DrawRecord));
    try testing.expectEqual(12, @offsetOf(records.DrawRecord, "instances"));
    try testing.expectEqual(24, @offsetOf(records.DrawRecord, "uniforms"));
    try testing.expectEqual(72, @offsetOf(records.DrawRecord, "textures"));
    try testing.expectEqual(136, @offsetOf(records.DrawRecord, "scissor"));
    try testing.expectEqual(156, @sizeOf(records.StartReport));
}
