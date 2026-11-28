//! zui's appearance review in the browser: on `zui_web.Host`, in a
//! dedicated worker that draws through `zui_webgl.Renderer` on the canvas
//! its page transferred, in TrueType fonts. The worker calls `zuiWebRun`
//! once. A page keeps no files, so its verdicts last while it is open.
//!
//! ```sh
//! zig build review   # writes the page to zig-out/review; serve it cross-origin isolated
//! ```

const zui_app = @import("zui_app");
const zui_web = @import("zui_web");
const zui_webgl = @import("zui_webgl");
const zui_truetype = @import("zui_truetype");
const zui_review = @import("zui_review");

const Review = zui_review.App(.{ .Host = zui_web.Host, .Renderer = zui_webgl.Renderer, .Text = zui_truetype.Text, .renderer_name = "WebGL 2" });

pub const std_options = zui_web.worker.std_options;
pub const os = zui_web.worker.os;

export fn zuiWebRun() void {
    const setup = zui_web.worker.setup(.{ .task_threads = 1 }) catch |err| return zui_web.worker.fail(err);
    zui_app.runWith(Review, setup, .{ .title = "zui review" }) catch |err| zui_web.worker.fail(err);
}
