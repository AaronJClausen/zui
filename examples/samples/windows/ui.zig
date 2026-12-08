const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_async = @import("zui_async");
const zui_design = @import("zui_design");
const zui_fonts = @import("zui_fonts");
const zui_icons = @import("zui_icons");
const zui_truetype = @import("zui_truetype");
const zui_widgets = @import("zui_widgets");

pub const Renderer = @import("renderer").Renderer;
pub const Text = zui_truetype.Text;

/// The color being mixed; the numbers are what both windows show.
pub const Tint = struct {
    red: u8 = 0x2f,
    green: u8 = 0x6f,
    blue: u8 = 0xb3,
};

/// Each window has its own, since a source has one reader.
pub const Sources = struct { tint: zui_async.Latest(Tint) = .{} };

pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Text, .Sources = Sources, .features = .{ .semantics = true } }));
pub const Tokens = zui.design.Tokens(Ui, void);
pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));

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
