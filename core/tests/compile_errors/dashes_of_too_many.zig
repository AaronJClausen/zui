const zui = @import("zui");

const Ui = zui.Context(.{ .limits = .{ .max_path_points = 64 } });

export fn entry(ui: *Ui) void {
    ui.path(&.{ .{ 0, 0 }, .{ 10, 10 } }, .{ .stroke = .{ .color = .black, .dashes = .of(&.{ 1, 2, 3, 4, 5, 6, 7, 8, 9 }) } });
}
