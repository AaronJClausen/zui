const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_gpu_gl = @import("zui_gpu_gl");
const zui_gpu_vulkan = @import("zui_gpu_vulkan");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const approved = @import("test_card_approved_images");
const backend_under_test = @import("backend_under_test.zig");

const testing = std.testing;

test {
    _ = @import("switched_backends_tests.zig");
    _ = @import("stream_tests.zig");
}
const card_size = test_card.window_size;

/// The card draws no image, so the reference resolves none.
const NoImages = struct {
    pub const Handle = zui_gpu.Image;

    pub fn imageOf(_: NoImages, _: Handle) zui_draw.reference.Image {
        return .{ .width = 0, .height = 0, .texels = &.{} };
    }
};

/// The card's scenes drawn through the renderer on `Backend` alone, whose
/// allocator fails once `init` is done, beside the CPU reference that says
/// what drew each pixel. It keeps pointers into itself, so it is
/// initialized where it stays.
fn CardThroughRenderer(comptime Backend: type) type {
    return struct {
        const Card = @This();
        const OnBackend = zui_gpu_renderer.Renderer(.{ .backends = &.{Backend} });

        harness: headless.Harness(OnBackend) = .{},
        reference: zui_draw.ConformanceReferenceOf(NoImages) = undefined,
        failing_after_init: std.testing.FailingAllocator = undefined,
        renderer: OnBackend = .{},
        drawn: [card_size[0] * card_size[1]][4]u8 = undefined,
        areas: [std.enums.values(test_card.Region).len]zui_testing.SnapshotRegion = undefined,

        fn init(card: *Card, gpa: std.mem.Allocator) !void {
            card.* = .{ .failing_after_init = .init(gpa, .{}) };
            try card.harness.init(gpa, testing.io);
            errdefer card.harness.deinit();
            try card.reference.init(gpa, &card.harness.text, card_size, .{});
            errdefer card.reference.deinit(gpa);
            card.reference.renderer.clear_color = card.harness.card.background();
            try backend_under_test.initOrSkip(&card.renderer, card.failing_after_init.allocator(), testing.io, null, &card.harness.text);
            card.renderer.clear_color = card.harness.card.background();
            card.failing_after_init.fail_index = card.failing_after_init.alloc_index;
            card.failing_after_init.resize_fail_index = card.failing_after_init.resize_index;
        }

        fn deinit(card: *Card, gpa: std.mem.Allocator) void {
            card.renderer.deinit();
            card.reference.deinit(gpa);
            card.harness.deinit();
        }

        fn draw(card: *Card, scene: test_card.Scene) !void {
            const frame = card.harness.heldFrame(scene);
            defer card.harness.ui.release(frame);
            try frame.diagnostics.check();
            try card.reference.draw(frame, card_size, .sdr);
            card.areas = headless.regionsOf(frame);
            try card.renderer.zuiSubmit(.offscreen(.{ .pixel_size = card_size }), frame);
            try card.renderer.diagnostics.check();
            try card.renderer.readFrame(.main, std.mem.sliceAsBytes(&card.drawn));
        }
    };
}

fn expectEverySceneApproved(comptime Backend: type) !void {
    if (comptime !backend_under_test.isTriedHere(Backend)) return backend_under_test.skipNotTried(Backend);
    const card = try testing.allocator.create(CardThroughRenderer(Backend));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator);
    defer card.deinit(testing.allocator);
    var failed = false;
    inline for (comptime std.enums.values(test_card.Scene)) |scene| {
        try card.draw(scene);
        const decoded = try zui_draw.png.read(testing.allocator, approved.of(@tagName(scene)));
        defer decoded.deinit(testing.allocator);
        const comparison = zui_testing.compareImages(&card.reference, card_size, &card.drawn, decoded.texels, &card.areas, .{ 1, 1 }, null);
        if (!comparison.passes()) failed = true;
        if (!comparison.passes() or report_distances) {
            const capabilities = card.renderer.gpu.capabilities();
            std.debug.print("{t} on {t}, {s}: {f}\n", .{ scene, capabilities.api, capabilities.adapter, comparison });
        }
    }
    try testing.expect(!card.failing_after_init.has_induced_failure);
    if (failed) return error.TestUnexpectedResult;
    try backend_under_test.expectNoValidationErrors(&card.renderer);
}

test "every scene of the test card, drawn through the renderer on Direct3D 12 with an allocator that fails after init, is its approved image within the reference's tolerance for each kind" {
    try expectEverySceneApproved(zui_gpu_direct3d.Direct3D12);
}

test "every scene of the test card, drawn through the renderer on Vulkan with an allocator that fails after init, is its approved image within the reference's tolerance for each kind" {
    try expectEverySceneApproved(zui_gpu_vulkan.Vulkan);
}

test "every scene of the test card, drawn through the renderer on OpenGL with an allocator that fails after init, is its approved image within the reference's tolerance for each kind" {
    try expectEverySceneApproved(zui_gpu_gl.OpenGl);
}

test "every scene of the test card, drawn through the renderer on OpenGL ES with an allocator that fails after init, is its approved image within the reference's tolerance for each kind" {
    try expectEverySceneApproved(zui_gpu_gl.OpenGlEs);
}

test "with no backend starting, every scene of the test card is drawn through the CPU renderer, its approved image pixel for pixel, allocating nothing after init, and the report names the backend's error" {
    const OnFailingBackend = zui_gpu_renderer.Renderer(.{ .backends = &.{zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing })} });
    const Card = struct {
        harness: headless.Harness(OnFailingBackend) = .{},
        failing_after_init: std.testing.FailingAllocator = undefined,
        renderer: OnFailingBackend = .{},
        drawn: [card_size[0] * card_size[1]][4]u8 = undefined,
    };
    const card = try testing.allocator.create(Card);
    defer testing.allocator.destroy(card);
    card.* = .{ .failing_after_init = .init(testing.allocator, .{}) };
    try card.harness.init(testing.allocator, testing.io);
    defer card.harness.deinit();
    try card.renderer.init(.{ .gpa = card.failing_after_init.allocator(), .io = testing.io, .surface = null }, &card.harness.text);
    defer card.renderer.deinit();
    card.failing_after_init.fail_index = card.failing_after_init.alloc_index;
    card.failing_after_init.resize_fail_index = card.failing_after_init.resize_index;
    card.renderer.clear_color = card.harness.card.background();

    try testing.expectEqual(zui_gpu_renderer.DrawingThrough.cpu_renderer, card.renderer.drawing_through);
    var report_text: [128]u8 = undefined;
    const written = try std.fmt.bufPrint(&report_text, "{f}", .{zui_gpu_renderer.ReportText{ .report = card.renderer.startReport() }});
    try testing.expectEqualStrings("no backend started: recording failed with error.DriverMissing", written);

    var failed = false;
    inline for (comptime std.enums.values(test_card.Scene)) |scene| {
        const frame = card.harness.heldFrame(scene);
        defer card.harness.ui.release(frame);
        try frame.diagnostics.check();
        try card.renderer.zuiSubmit(.offscreen(.{ .pixel_size = card_size }), frame);
        try card.renderer.diagnostics.check();
        try card.renderer.readFrame(.main, std.mem.sliceAsBytes(&card.drawn));
        const decoded = try zui_draw.png.read(testing.allocator, approved.of(@tagName(scene)));
        defer decoded.deinit(testing.allocator);
        var differing: usize = 0;
        for (decoded.pixels().texels, card.drawn) |wanted, found| differing += @intFromBool(!std.mem.eql(u8, &wanted, &found));
        if (differing > 0) {
            failed = true;
            std.debug.print("the test card's {t} scene, drawn through the CPU renderer, differs from its approved image in {d} pixels\n", .{ scene, differing });
        }
    }
    try testing.expectEqual(0, card.renderer.last_frame.draws);
    try testing.expect(!card.failing_after_init.has_induced_failure);
    if (failed) return error.TestUnexpectedResult;
}

/// Prints each scene's distance from its approved image, which a
/// passing test otherwise keeps quiet.
const report_distances = false;
