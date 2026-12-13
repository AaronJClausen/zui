const std = @import("std");
const zui = @import("zui");
const reference = @import("reference.zig");
const CpuRendererOf = @import("cpu_renderer.zig").CpuRendererOf;

/// The CPU reference as zui's renderer suite takes it from a harness. It
/// keeps pointers into itself: initialize it in place.
///
/// ```zig
/// const OffscreenHarness = struct {
///     cpu_reference: zui_draw.ConformanceReference,
///
///     pub fn reference(harness: *OffscreenHarness) *zui_draw.ConformanceReference {
///         return &harness.cpu_reference;
///     }
/// };
/// try harness.cpu_reference.init(gpa, &fonts, zui_testing.largest_reference_target);
/// ```
pub const ConformanceReference = ConformanceReferenceOf(void);

/// `ConformanceReference` whose image handles `Images` resolves, as
/// `CpuRendererOf` takes it; `init` takes `images` after the size limit.
pub fn ConformanceReferenceOf(comptime Images: type) type {
    return struct {
        const Self = @This();

        renderer: CpuRendererOf(Images, .{}),
        kinds: []reference.PixelKinds,
        size: [2]u32 = .{ 0, 0 },

        /// Reserves targets of both formats and a kind for each pixel, of
        /// `target_size_limit`. `text` is what the backend's frames are
        /// measured and drawn with, as `CpuRenderer.init` takes it.
        pub const init = if (Images == void) initDrawingReferenceImages else initDrawingImagesOf;

        fn initDrawingReferenceImages(self: *Self, gpa: std.mem.Allocator, text: anytype, target_size_limit: [2]u32) error{OutOfMemory}!void {
            return self.reserve(gpa, text, target_size_limit, {});
        }

        fn initDrawingImagesOf(self: *Self, gpa: std.mem.Allocator, text: anytype, target_size_limit: [2]u32, images: Images) error{OutOfMemory}!void {
            return self.reserve(gpa, text, target_size_limit, images);
        }

        fn reserve(self: *Self, gpa: std.mem.Allocator, text: anytype, target_size_limit: [2]u32, images: Images) error{OutOfMemory}!void {
            const kinds = try gpa.alloc(reference.PixelKinds, @as(usize, target_size_limit[0]) * target_size_limit[1]);
            errdefer gpa.free(kinds);
            self.* = .{
                .renderer = try .init(gpa, text, .{ .target_size_limit = target_size_limit, .output_formats = .initFull(), .streams = .{ .count = 0, .texels = 0 } }),
                .kinds = kinds,
            };
            self.renderer.images = images;
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.renderer.deinit(gpa);
            gpa.free(self.kinds);
        }

        /// Draws `frame`, a `*const Ui.Frame`, cleared to
        /// `renderer.clear_color`, and marks what drew each pixel.
        pub fn draw(self: *Self, frame: anytype, size: [2]u32, format: zui.OutputFormat) !void {
            try self.renderer.submitMarkingKinds(.offscreen(.{ .pixel_size = size, .format = format }), frame, self.kinds);
            try self.renderer.diagnostics.check();
            self.size = size;
        }

        pub fn pixel(self: *Self, x: u32, y: u32) zui.Color {
            return self.renderer.pixel(x, y);
        }

        pub fn extendedPixel(self: *Self, x: u32, y: u32) zui.ExtendedColor {
            return self.renderer.extendedPixel(x, y);
        }

        pub fn kindsAt(self: *const Self, x: u32, y: u32) reference.PixelKinds {
            return self.kinds[@as(usize, y) * self.size[0] + x];
        }
    };
}
