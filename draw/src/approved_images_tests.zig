const std = @import("std");
const zui_draw = @import("zui_draw");
const test_card = @import("zui_test_card");
const approved = @import("test_card_approved_images");
const card_images = @import("test_card_images.zig");

const testing = std.testing;

test "every scene of the test card, drawn by the CPU reference, is its approved image, pixel for pixel" {
    const images = try testing.allocator.create(card_images.CardImages);
    defer testing.allocator.destroy(images);
    try images.init(testing.allocator, testing.io);
    defer images.deinit(testing.allocator);
    var failed = false;
    inline for (comptime std.enums.values(test_card.Scene)) |scene| {
        const drawn = try images.draw(scene);
        const decoded = try zui_draw.png.read(testing.allocator, approved.of(@tagName(scene)));
        defer decoded.deinit(testing.allocator);
        if (card_images.difference(decoded.pixels(), drawn)) |found| {
            failed = true;
            std.debug.print("the test card's {t} scene differs from its approved image in {d} pixels, first at ({d}, {d}): approved {any}, drawn {any}\n", .{
                scene, found.count, found.first[0], found.first[1], found.approved, found.drawn,
            });
        }
    }
    if (failed) {
        std.debug.print("in apps/test_card/snapshots/<scene>.reference.png; `zig build approve` from draw/ writes them again\n", .{});
        return error.TestUnexpectedResult;
    }
}
