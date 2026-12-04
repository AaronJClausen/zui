const zui = @import("zui");
const zui_curves = @import("zui_curves");

const Ui = zui.Context(.{ .limits = .{ .max_path_points = 64 } });

export fn entry(builder: *Ui.PathBuilder) void {
    zui_curves.nurbs(builder, 4, .{ .points = &.{}, .weights = &.{}, .knots = &.{} });
}
