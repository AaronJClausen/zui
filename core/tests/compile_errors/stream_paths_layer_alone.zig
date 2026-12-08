const zui = @import("zui");

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 }, .stream_paths = .initOne(.layer) });

comptime {
    _ = Ui.RenderCommand;
}
