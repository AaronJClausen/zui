const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const zui_draw = @import("zui_draw");

const CpuRenderer = zui_draw.CpuRenderer;
const testing = std.testing;

/// The renderer drawing into its own SDR target, read back as it holds
/// it. It keeps pointers into itself, so it is initialized where it
/// stays.
const OffscreenHarness = struct {
    pub const config: zui.Config = .{
        .Text = zui_testing.FixedMetricsText(u16),
        .commands = CpuRenderer.zui_commands,
        .ImageHandle = CpuRenderer.ImageHandle,
    };

    measuring: zui_testing.FixedMetricsText(u16) = .{},
    boxes: zui_glyphs.testing.BoxFonts = .{},
    drawn: CpuRenderer = undefined,
    image_texel: [4]u8 = undefined,

    fn init(harness: *OffscreenHarness, gpa: std.mem.Allocator) !void {
        harness.* = .{};
        harness.drawn = try .init(gpa, &harness.boxes, .{ .target_size_limit = zui_testing.renderer_viewport });
    }

    fn deinit(harness: *OffscreenHarness, gpa: std.mem.Allocator) void {
        harness.drawn.deinit(gpa);
    }

    pub fn renderer(harness: *OffscreenHarness) *CpuRenderer {
        return &harness.drawn;
    }

    pub fn text(harness: *OffscreenHarness) *zui_testing.FixedMetricsText(u16) {
        return &harness.measuring;
    }

    pub fn beginDraw(_: *OffscreenHarness, size: [2]u32) zui.Surface {
        return .{ .offscreen = .{ .size = size } };
    }

    pub fn pixel(harness: *OffscreenHarness, x: u32, y: u32) zui.Color {
        return harness.drawn.pixel(x, y);
    }

    pub fn image(harness: *OffscreenHarness, color: zui.Color) zui_draw.reference.Image {
        harness.image_texel = .{ color.r, color.g, color.b, color.a };
        return .{ .width = 1, .height = 1, .texels = @as(*const [1][4]u8, &harness.image_texel) };
    }
};

test "the CPU reference's renderer conforms, read back from its own target" {
    var harness: OffscreenHarness = undefined;
    try harness.init(testing.allocator);
    defer harness.deinit(testing.allocator);
    try zui_testing.expectRendererConforms(CpuRenderer, &harness, .{ .gpa = testing.allocator, .io = testing.io });
    try harness.drawn.diagnostics.check();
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
            try renderer.zuiSubmit(.{ .offscreen = .{ .size = .{ 64, 48 }, .format = format } }, frame);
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
    try testing.expectError(error.TargetTooLarge, renderer.zuiSubmit(.{ .offscreen = .{ .size = .{ 32, 16 } } }, frame));
    try testing.expectError(error.OutputFormatNotReserved, renderer.zuiSubmit(.{ .offscreen = .{ .size = .{ 16, 16 }, .format = .scrgb_fp16 } }, frame));
    try testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(.{ .web = .{ .canvas = 0 } }, frame));
    try renderer.zuiSubmit(.{ .offscreen = .{ .size = .{ 16, 16 } } }, frame);
}
