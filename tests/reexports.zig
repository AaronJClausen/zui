//! A consumer's module importing `zui`, the default font system, the apps,
//! the drawing stage and the GPU contract from the aggregator: the tour,
//! the test card, the review and the profile viewer run on a host and
//! renderer declared with this `zui`, the tour also measuring with
//! `zui_truetype.Text`, `zui_draw` builds their commands, and `zui_gpu`
//! checks its recording backend with it, which compiles only while each is
//! built on it.

const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_tour = @import("zui_tour");
const zui_test_card = @import("zui_test_card");
const zui_review = @import("zui_review");
const zui_profile_viewer = @import("zui_profile_viewer");
const zui_draw = @import("zui_draw");
const zui_gpu = @import("zui_gpu");
const zui_truetype = @import("zui_truetype");

const OffscreenHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn init(_: *OffscreenHost, _: std.Io, _: zui.WindowOptions) !void {}
    pub fn deinit(_: *OffscreenHost) void {}
    pub fn zuiPoll(_: *OffscreenHost, _: zui.WindowId, _: *zui.RecordBuilder) bool {
        return false;
    }
    pub fn zuiWaker(self: *OffscreenHost) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }
    pub fn zuiWait(_: *OffscreenHost, _: zui.NextFrame) void {}
    pub fn zuiSurface(_: *OffscreenHost, _: zui.WindowId) zui.Surface {
        return .{ .offscreen = .{ .size = .{ 1, 1 } } };
    }
    pub fn zuiApply(_: *OffscreenHost, _: zui.WindowId, _: zui.HostRequests) void {}
    fn wake(_: *anyopaque) void {}
};

const OffscreenRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *OffscreenRenderer, _: zui.Surface, _: anytype) !void {}
};

/// Every glyph half as wide as it is tall, in one font.
const HalfWidthFonts = struct {
    pub fn addFont(_: *HalfWidthFonts, _: []const u8) error{}!u16 {
        return 0;
    }

    pub fn zuiMeasure(_: *HalfWidthFonts, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(run.len)) * key.size / 2, key.size };
    }

    pub fn zuiFingerprint(_: *const HalfWidthFonts) u64 {
        return 0;
    }
};

comptime {
    const Tour = zui_tour.App(.{ .Host = OffscreenHost, .Renderer = OffscreenRenderer, .Text = HalfWidthFonts, .renderer_name = "an offscreen renderer" });
    _ = zui_app.Session(Tour);
    const TourInTrueType = zui_tour.App(.{ .Host = OffscreenHost, .Renderer = OffscreenRenderer, .Text = zui_truetype.Text, .renderer_name = "an offscreen renderer" });
    _ = zui_app.Session(TourInTrueType);
    const TestCard = zui_test_card.App(.{ .Host = OffscreenHost, .Renderer = OffscreenRenderer, .Text = HalfWidthFonts, .renderer_name = "an offscreen renderer" });
    _ = zui_app.Session(TestCard);
    const Review = zui_review.App(.{ .Host = OffscreenHost, .Renderer = OffscreenRenderer, .Text = HalfWidthFonts, .renderer_name = "an offscreen renderer" });
    _ = zui_app.Session(Review);
    const ProfileViewer = zui_profile_viewer.App(.{ .Host = OffscreenHost, .Renderer = OffscreenRenderer, .Text = HalfWidthFonts, .renderer_name = "an offscreen renderer" });
    _ = zui_app.Session(ProfileViewer);
    _ = zui_draw.SceneBuilder(zui.Context(zui_app.contextConfig(OffscreenRenderer, .{ .Text = HalfWidthFonts })).RenderCommand);
    zui.checkGpu(zui_gpu.Recording(.{}), zui_gpu);
    _ = zui_gpu.Gpu(.{zui_gpu.Recording(.{})});
}
