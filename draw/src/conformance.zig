const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const zui_draw = @import("zui_draw");

const CpuRenderer = zui_draw.CpuRenderer;
const testing = std.testing;

/// `Renderer`, the CPU reference's renderer or a mutation of it, drawing
/// into its own target of `format`, read back as it holds it, and
/// compared with the reference. It keeps pointers into itself, so it is
/// initialized where it stays.
fn OffscreenHarness(comptime Renderer: type, comptime format: zui.OutputFormat) type {
    return struct {
        const Harness = @This();

        pub const config: zui.Config = .{
            .Text = zui_testing.FixedMetricsText(u16),
            .commands = Renderer.zui_commands,
            .ImageHandle = Renderer.ImageHandle,
        };

        measuring: zui_testing.FixedMetricsText(u16) = .{},
        boxes: zui_glyphs.testing.BoxFonts = .{},
        drawn: Renderer = undefined,
        cpu_reference: zui_draw.ConformanceReference = undefined,
        image_texel: [4]u8 = undefined,

        fn init(harness: *Harness, gpa: std.mem.Allocator) !void {
            harness.* = .{};
            harness.drawn = try .init(gpa, &harness.boxes, .{ .target_size_limit = zui_testing.largest_reference_target, .output_formats = .initOne(format) });
            errdefer harness.drawn.deinit(gpa);
            try harness.cpu_reference.init(gpa, &harness.boxes, zui_testing.largest_reference_target);
        }

        fn deinit(harness: *Harness, gpa: std.mem.Allocator) void {
            harness.cpu_reference.deinit(gpa);
            harness.drawn.deinit(gpa);
        }

        pub fn renderer(harness: *Harness) *Renderer {
            return &harness.drawn;
        }

        pub fn text(harness: *Harness) *zui_testing.FixedMetricsText(u16) {
            return &harness.measuring;
        }

        pub fn reference(harness: *Harness) *zui_draw.ConformanceReference {
            return &harness.cpu_reference;
        }

        pub fn beginDraw(_: *Harness, size: [2]u32) zui.Surface {
            return .offscreen(.{ .pixel_size = size, .format = format });
        }

        pub fn pixel(harness: *Harness, x: u32, y: u32) zui.Color {
            return harness.drawn.pixel(x, y);
        }

        pub fn extendedPixel(harness: *Harness, x: u32, y: u32) zui.ExtendedColor {
            return harness.drawn.extendedPixel(x, y);
        }

        pub fn image(harness: *Harness, color: zui.Color) zui_draw.reference.Image {
            harness.image_texel = .{ color.r, color.g, color.b, color.a };
            return .{ .width = 1, .height = 1, .texels = @as(*const [1][4]u8, &harness.image_texel) };
        }
    };
}

/// On the heap, since its targets' slices are its own.
fn violationOf(comptime Renderer: type, comptime format: zui.OutputFormat) !?zui_testing.RendererViolation {
    const harness = try testing.allocator.create(OffscreenHarness(Renderer, format));
    defer testing.allocator.destroy(harness);
    try harness.init(testing.allocator);
    defer harness.deinit(testing.allocator);
    return zui_testing.findRendererViolation(Renderer, harness, .{ .gpa = testing.allocator, .io = testing.io });
}

test "the CPU reference's renderer conforms, compared with the reference at every scale, into an SDR and a half-float target" {
    inline for (.{ zui.OutputFormat.sdr, .scrgb_fp16 }) |format| {
        if (try violationOf(CpuRenderer, format)) |violation| {
            std.debug.print("{t}: {s}\n", .{ format, violation.description() });
            return violation.kind;
        }
    }
}

fn expectMutationNamed(comptime mutation: zui_draw.reference.Mutation, comptime format: zui.OutputFormat, expected_description: []const u8) !void {
    const violation = (try violationOf(zui_draw.testing.MutatedCpuRenderer(mutation), format)) orelse return error.MutationPassed;
    errdefer std.debug.print("{t}: {s}\n", .{ mutation, violation.description() });
    try testing.expectEqual(error.DiffersFromReference, violation.kind);
    try testing.expectEqualStrings(expected_description, violation.description());
}

test "a corner drawn rounder than declared differs from the reference, at a rectangle's edge" {
    try expectMutationNamed(.corner_radius, .sdr, "drew #203040 at (33, 16) in the corner shapes at a scale of 1, where the reference's rectangle's edge is #382b39, beyond 4; 1476 pixels so");
}

test "a border drawn thinner than declared differs from the reference, at the border" {
    try expectMutationNamed(.border_width, .sdr, "drew #203040 at (98, 18) in the reference scene at a scale of 1, where the reference's border is #ff8000, beyond 4; 464 pixels so");
}

test "a gradient run backwards differs from the reference, at the gradient" {
    try expectMutationNamed(.gradient_direction, .sdr, "drew #0408fe at (112, 96) in the reference scene at a scale of 1, where the reference's gradient is #fd090d, beyond 2; 2048 pixels so");
}

test "a glyph drawn a pixel aside differs from the reference, at the glyph" {
    try expectMutationNamed(.glyph_offset, .sdr, "drew #203040 at (64, 98) in the reference scene at a scale of 1, where the reference's glyph is #ffff00, beyond 2; 88 pixels so");
}

test "an image sampled transparent past its edges differs from the reference, at the image" {
    try expectMutationNamed(.image_sampling, .sdr, "drew #1e323f at (23, 96) in the reference scene at a scale of 1, where the reference's image is #1c4c49, beyond 2; 932 pixels so");
}

test "a shadow faded linearly differs from the reference, at the shadow" {
    try expectMutationNamed(.shadow_fade, .sdr, "drew #1e2d3c at (170, 8) in the compared shapes at a scale of 1, where the reference's shadow is #202f3f, beyond 2; 1042 pixels so");
}

test "a translucent color premultiplied twice differs from the reference, in either target" {
    try expectMutationNamed(.blend, .sdr, "drew #1c2e3a at (23, 96) in the reference scene at a scale of 1, where the reference's image is #1c4c49, beyond 2; 2124 pixels so");
    try expectMutationNamed(.blend, .scrgb_fp16, "drew (27.7, 46.1, 57.8) at (23, 96) in the reference scene at a scale of 1, where the reference's image is (27.7, 75.6, 72.5), beyond 2; 2124 pixels so");
}

test "the renderer allocates nothing after init, drawing frames of either color into either target" {
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: CpuRenderer = try .init(failing.allocator(), &boxes, .{ .target_size_limit = .{ 64, 48 }, .output_formats = .initFull() });
    defer renderer.deinit(failing.allocator());
    const allocations_at_init = failing.allocations;

    inline for (.{ zui.Color, zui.ExtendedColor }) |Color| {
        const Ui = zui.Context(.{ .Color = Color, .extended_color = Color == zui.ExtendedColor, .Text = zui_testing.FixedMetricsText(u16), .commands = CpuRenderer.zui_commands, .ImageHandle = CpuRenderer.ImageHandle });
        var measuring: zui_testing.FixedMetricsText(u16) = .{};
        var ui: Ui = try .init(testing.allocator, testing.io, &measuring);
        defer ui.deinit(testing.allocator);
        inline for (.{ zui.OutputFormat.sdr, .scrgb_fp16 }) |format| {
            ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 64, 48 } } });
            ui.open(.{ .decoration = .{ .background = .rgb(0x203040), .corner_radius = .all(6) }, .layout = .{ .sizing = .{ .width = .fixed(64), .height = .fixed(48) }, .padding = .all(4) } });
            ui.text("zui", .{ .color = .rgb(0xffffff) });
            ui.close();
            const frame = ui.endFrame();
            defer ui.release(frame);
            try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 64, 48 }, .format = format }), frame);
            try renderer.diagnostics.check();
        }
    }
    try testing.expectEqual(allocations_at_init, failing.allocations);
}

test "a surface the renderer did not reserve is refused" {
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: CpuRenderer = try .init(testing.allocator, &boxes, .{ .target_size_limit = .{ 16, 16 } });
    defer renderer.deinit(testing.allocator);
    const Ui = zui.Context(.{ .Text = zui_testing.FixedMetricsText(u16), .ImageHandle = CpuRenderer.ImageHandle });
    var measuring: zui_testing.FixedMetricsText(u16) = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &measuring);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 16, 16 } } });
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectError(error.TargetTooLarge, renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 32, 16 } }), frame));
    try testing.expectError(error.OutputFormatNotReserved, renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 16, 16 }, .format = .scrgb_fp16 }), frame));
    try testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(.embedded(.{ .pixel_size = .{ 16, 16 } }), frame));
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 16, 16 } }), frame);
}
