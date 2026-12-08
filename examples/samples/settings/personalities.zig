const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_fonts = @import("zui_fonts");
const zui_icons = @import("zui_icons");
const zui_widgets = @import("zui_widgets");

pub const Personality = enum { quiet_instrument, crisp_technical };

/// Tight and outlined, with almost no color until something is selected.
const quiet_instrument: zui.design.Design = design: {
    var fragment = zui_design.default;
    fragment.name = "quiet instrument";
    fragment.seeds.accent = .{ .lightness = 0.55, .chroma = 0.12, .hue = 250 };
    fragment.seeds.neutral = .{ .lightness = 0.5, .chroma = 0.004, .hue = 250 };
    fragment.type = .{ .ratio = 1.15, .body_size = 14, .x_height = 5.6 };
    fragment.factors = .{ .spacing = .compact, .corner_shape = .round, .corner_radius = .sharp };
    fragment.shapes = .init(.{ .control = .sharp, .container = .smooth, .popup = .smooth, .chip = .smooth, .image = .sharp, .indicator = .bubble });
    fragment.icons = zui_icons.tabler;
    break :design fragment;
};

/// Chamfered corners and numbers in mono, with a vivid accent saved for focus and selection.
const crisp_technical: zui.design.Design = design: {
    var fragment = zui_design.default;
    fragment.name = "crisp technical";
    fragment.seeds.accent = .{ .lightness = 0.55, .chroma = 0.15, .hue = 160 };
    fragment.seeds.neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 220 };
    fragment.type = .{ .ratio = 1.25, .body_size = 15, .x_height = 6 };
    fragment.factors = .{ .spacing = .comfortable, .corner_shape = .chamfer, .corner_radius = .sharp };
    fragment.shapes = .init(.{ .control = .sharp, .container = .sharp, .popup = .sharp, .chip = .sharp, .image = .square, .indicator = .square });
    fragment.icons = zui_icons.tabler;
    break :design fragment;
};

/// Each personality's design, indexed by `@intFromEnum`, set in the bundled fonts.
pub fn designs(text: anytype) ![2]zui.design.Design {
    var all = [_]zui.design.Design{ quiet_instrument, crisp_technical };
    for (&all) |*personality| {
        personality.type.fonts = .{
            .regular = try text.addFont(zui_fonts.atkinson_hyperlegible_regular),
            .strong = try text.addFont(zui_fonts.atkinson_hyperlegible_bold),
            .monospace = try text.addFont(zui_fonts.liberation_mono_regular),
            .icons = try text.addFont(zui_fonts.tabler_icons),
        };
    }
    return all;
}

/// zui's skin, with what each personality draws differently: the outlines of
/// cards, secondary buttons and inputs, and the type of labels.
pub fn Skin(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const Base = zui_widgets.DesignSkin(Ui);

        tokens: *const zui.design.Tokens(Ui, void),
        personality: Personality,

        pub fn zuiIcon(skin: *const Self, name: zui.design.Icon) ?zui.design.IconGlyph {
            return skin.tokens.icon(name);
        }

        pub fn zuiStyle(skin: *const Self, part: zui_widgets.Part, state: zui.WidgetState, environment: *const zui.Environment) zui_widgets.Style(Ui) {
            const base: Base = .{ .tokens = skin.tokens };
            const style = base.zuiStyle(part, state, environment);
            return switch (skin.personality) {
                .quiet_instrument => skin.quietInstrument(style, part, state),
                .crisp_technical => skin.crispTechnical(style, part, state),
            };
        }

        fn quietInstrument(skin: *const Self, base: zui_widgets.Style(Ui), part: zui_widgets.Part, state: zui.WidgetState) zui_widgets.Style(Ui) {
            var style = base;
            switch (part) {
                .card => {
                    style.shadow = null;
                    style.border = skin.outline(.outline_muted, state, .all(skin.tokens.outline_width));
                },
                .button_secondary, .text_field, .dropdown => {
                    style.background = skin.color(.surface, state);
                    style.border = skin.outline(.outline, state, .all(skin.tokens.state_outline_width));
                },
                else => {},
            }
            return style;
        }

        fn crispTechnical(skin: *const Self, base: zui_widgets.Style(Ui), part: zui_widgets.Part, state: zui.WidgetState) zui_widgets.Style(Ui) {
            var style = base;
            switch (part) {
                .card => {
                    style.background = skin.color(.surface_sunken, state);
                    style.border = skin.outline(.outline_muted, state, .all(skin.tokens.outline_width));
                },
                .button_secondary => {
                    style.background = null;
                    style.border = skin.outline(.outline, state, .all(skin.tokens.state_outline_width));
                },
                .text_field, .dropdown => {
                    style.background = skin.color(.surface_sunken, state);
                    style.border = skin.outline(.outline, state, .{ .bottom = skin.tokens.state_outline_width });
                },
                .label_label, .label_label_strong, .property_label => {
                    style.text.font = skin.tokens.text_styles.get(.code).font;
                    style.text.letter_spacing = 0.06 * style.text.size;
                },
                else => {},
            }
            return style;
        }

        fn color(skin: *const Self, role: zui.design.ColorRole, state: zui.WidgetState) Ui.Color {
            return skin.tokens.colors.get(state).get(role);
        }

        fn outline(skin: *const Self, role: zui.design.ColorRole, state: zui.WidgetState, widths: zui.Edges) Ui.Border {
            return .{ .color = skin.color(role, state), .widths = widths };
        }
    };
}
