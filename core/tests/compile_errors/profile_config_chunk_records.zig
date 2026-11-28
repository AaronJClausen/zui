const std = @import("std");
const zui_profile = @import("zui_profile");

export fn start(io: *const std.Io) void {
    zui_profile.init(std.heap.page_allocator, io.*, .{ .path = "app.trace" }, .{ .records_per_ring = 4096, .chunk_records = 8192 }) catch {};
}
