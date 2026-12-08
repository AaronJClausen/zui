//! Writes each scene of the test card, drawn by the CPU reference, into
//! the directory given, as `<scene>.reference.png`, leaving each file
//! whose pixels are already the same untouched.
//!
//! ```sh
//! zig build approve
//! ```

const std = @import("std");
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
        std.debug.print("{s}: {t}\n", .{ name, try card_images.approveImage(gpa, io, directory, scene, try images.draw(scene)) });
    }
}
