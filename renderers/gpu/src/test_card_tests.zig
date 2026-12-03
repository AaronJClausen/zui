const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const approved = @import("test_card_approved_images");

const testing = std.testing;
const OnDirect3D12 = zui_gpu_renderer.Renderer(.{ .backends = &.{zui_gpu_direct3d.Direct3D12} });
const Harness = headless.Harness(OnDirect3D12);
const card_size = test_card.window_size;

/// The card draws no image, so the reference resolves none.
const NoImages = struct {
    pub const Handle = zui_gpu.Image;

    pub fn imageOf(_: NoImages, _: Handle) zui_draw.reference.Image {
        return .{ .width = 0, .height = 0, .texels = &.{} };
    }
};

/// The card's scenes drawn through the renderer, whose allocator fails
/// once `init` is done, beside the CPU reference that says what drew each
/// pixel. It keeps pointers into itself, so it is initialized where it
/// stays.
const CardThroughRenderer = struct {
    harness: Harness = .{},
    reference: zui_draw.ConformanceReferenceOf(NoImages) = undefined,
    failing_after_init: std.testing.FailingAllocator = undefined,
    renderer: OnDirect3D12 = .{},
    drawn: [card_size[0] * card_size[1]][4]u8 = undefined,

    fn init(card: *CardThroughRenderer, gpa: std.mem.Allocator) !void {
        card.* = .{ .failing_after_init = .init(gpa, .{}) };
        try card.harness.init(gpa, testing.io);
        errdefer card.harness.deinit();
        try card.reference.init(gpa, &card.harness.text, card_size, .{});
        errdefer card.reference.deinit(gpa);
        card.reference.drawn.clear_color = card.harness.card.background();
        try initOrSkip(&card.renderer, card.failing_after_init.allocator(), &card.harness.text);
        card.renderer.clear_color = card.harness.card.background();
        card.failing_after_init.fail_index = card.failing_after_init.alloc_index;
        card.failing_after_init.resize_fail_index = card.failing_after_init.resize_index;
    }

    fn deinit(card: *CardThroughRenderer, gpa: std.mem.Allocator) void {
        card.renderer.deinit();
        card.reference.deinit(gpa);
        card.harness.deinit();
    }

    fn draw(card: *CardThroughRenderer, scene: test_card.Scene) !void {
        const frame = card.harness.heldFrame(scene);
        defer card.harness.ui.release(frame);
        try frame.diagnostics.check();
        try card.reference.draw(frame, card_size, .sdr);
        try card.renderer.zuiSubmit(.offscreen(.{ .pixel_size = card_size }), frame);
        try card.renderer.diagnostics.check();
        try card.renderer.readOffscreen(.main, std.mem.sliceAsBytes(&card.drawn));
    }
};

/// Started with the debug layer where it is installed, or the test
/// skipped, saying why, where no adapter, WARP among them, starts.
fn initOrSkip(renderer: *OnDirect3D12, gpa: std.mem.Allocator, text: anytype) !void {
    renderer.init(.{ .gpa = gpa, .io = testing.io, .surface = null, .preferences = .{ .validation = true } }, text) catch |err| {
        const outcome = renderer.startReport().attempts[0].outcome;
        if (outcome == .failed and (outcome.failed == error.DriverMissing or outcome.failed == error.NoSuitableAdapter)) {
            std.debug.print("skipped, as Direct3D 12 did not start ({t})\n", .{outcome.failed});
            return error.SkipZigTest;
        }
        return err;
    };
}

test "every scene of the test card, drawn through the renderer on Direct3D 12 with an allocator that fails after init, is its approved image within the reference's tolerance for each kind" {
    const card = try testing.allocator.create(CardThroughRenderer);
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator);
    defer card.deinit(testing.allocator);
    var failed = false;
    inline for (comptime std.enums.values(test_card.Scene)) |scene| {
        try card.draw(scene);
        const decoded = try zui_draw.png.read(testing.allocator, approved.of(@tagName(scene)));
        defer decoded.deinit(testing.allocator);
        const distance = distanceFrom(&card.reference, &card.drawn, decoded.pixels());
        if (!distance.passes()) failed = true;
        if (!distance.passes() or report_distances) distance.report(scene, card.renderer.gpu.capabilities());
    }
    try testing.expect(!card.failing_after_init.has_induced_failure);
    if (failed) return error.TestUnexpectedResult;
    try testing.expectEqual(0, card.renderer.gpu.backendAt(0).?.validationErrorCount());
}

/// Prints each scene's distance from its approved image, which a
/// passing test otherwise keeps quiet.
const report_distances = false;

/// How far a drawing of a scene is from its approved image: the largest
/// difference among the pixels the reference drew, in levels of the sRGB
/// encoding, where it is, and the pixels beyond their kinds' tolerance.
const Distance = struct {
    largest: f32 = 0,
    at: [2]u32 = .{ 0, 0 },
    kind: zui_testing.PixelKind = .rectangle_interior,
    beyond_tolerance: usize = 0,
    first_beyond: ?[2]u32 = null,
    /// Pixels the reference drew nothing on that are not the background.
    background_changed: usize = 0,

    fn passes(distance: Distance) bool {
        return distance.beyond_tolerance == 0 and distance.background_changed == 0;
    }

    fn report(distance: Distance, scene: test_card.Scene, capabilities: zui_gpu.Capabilities) void {
        std.debug.print("{t} on {t}, {s}: largest difference {d} at ({d}, {d}), the reference's {s}; {d} pixels beyond their tolerance, first at {any}; {d} pixels of the background changed\n", .{
            scene,          capabilities.api,            capabilities.adapter,      distance.largest,      distance.at[0],
            distance.at[1], distance.kind.description(), distance.beyond_tolerance, distance.first_beyond, distance.background_changed,
        });
    }
};

fn distanceFrom(reference: anytype, drawn: []const [4]u8, expected: zui_draw.png.Pixels) Distance {
    var distance: Distance = .{};
    for (0..card_size[1]) |row| for (0..card_size[0]) |column| {
        const x: u32 = @intCast(column);
        const y: u32 = @intCast(row);
        const index = row * card_size[0] + column;
        const found = drawn[index];
        const wanted = expected.texels[index];
        const kinds, const topmost = zui_testing.kindsOf(reference.kindsAt(x, y));
        if (kinds.count() == 0) {
            if (!std.mem.eql(u8, &found, &wanted)) distance.background_changed += 1;
            continue;
        }
        const difference = zui_testing.levelDifference(zui_testing.encodedLevels(colorOf(found)), zui_testing.encodedLevels(colorOf(wanted)));
        if (difference > distance.largest) {
            distance.largest = difference;
            distance.at = .{ x, y };
            distance.kind = topmost;
        }
        if (difference > @as(f32, @floatFromInt(zui_testing.toleranceOf(kinds)))) {
            distance.beyond_tolerance += 1;
            if (distance.first_beyond == null) distance.first_beyond = .{ x, y };
        }
    };
    return distance;
}

fn colorOf(texel: [4]u8) zui.Color {
    return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
}
