const zui = @import("zui");

const Ui = zui.Context(.{ .limits = .{ .max_path_points = 64 } });

export fn entry(ui: *Ui) void {
    ui.path(&.{ .{ 0, 0 }, .{ 10, 10 } }, .{ .stroke = .{ .color = .black, .colors = &.{ .black, .white } } });
}
