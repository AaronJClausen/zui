//! Re-exports `zui.motion`.
//!
//! ```zig
//! const opacity = zui_motion.tween(ui, .of("toast"), f32, if (app.importing) 1 else 0, .{ .duration = 0.25 });
//! const background = zui_motion.tween(ui, .of("save"), zui.Color, if (ui.hovered(.of("save"))) hover_color else rest_color, .{});
//! const drawer_x = zui_motion.spring(ui, .of("drawer"), f32, if (app.drawer_open) 0 else -280, .{});
//! ```

const zui = @import("zui");

pub const Easing = zui.motion.Easing;
pub const TweenOptions = zui.motion.TweenOptions;
pub const SpringOptions = zui.motion.SpringOptions;
pub const tween = zui.motion.tween;
pub const spring = zui.motion.spring;

test {
    _ = @import("tests.zig");
}
