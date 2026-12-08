const zui = @import("zui");

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 }, .stream_paths = .initMany(&.{ .texture_across_processes, .pixels_copied }) });

comptime {
    _ = Ui.RenderCommand;
}
