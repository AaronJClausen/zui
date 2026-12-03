const zui = @import("zui");

const Ui = zui.Context(.{});

export fn entry(ui: *Ui) void {
    var edge = ui.beginPath(.{ .stroke = .{ .color = .black } });
    edge.lineTo(.{ 10, 10 });
    edge.end();
}
