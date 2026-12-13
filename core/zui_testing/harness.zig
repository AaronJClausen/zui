const std = @import("std");
const zui = @import("zui");
const renderer_viewport = @import("renderer_conformance.zig").renderer_viewport;

/// The order a read-back stores rows in: OpenGL's `glReadPixels` gives the bottom row first.
pub const RowOrder = enum { top_down, bottom_up };

/// A renderer-suite frame read back from its target, one RGBA texel per
/// pixel, which answers a harness's `pixel` or `extendedPixel`.
///
/// ```zig
/// read_back: zui_testing.ReadBack(.sdr) = .{ .rows = .bottom_up },
///
/// pub fn endDraw(self: *WindowHarness) void {
///     glReadPixels(0, 0, width, height, gl_rgba, gl_unsigned_byte, self.read_back.bytes().ptr);
/// }
///
/// pub fn pixel(self: *WindowHarness, x: u32, y: u32) zui.Color {
///     return self.read_back.pixel(x, y);
/// }
/// ```
pub fn ReadBack(comptime format: zui.OutputFormat) type {
    return struct {
        const Self = @This();

        pub const Channel = switch (format) {
            .sdr => u8,
            .scrgb_fp16 => f32,
        };
        pub const Pixel = switch (format) {
            .sdr => zui.Color,
            .scrgb_fp16 => zui.ExtendedColor,
        };
        pub const width = renderer_viewport[0];
        pub const height = renderer_viewport[1];

        rows: RowOrder,
        texels: [width * height][4]Channel = undefined,

        /// Where the graphics API writes the frame, in the order `rows` says.
        pub fn bytes(self: *Self) []u8 {
            return std.mem.sliceAsBytes(&self.texels);
        }

        /// Counts from the top left, whatever `rows` says.
        pub fn pixel(self: *const Self, x: u32, y: u32) Pixel {
            const row = switch (self.rows) {
                .top_down => y,
                .bottom_up => height - 1 - y,
            };
            const rgba = self.texels[row * width + x];
            return switch (format) {
                .sdr => .{ .r = rgba[0], .g = rgba[1], .b = rgba[2], .a = rgba[3] },
                .scrgb_fp16 => .linear(rgba[0], rgba[1], rgba[2], rgba[3]),
            };
        }
    };
}

/// A record a host's own tests poll into.
///
/// ```zig
/// var polled: zui_testing.PolledRecord = .{};
/// polled.init();
/// _ = polled.poll(&window_host);
/// try std.testing.expectEqual(zui.Key.h, polled.find(.key_down).?.key);
/// ```
pub const PolledRecord = struct {
    events: [64]zui.Event = undefined,
    text: [8192]u8 = undefined,
    builder: zui.RecordBuilder = undefined,

    /// Call once the record is where it stays: the builder points into it.
    pub fn init(self: *PolledRecord) void {
        self.builder = .init(&self.events, &self.text);
    }

    pub fn poll(self: *PolledRecord, host: anytype) bool {
        return self.pollWindow(host, .main);
    }

    pub fn pollWindow(self: *PolledRecord, host: anytype, window: zui.WindowId) bool {
        return host.zuiPoll(window, &self.builder);
    }

    pub fn find(self: *const PolledRecord, comptime tag: std.meta.Tag(zui.Event)) ?@FieldType(zui.Event, @tagName(tag)) {
        for (self.builder.events()) |event| if (event == tag) return @field(event, @tagName(tag));
        return null;
    }

    /// The text of every `text` event, joined in order into `buffer`.
    pub fn typedText(self: *const PolledRecord, buffer: []u8) []const u8 {
        var len: usize = 0;
        for (self.builder.events()) |event| if (event == .text) {
            @memcpy(buffer[len..][0..event.text.len], event.text);
            len += event.text.len;
        };
        return buffer[0..len];
    }

    /// The environment as every `environment` event reported it, applied in order.
    pub fn reportedEnvironment(self: *const PolledRecord) zui.Environment {
        var environment: zui.Environment = .{};
        for (self.builder.events()) |event| if (event == .environment) environment.apply(event.environment);
        return environment;
    }

    /// The first `system_material` report, or null when none was made.
    pub fn systemMaterialOf(self: *const PolledRecord) ?bool {
        for (self.builder.events()) |event| if (event == .environment and event.environment == .system_material) return event.environment.system_material;
        return null;
    }
};

/// How long `host.zuiWait(next)` held, by the host's own clock.
pub fn secondsWaitedFor(host: anytype, next: zui.NextFrame) f64 {
    const started = host.now();
    host.zuiWait(next);
    return host.now().secondsSince(started);
}

/// The instant `nanoseconds` before the host's now.
pub fn instantBefore(host: anytype, nanoseconds: u64) zui.Instant {
    return .fromNanoseconds(host.now().nanoseconds - nanoseconds);
}

/// The height of `titleBarRegions`' title bar, in layout units.
pub const title_bar_height = 20;

/// The six regions of a custom title bar for a window of this size, in layout units.
pub fn titleBarRegions(width: f32, height: f32) [6]zui.ChromeRegion {
    return .{
        .{ .id = 1, .bounds = .{ .width = width, .height = title_bar_height }, .kind = .title_bar },
        .{ .id = 2, .bounds = .{ .x = 20, .y = 2, .width = 40, .height = 16 }, .kind = .client },
        .{ .id = 3, .bounds = .{ .x = width - 69, .width = 23, .height = title_bar_height }, .kind = .minimize_button },
        .{ .id = 4, .bounds = .{ .x = width - 46, .width = 23, .height = title_bar_height }, .kind = .maximize_button },
        .{ .id = 5, .bounds = .{ .x = width - 23, .width = 23, .height = title_bar_height }, .kind = .close_button },
        .{ .id = 6, .bounds = .{ .x = width - 8, .y = height - 8, .width = 8, .height = 8 }, .kind = .resize_bottom_right },
    };
}
