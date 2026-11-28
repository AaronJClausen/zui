const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const zui_widgets_views = @import("zui_widgets_views");

const Text = struct {
    pub fn zuiMeasure(_: *Text, _: []const u8, _: zui.MeasureKey(u16)) [2]f32 {
        return .{ 0, 0 };
    }
};

const Ui = zui.Context(.{ .Text = Text });
var tokens: zui.design.Tokens(Ui, void) = .{};
const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &tokens } };

var series = [_]zui_widgets_views.Series{.{ .name = "a", .values = &.{1} }};

export fn entry(ui: *Ui, count: usize) void {
    const shown: []const zui_widgets_views.Series = series[0..count];
    _ = zui_widgets_views.of(widgets).chart(ui, .of("chart"), shown, .{});
}
