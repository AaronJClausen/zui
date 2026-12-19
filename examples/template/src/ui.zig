const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_truetype = @import("zui_truetype");
const zui_widgets = @import("zui_widgets");
const Sources = @import("work.zig").Sources;

/// The window's renderer, or the offscreen one in tests and `zig build look`.
pub const Renderer = @import("renderer").Renderer;
pub const Text = zui_truetype.Text;

pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{
    .Text = Text,
    .Sources = if (@typeInfo(Sources).@"struct".fields.len == 0) void else Sources,
    .features = .{ .semantics = true, .flex_wrap = true, .nested_corners = true },
}));
pub const Tokens = zui.design.Tokens(Ui, void);
pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
