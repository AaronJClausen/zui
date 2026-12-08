const zui = @import("zui");

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });

export fn forward(ui: *Ui) void {
    _ = ui.streamInput(.of("minimap"));
}
