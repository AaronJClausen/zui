const zui = @import("zui");
const zui_draw = @import("zui_draw");

const Ui = zui.Context(.{ .limits = .{ .max_path_points = 8 }, .commands = .initOne(.path) });

export fn buildWithoutPathColumns() void {
    var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = undefined;
    builder.build(&.{}, &.{}, undefined, {}, .{});
}
