const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_fonts = @import("zui_fonts");
const zui_icons = @import("zui_icons");
const Text = @import("ui.zig").Text;

/// The app's look, as seeds every color, size and space is resolved from.
/// Change it here, never in a screen.
const base: zui.design.Design = design: {
    var app_design = zui_design.default;
    app_design.name = "the app's design";
    app_design.seeds.accent = .{ .lightness = 0.55, .chroma = 0.12, .hue = 195 };
    app_design.icons = zui_icons.tabler;
    break :design app_design;
};

pub fn load(text: *Text) !zui.design.Design {
    var app_design = base;
    app_design.type.fonts = .{
        .regular = try text.addFont(zui_fonts.atkinson_hyperlegible_regular),
        .strong = try text.addFont(zui_fonts.atkinson_hyperlegible_bold),
        .monospace = try text.addFont(zui_fonts.liberation_mono_regular),
        .icons = try text.addFont(zui_fonts.tabler_icons),
    };
    return app_design;
}
