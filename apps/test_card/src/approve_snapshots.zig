const std = @import("std");
const test_card = @import("zui_test_card");
const headless = @import("headless.zig");

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len != 2) {
        std.log.err("approve-snapshots takes the directory to write the snapshots into", .{});
        return error.UnknownArgument;
    }
    var directory = try std.Io.Dir.cwd().createDirPathOpen(init.io, arguments[1], .{});
    defer directory.close(init.io);
    inline for (comptime std.enums.values(headless.SnapshotPlacement)) |placement| {
        for (std.enums.values(test_card.Scene)) |scene| {
            const approval = try headless.approveSnapshot(init.gpa, init.io, directory, scene, placement);
            std.log.info("{t}.{t}.txt: {t}", .{ scene, placement, approval });
        }
    }
}
