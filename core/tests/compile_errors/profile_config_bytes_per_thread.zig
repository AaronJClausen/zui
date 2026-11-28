const std = @import("std");
const zui_profile = @import("zui_profile");

export fn start(io: *const std.Io) void {
    zui_profile.init(std.heap.page_allocator, io.*, .{ .path = "app.trace" }, .{ .sampling = .{ .bytes_per_thread = 100000 } }) catch {};
}
