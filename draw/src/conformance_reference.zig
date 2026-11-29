const std = @import("std");
const zui = @import("zui");
const reference = @import("reference.zig");
const CpuRenderer = @import("cpu_renderer.zig").CpuRenderer;

/// The CPU reference as zui's renderer suite takes it from a harness: it
/// draws each frame the backend drew into targets of its own and says what
/// drew each pixel, so the suite compares the backend's pixels with its
/// own within the tolerance of each kind. Its frames' images are
/// `reference.Image`s. It keeps pointers into itself, so it is
/// initialized where it stays.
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
pub const ConformanceReference = struct {
    drawn: CpuRenderer,
    kinds: []reference.PixelKinds,
    size: [2]u32 = .{ 0, 0 },

    /// Reserves targets of both formats and a kind for each pixel, of
    /// `target_size_limit`. `text` is what the backend's frames are
    /// measured and drawn with, as `CpuRenderer.init` takes it.
    pub fn init(self: *ConformanceReference, gpa: std.mem.Allocator, text: anytype, target_size_limit: [2]u32) error{OutOfMemory}!void {
        const kinds = try gpa.alloc(reference.PixelKinds, @as(usize, target_size_limit[0]) * target_size_limit[1]);
        errdefer gpa.free(kinds);
        self.* = .{
            .drawn = try .init(gpa, text, .{ .target_size_limit = target_size_limit, .output_formats = .initFull() }),
            .kinds = kinds,
        };
    }

    pub fn deinit(self: *ConformanceReference, gpa: std.mem.Allocator) void {
        self.drawn.deinit(gpa);
        gpa.free(self.kinds);
    }

    /// Draws `frame`, a `*const Ui.Frame`, into a target of `size` and
    /// `format`, cleared to `drawn.clear_color`, and marks what drew each
    /// pixel.
    pub fn draw(self: *ConformanceReference, frame: anytype, size: [2]u32, format: zui.OutputFormat) !void {
        try self.drawn.submitMarkingKinds(.{ .offscreen = .{ .size = size, .format = format } }, frame, self.kinds);
        try self.drawn.diagnostics.check();
        self.size = size;
    }

    pub fn pixel(self: *ConformanceReference, x: u32, y: u32) zui.Color {
        return self.drawn.pixel(x, y);
    }

    pub fn extendedPixel(self: *ConformanceReference, x: u32, y: u32) zui.ExtendedColor {
        return self.drawn.extendedPixel(x, y);
    }

    /// Every kind that drew the pixel at `x`, `y` of the last frame, and
    /// the last of them.
    pub fn kindsAt(self: *const ConformanceReference, x: u32, y: u32) reference.PixelKinds {
        return self.kinds[@as(usize, y) * self.size[0] + x];
    }
};
