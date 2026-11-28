const std = @import("std");
const zui_draw = @import("zui_draw");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");

const CpuRenderer = zui_draw.CpuRenderer;
const Harness = headless.Harness(CpuRenderer);

/// Every scene of the test card, each held until it settles and drawn by
/// the CPU reference at the card's size and a scale of 1, cleared to the
/// card's background: the card's approved images. It keeps pointers into
/// itself, so it is initialized where it stays.
pub const CardImages = struct {
    harness: Harness = .{},
    renderer: CpuRenderer = undefined,

    pub fn init(images: *CardImages, gpa: std.mem.Allocator, io: std.Io) !void {
        images.* = .{};
        try images.harness.init(gpa, io);
        errdefer images.harness.deinit();
        images.renderer = try .init(gpa, &images.harness.text, .{ .target_size_limit = test_card.window_size });
        images.renderer.clear_color = images.harness.card.background();
    }

    pub fn deinit(images: *CardImages, gpa: std.mem.Allocator) void {
        images.renderer.deinit(gpa);
        images.harness.deinit();
    }

    /// `scene` drawn; valid until the next scene is.
    pub fn draw(images: *CardImages, scene: test_card.Scene) !zui_draw.png.Pixels {
        const frame = images.harness.heldFrame(scene);
        defer images.harness.ui.release(frame);
        try frame.diagnostics.check();
        try images.renderer.zuiSubmit(.{ .offscreen = .{ .size = test_card.window_size } }, frame);
        try images.renderer.diagnostics.check();
        const target = images.renderer.sdrTarget();
        return .{ .width = target.width, .height = target.height, .texels = target.texels };
    }
};

/// The file `apps/test_card/snapshots/` holds `scene`'s approved image in.
pub fn fileName(buffer: []u8, scene: test_card.Scene) error{NoSpaceLeft}![]const u8 {
    return std.fmt.bufPrint(buffer, "{t}.reference.png", .{scene});
}

/// How two drawings of a scene differ: the pixels that do and the first.
pub const Difference = struct {
    count: usize = 0,
    first: [2]u32 = .{ 0, 0 },
    approved: [4]u8 = @splat(0),
    drawn: [4]u8 = @splat(0),
};

/// Null when `drawn` is `approved`, pixel for pixel.
pub fn difference(approved: zui_draw.png.Pixels, drawn: zui_draw.png.Pixels) ?Difference {
    if (approved.width != drawn.width or approved.height != drawn.height) return .{ .count = @max(approved.texels.len, drawn.texels.len) };
    var found: Difference = .{};
    for (approved.texels, drawn.texels, 0..) |approved_texel, drawn_texel, index| {
        if (std.mem.eql(u8, &approved_texel, &drawn_texel)) continue;
        if (found.count == 0) found = .{
            .first = .{ @intCast(index % drawn.width), @intCast(index / drawn.width) },
            .approved = approved_texel,
            .drawn = drawn_texel,
        };
        found.count += 1;
    }
    return if (found.count == 0) null else found;
}
