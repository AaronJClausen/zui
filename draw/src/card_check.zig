//! The test card's scenes compared with the CPU reference's drawing of
//! them: a renderer's pixels beyond what `zui_testing.reference_tolerances`
//! allow for the kinds that drew them are named by region, and written
//! with the reference's and a diff image where a directory is given.
//!
//! ```zig
//! var check: zui_card_check.CardCheck(Renderer) = undefined;
//! try check.init(gpa, io, try zui_card_check.openFailures(io, failures_path));
//! defer check.deinit();
//! var renderer: Renderer = ...; // initialized with &check.harness.text
//! renderer.clear_color = check.harness.card.background();
//! const failing = try check.checkEveryScene(MyDrawing{ .renderer = &renderer });
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_draw = @import("zui_draw");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const approved = @import("test_card_approved_images");
const card_images = @import("test_card_images.zig");

/// The variable naming the directory that failing comparisons write their
/// images to.
pub const failures_environment_variable = "ZUI_TEST_CARD_FAILURES";

/// The directory `path` names, made when it is missing, or null when there
/// is no path or it is empty.
pub fn openFailures(io: std.Io, path: ?[]const u8) !?std.Io.Dir {
    const named = path orelse return null;
    if (named.len == 0) return null;
    return try std.Io.Dir.cwd().createDirPathOpen(io, named, .{});
}

/// The card's size in pixels at `scale`.
pub fn targetSizeAt(scale: f32) [2]u32 {
    return .{
        @intFromFloat(@round(@as(f32, @floatFromInt(test_card.window_size[0])) * scale)),
        @intFromFloat(@round(@as(f32, @floatFromInt(test_card.window_size[1])) * scale)),
    };
}

/// The scales every scene is drawn at.
pub const scales = zui_testing.reference_scales;

/// The largest target the card is drawn into, at the last of
/// `zui_testing.reference_scales`.
pub const largest_target: [2]u32 = targetSizeAt(zui_testing.reference_scales[zui_testing.reference_scales.len - 1]);

fn NoImages(comptime Image: type) type {
    return struct {
        pub const Handle = Image;

        pub fn imageOf(_: @This(), _: Handle) zui_draw.reference.Image {
            return .{ .width = 0, .height = 0, .texels = &.{} };
        }
    };
}

fn drawsReferenceImages(comptime Renderer: type) bool {
    if (!@hasDecl(Renderer, "ImageHandle")) return true;
    return Renderer.ImageHandle == void or Renderer.ImageHandle == zui_draw.reference.Image;
}

fn ReferenceOf(comptime Renderer: type) type {
    return if (drawsReferenceImages(Renderer)) zui_draw.ConformanceReference else zui_draw.ConformanceReferenceOf(NoImages(Renderer.ImageHandle));
}

/// What the reference drew of a frame, kept to be compared with a drawing
/// of it once the frame is gone.
pub const Captured = struct {
    size: [2]u32,
    scale: [2]f32,
    areas: [std.enums.values(test_card.Region).len]zui_testing.SnapshotRegion,
    texels: [][4]u8,
    kinds: []zui_draw.reference.PixelKinds,

    pub fn deinit(captured: Captured, gpa: std.mem.Allocator) void {
        gpa.free(captured.texels);
        gpa.free(captured.kinds);
    }

    pub fn kindsAt(captured: *const Captured, x: u32, y: u32) zui_draw.reference.PixelKinds {
        return captured.kinds[@as(usize, y) * captured.size[0] + x];
    }
};

/// The test card's scenes drawn by `Renderer`, compared with the CPU
/// reference's drawing of the same frames. The card draws no image, so the
/// reference resolves none. It keeps pointers into itself, so it is
/// initialized where it stays.
pub fn CardCheck(comptime Renderer: type) type {
    return struct {
        const Check = @This();

        pub const Harness = headless.Harness(Renderer);

        harness: Harness = .{},
        reference: ReferenceOf(Renderer) = undefined,
        /// What a renderer's frame is read into, for `compare`.
        drawn: [][4]u8 = &.{},
        diff: [][4]u8 = &.{},
        gpa: std.mem.Allocator = undefined,
        io: std.Io = undefined,
        failures: ?std.Io.Dir = null,
        /// The last comparison with the reference.
        last_comparison: zui_testing.ImageComparison = .{},

        pub fn init(check: *Check, gpa: std.mem.Allocator, io: std.Io, failures: ?std.Io.Dir) !void {
            check.* = .{ .gpa = gpa, .io = io, .failures = failures };
            try check.harness.init(gpa, io);
            errdefer check.harness.deinit();
            if (comptime drawsReferenceImages(Renderer)) {
                try check.reference.init(gpa, &check.harness.text, largest_target);
            } else {
                try check.reference.init(gpa, &check.harness.text, largest_target, .{});
            }
            errdefer check.reference.deinit(gpa);
            check.reference.drawn.clear_color = check.harness.card.background();
            check.drawn = try gpa.alloc([4]u8, largest_target[0] * largest_target[1]);
            errdefer gpa.free(check.drawn);
            check.diff = try gpa.alloc([4]u8, largest_target[0] * largest_target[1]);
        }

        pub fn deinit(check: *Check) void {
            check.gpa.free(check.diff);
            check.gpa.free(check.drawn);
            check.reference.deinit(check.gpa);
            check.harness.deinit();
            if (check.failures) |*directory| directory.close(check.io);
        }

        /// `scene` held until it settles, declared at `scale`; the caller
        /// releases it with `releaseFrame`.
        pub fn holdScene(check: *Check, scene: test_card.Scene, scale: f32) *const Harness.Ui.Frame {
            check.harness.card.scale_without_host = .{ scale, scale };
            return check.harness.heldFrame(scene);
        }

        pub fn releaseFrame(check: *Check, frame: *const Harness.Ui.Frame) void {
            check.harness.ui.release(frame);
        }

        /// Every scene, in the order the approved images were drawn in, at
        /// each scale of `zui_testing.reference_scales`, drawn by `drawing`
        /// and compared with the reference and, at a scale of 1, the
        /// approved image; how many of them differ from either. `drawing`
        /// declares `fn drawInto(drawing, size: [2]u32, frame, texels:
        /// [][4]u8) !void`, which draws `frame` into a target of `size` and
        /// reads it back into `texels`, its top row first.
        pub fn checkEveryScene(check: *Check, drawing: anytype) !usize {
            var differing: usize = 0;
            for (zui_testing.reference_scales) |scale| for (std.enums.values(test_card.Scene)) |scene| {
                const frame = check.holdScene(scene, scale);
                defer check.releaseFrame(frame);
                try frame.diagnostics.check();
                const size = targetSizeAt(scale);
                const drawn = check.drawn[0 .. size[0] * size[1]];
                try drawing.drawInto(size, frame, drawn);
                var agrees = try check.compare(scene, size, frame, drawn);
                if (scale == 1) agrees = try check.compareApproved(scene, headless.regionsOf(frame), drawn) and agrees;
                if (!agrees) differing += 1;
            };
            return differing;
        }

        /// Whether `drawn`, `size`'s texels, is what the reference draws of
        /// `frame`, a frame of `scene`, within the tolerance of the kinds
        /// that drew each pixel. What differs is printed by region, and
        /// written to the failures directory, if there is one.
        pub fn compare(check: *Check, scene: test_card.Scene, size: [2]u32, frame: anytype, drawn: []const [4]u8) !bool {
            try check.reference.draw(frame, size, .sdr);
            const texel_count = @as(usize, size[0]) * size[1];
            check.last_comparison = try check.judge(scene, size, frame.params.scale, &headless.regionsOf(frame), &check.reference, "reference", drawn, check.reference.drawn.sdrTarget().texels[0..texel_count]);
            return check.last_comparison.passes();
        }

        /// The reference's drawing of `frame`, in `size` pixels, kept.
        pub fn captureReference(check: *Check, gpa: std.mem.Allocator, size: [2]u32, frame: anytype) !Captured {
            try check.reference.draw(frame, size, .sdr);
            const texel_count = @as(usize, size[0]) * size[1];
            const texels = try gpa.dupe([4]u8, check.reference.drawn.sdrTarget().texels[0..texel_count]);
            errdefer gpa.free(texels);
            return .{
                .size = size,
                .scale = frame.params.scale,
                .areas = headless.regionsOf(frame),
                .texels = texels,
                .kinds = try gpa.dupe(zui_draw.reference.PixelKinds, check.reference.kinds[0..texel_count]),
            };
        }

        /// `compare` with what `captureReference` kept of the frame.
        pub fn compareCaptured(check: *Check, scene: test_card.Scene, captured: *const Captured, drawn: []const [4]u8) !bool {
            const comparison = try check.judge(scene, captured.size, captured.scale, &captured.areas, captured, "reference", drawn, captured.texels);
            return comparison.passes();
        }

        /// Whether `drawn`, the card's size in pixels at a scale of 1, is
        /// `scene`'s approved image, within the tolerance of the kinds that the
        /// last reference drawing says drew each pixel.
        pub fn compareApproved(check: *Check, scene: test_card.Scene, areas: [std.enums.values(test_card.Region).len]zui_testing.SnapshotRegion, drawn: []const [4]u8) !bool {
            const decoded = try zui_draw.png.read(check.gpa, switch (scene) {
                inline else => |each| approved.of(@tagName(each)),
            });
            defer decoded.deinit(check.gpa);
            const comparison = try check.judge(scene, test_card.window_size, .{ 1, 1 }, &areas, &check.reference, "approved", drawn, decoded.texels);
            return comparison.passes();
        }

        fn judge(check: *Check, scene: test_card.Scene, size: [2]u32, scale: [2]f32, areas: []const zui_testing.SnapshotRegion, reference: anytype, against: []const u8, drawn: []const [4]u8, expected: []const [4]u8) !zui_testing.ImageComparison {
            const texel_count = @as(usize, size[0]) * size[1];
            const comparison = zui_testing.compareImages(reference, size, drawn, expected, areas, scale, check.diff[0..texel_count]);
            if (comparison.passes()) return comparison;
            std.debug.print("the test card's {t} scene at a scale of {d}, drawn differently from the {s}: {f}\n", .{ scene, scale[0], against, comparison });
            if (check.failures) |directory| check.writeImages(directory, scene, size, scale[0], against, drawn, expected) catch |err| {
                std.debug.print("its images were not written: {t}\n", .{err});
            };
            return comparison;
        }

        fn writeImages(check: *Check, directory: std.Io.Dir, scene: test_card.Scene, size: [2]u32, scale: f32, against: []const u8, drawn: []const [4]u8, expected: []const [4]u8) !void {
            const texel_count = @as(usize, size[0]) * size[1];
            var name_buffer: [96]u8 = undefined;
            var diff_part_buffer: [32]u8 = undefined;
            const images = [_]struct { part: []const u8, texels: []const [4]u8 }{
                .{ .part = "drawn", .texels = drawn[0..texel_count] },
                .{ .part = against, .texels = expected },
                .{ .part = try std.fmt.bufPrint(&diff_part_buffer, "{s}-diff", .{against}), .texels = check.diff[0..texel_count] },
            };
            for (images) |image| {
                const name = try std.fmt.bufPrint(&name_buffer, "{t}-{d}.{s}.png", .{ scene, scale, image.part });
                var encoded: std.Io.Writer.Allocating = .init(check.gpa);
                defer encoded.deinit();
                try zui_draw.png.write(check.gpa, &encoded.writer, .{ .width = size[0], .height = size[1], .texels = image.texels });
                try directory.writeFile(check.io, .{ .sub_path = name, .data = encoded.written() });
            }
        }
    };
}

fn OffscreenDrawing(comptime Renderer: type) type {
    return struct {
        renderer: *Renderer,

        pub fn drawInto(drawing: @This(), size: [2]u32, frame: anytype, texels: [][4]u8) !void {
            try drawing.renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
            try drawing.renderer.diagnostics.check();
            @memcpy(texels, drawing.renderer.sdrTarget().texels[0..texels.len]);
        }
    };
}

fn CheckedRenderer(comptime Renderer: type) type {
    return struct {
        check: CardCheck(Renderer) = .{},
        renderer: Renderer = undefined,

        fn init(checked: *@This(), failures: ?std.Io.Dir) !void {
            try checked.check.init(std.testing.allocator, std.testing.io, failures);
            errdefer checked.check.deinit();
            checked.renderer = try .init(std.testing.allocator, &checked.check.harness.text, .{ .target_size_limit = largest_target });
            checked.renderer.clear_color = checked.check.harness.card.background();
        }

        fn deinit(checked: *@This()) void {
            checked.renderer.deinit(std.testing.allocator);
            checked.check.deinit();
        }
    };
}

test "the reference's own renderer is every scene's reference, at every scale and exactly the approved image at a scale of 1" {
    const checked = try std.testing.allocator.create(CheckedRenderer(zui_draw.CpuRenderer));
    defer std.testing.allocator.destroy(checked);
    try checked.init(null);
    defer checked.deinit();
    try std.testing.expectEqual(0, try checked.check.checkEveryScene(OffscreenDrawing(zui_draw.CpuRenderer){ .renderer = &checked.renderer }));
}

test "a corner a level off passes the tolerance, which only the exact check against the approved image sees" {
    const checked = try std.testing.allocator.create(CheckedRenderer(zui_draw.CpuRenderer));
    defer std.testing.allocator.destroy(checked);
    try checked.init(null);
    defer checked.deinit();
    const check = &checked.check;
    const texel_count = test_card.window_size[0] * test_card.window_size[1];
    const frame = check.holdScene(.rest, 1);
    defer check.releaseFrame(frame);
    const drawing: OffscreenDrawing(zui_draw.CpuRenderer) = .{ .renderer = &checked.renderer };
    try drawing.drawInto(test_card.window_size, frame, check.drawn[0..texel_count]);
    const decoded = try zui_draw.png.read(std.testing.allocator, approved.of("rest"));
    defer decoded.deinit(std.testing.allocator);
    const approved_pixels = decoded.pixels();
    try std.testing.expectEqual(null, card_images.difference(approved_pixels, .{ .width = approved_pixels.width, .height = approved_pixels.height, .texels = check.drawn[0..texel_count] }));

    check.drawn[0][0] +%= 1;
    const found = card_images.difference(approved_pixels, .{ .width = approved_pixels.width, .height = approved_pixels.height, .texels = check.drawn[0..texel_count] }).?;
    try std.testing.expectEqual(1, found.count);
    try std.testing.expectEqual([2]u32{ 0, 0 }, found.first);
    try std.testing.expect(try check.compare(.rest, test_card.window_size, frame, check.drawn[0..texel_count]));
    try std.testing.expect(try check.compareApproved(.rest, headless.regionsOf(frame), check.drawn[0..texel_count]));
}

test "a renderer whose corners are rounder than the card's fails naming a rectangle's edge, and writes its image, the reference's and their difference" {
    const Rounder = zui_draw.testing.MutatedCpuRenderer(.corner_radius);
    var failures = std.testing.tmpDir(.{});
    defer failures.cleanup();
    const checked = try std.testing.allocator.create(CheckedRenderer(Rounder));
    defer std.testing.allocator.destroy(checked);
    try checked.init(try failures.dir.openDir(std.testing.io, ".", .{}));
    defer checked.deinit();
    const check = &checked.check;

    const frame = check.holdScene(.rest, 1);
    defer check.releaseFrame(frame);
    try OffscreenDrawing(Rounder).drawInto(.{ .renderer = &checked.renderer }, test_card.window_size, frame, check.drawn[0 .. test_card.window_size[0] * test_card.window_size[1]]);
    try std.testing.expect(!try check.compare(.rest, test_card.window_size, frame, check.drawn[0 .. test_card.window_size[0] * test_card.window_size[1]]));

    const comparison = check.last_comparison;
    var found_edge = false;
    for (comparison.differingRegions()) |region| {
        if (region.kind == .rectangle_edge and std.mem.eql(u8, region.area, "geometry")) found_edge = true;
    }
    try std.testing.expect(found_edge);

    for ([_][]const u8{ "rest-1.drawn.png", "rest-1.reference.png", "rest-1.reference-diff.png" }) |name| {
        const bytes = try failures.dir.readFileAlloc(std.testing.io, name, std.testing.allocator, .limited(1 << 24));
        defer std.testing.allocator.free(bytes);
        const decoded = try zui_draw.png.read(std.testing.allocator, bytes);
        defer decoded.deinit(std.testing.allocator);
        try std.testing.expectEqual(test_card.window_size, [2]u32{ decoded.width, decoded.height });
    }
}
