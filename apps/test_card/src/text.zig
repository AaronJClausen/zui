const zui_app = @import("zui_app");
const zui_glyphs = @import("zui_glyphs");
const zui_fonts = @import("zui_fonts");

/// Added to the font system once, in this order.
pub const Typeface = enum {
    regular,
    bold,
    mono,
    tabler_icons,

    pub fn bytes(typeface: Typeface) []const u8 {
        return switch (typeface) {
            .regular => zui_fonts.atkinson_hyperlegible_regular,
            .bold => zui_fonts.atkinson_hyperlegible_bold,
            .mono => zui_fonts.liberation_mono_regular,
            .tabler_icons => zui_fonts.tabler_icons,
        };
    }
};

/// `FontSystem`, such as `zui_truetype.Text`, given every `Typeface` and laid
/// out for the placement `Renderer` draws.
pub fn Text(comptime FontSystem: type, comptime Renderer: type) type {
    return zui_app.Text(FontSystem, Renderer, Typeface, zui_glyphs, "zui_test_card", "the test card's");
}
