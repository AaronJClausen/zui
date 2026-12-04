const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_widgets = @import("zui_widgets");
const zui_testing = @import("zui_testing");
const zui_appearance = @import("zui_appearance");

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Text = zui_testing.FixedMetricsText(u16) });
var state: zui_appearance.State(zui.design.Tokens(Ui, void)) = .{ .designs = &.{zui_design.default} };

export fn declarePanel(ui: *Ui) bool {
    const appearance = zui_appearance.of(zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)){ .skin = .{ .tokens = &state.tokens } });
    return appearance.panel(ui, .of("look"), &.{ .spacing, .theme, .spacing }, &state);
}
