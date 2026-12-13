const std = @import("std");
const zui_test_card = @import("zui_test_card");
const zui_truetype = @import("zui_truetype");
const page_session = @import("page_session.zig");

pub const Scene = zui_test_card.Scene;

pub const TestCardSession = page_session.PageSession(struct {
    pub const thread_count = 1;

    pub fn On(comptime Host: type, comptime Renderer: type) type {
        return zui_test_card.App(.{ .Host = Host, .Renderer = Renderer, .Text = zui_truetype.Text, .renderer_name = "the browser", .host_name = "a page" });
    }

    /// The card draws its scenes in turn only while its frames are limited.
    pub fn prepare(app: anytype) void {
        app.options.frame_limit = std.math.maxInt(u64);
    }
});

pub fn newestScene(session: *const TestCardSession) Scene {
    const app = &session.session.app;
    return app.options.sceneOf(app.frames_drawn -| 1);
}
