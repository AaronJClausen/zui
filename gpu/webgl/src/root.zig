//! zui's GPU backend on WebGL 2, for WebAssembly in a page, through an
//! executor in JavaScript.
//!
//! ```zig
//! const zui_gpu_webgl = @import("zui_gpu_webgl");
//! var gpu: zui_gpu.Gpu(.{zui_gpu_webgl.WebGl2}) = .{};
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! defer gpu.stop();
//! ```
//!
//! The page instantiates the module with the executor's imports:
//!
//! ```js
//! import { webgl2Imports } from "./webgl2_backend.mjs";
//! const { instance } = await WebAssembly.instantiate(bytes, webgl2Imports(() => instance.exports.memory));
//! ```

pub const WebGl2 = @import("web_gl2.zig").WebGl2;
/// The records, statuses and WebGL names the backend and its executor
/// share, from which the executor's layout module is written.
pub const records = @import("records.zig");

test {
    _ = @import("message.zig");
    _ = @import("tests.zig");
}
