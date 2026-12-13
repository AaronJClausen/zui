const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_truetype = @import("zui_truetype");
const zui_widgets = @import("zui_widgets");
const personalities = @import("personalities.zig");

/// Chosen by `build.zig`: the window's in the app, offscreen in tests and `zig build look`.
pub const Renderer = @import("renderer").Renderer;
pub const Text = zui_truetype.Text;

pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Text, .features = .{ .semantics = true } }));
pub const Tokens = zui.design.Tokens(Ui, void);
pub const Widgets = zui_widgets.Widgets(Ui, personalities.Skin(Ui));
