const zui = @import("zui");

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });

export fn declare(ui: *Ui) void {
    ui.stream(.{ .handle = .{ .id = @enumFromInt(1), .layer = .none } }, .{});
}
