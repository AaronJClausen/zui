const zui = @import("zui");

const Ui = zui.Context(.{});

export fn entry(ui: *Ui) void {
    ui.path(&.{ .{ 0, 0 }, .{ 10, 10 } }, .{ .stroke = .{ .color = .black } });
}
