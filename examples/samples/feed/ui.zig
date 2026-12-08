const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_fonts = @import("zui_fonts");
const zui_design = @import("zui_design");
const zui_icons = @import("zui_icons");
const zui_truetype = @import("zui_truetype");
const zui_widgets = @import("zui_widgets");
const Sources = @import("producer.zig").Sources;

/// The window's renderer in the app, and the offscreen one in the tests and
/// `zig build look`; `build.zig` chooses.
pub const Renderer = @import("renderer").Renderer;
pub const Text = zui_truetype.Text;

pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Text, .Sources = Sources, .features = .{ .semantics = true } }));
pub const Tokens = zui.design.Tokens(Ui, void);
pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));

/// zui's default design, set in the bundled fonts.
pub fn design(text: *Text) !zui.design.Design {
    var app_design = zui_design.default;
    app_design.icons = zui_icons.tabler;
    app_design.type.fonts = .{
        .regular = try text.addFont(zui_fonts.atkinson_hyperlegible_regular),
        .strong = try text.addFont(zui_fonts.atkinson_hyperlegible_bold),
        .monospace = try text.addFont(zui_fonts.liberation_mono_regular),
        .icons = try text.addFont(zui_fonts.tabler_icons),
    };
    return app_design;
}
