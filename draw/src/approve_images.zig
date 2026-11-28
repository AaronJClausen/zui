//! Writes each scene of the test card, drawn by the CPU reference, into
//! the directory given, as `<scene>.reference.png`, leaving each file
//! whose pixels are already the same untouched.
//!
//! ```sh
//! zig build approve
//! ```

const std = @import("std");
const zui_draw = @import("zui_draw");
const test_card = @import("zui_test_card");
const card_images = @import("test_card_images.zig");

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len != 2) {
        std.debug.print("usage: approve-images <snapshots directory>\n", .{});
        return error.InvalidArgument;
    }
    var directory = try std.Io.Dir.cwd().openDir(io, arguments[1], .{});
    defer directory.close(io);

    const images = try gpa.create(card_images.CardImages);
    defer gpa.destroy(images);
    try images.init(gpa, io);
    defer images.deinit(gpa);

    var name_buffer: [64]u8 = undefined;
    for (std.enums.values(test_card.Scene)) |scene| {
        const name = try card_images.fileName(&name_buffer, scene);
        const drawn = try images.draw(scene);
        if (try isApproved(gpa, io, directory, name, drawn)) {
            std.debug.print("{s}: unchanged\n", .{name});
            continue;
        }
        var encoded: std.Io.Writer.Allocating = .init(gpa);
        defer encoded.deinit();
        try zui_draw.png.write(gpa, &encoded.writer, drawn);
        try directory.writeFile(io, .{ .sub_path = name, .data = encoded.written() });
        std.debug.print("{s}: written, {d} bytes\n", .{ name, encoded.written().len });
    }
}

fn isApproved(gpa: std.mem.Allocator, io: std.Io, directory: std.Io.Dir, name: []const u8, drawn: zui_draw.png.Pixels) !bool {
    const bytes = directory.readFileAlloc(io, name, gpa, .limited(64 << 20)) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    defer gpa.free(bytes);
    const decoded = zui_draw.png.read(gpa, bytes) catch return false;
    defer decoded.deinit(gpa);
    return card_images.difference(decoded.pixels(), drawn) == null;
}
