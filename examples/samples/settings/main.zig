const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const Frames = @import("support").Frames;
const App = @import("app.zig").App;
const ui_types = @import("ui.zig");

pub fn main(init: std.process.Init) !void {
    try zui_app.run(Program, init, .{ .title = "zui settings", .size = .{ 480, 720 } });
}

const Program = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = ui_types.Renderer;
    pub const Text = ui_types.Text;

    app: App = undefined,
    host: *Host = undefined,
    waker: zui.Waker = undefined,
    frames: Frames = .{},

    pub fn init(program: *Program, start: zui_app.Start(Program)) !void {
        const arguments = try start.process.?.minimal.args.toSlice(start.process.?.arena.allocator());
        program.* = .{ .host = start.host, .waker = start.waker, .frames = try .from(arguments) };
        try program.app.init(start.text, start.io, .cwd(), fileFrom(arguments) orelse "settings.zon");
    }

    pub fn zuiDeclare(program: *Program, ui: *ui_types.Ui) void {
        program.app.declare(ui);
    }

    pub fn zuiLoader(program: *Program, _: *const ui_types.Ui, io: std.Io) void {
        program.app.afterFrame(io);
        if (program.frames.counted(program.waker) == .stop) program.host.close();
    }
};

/// The settings file `--file <path>` names.
fn fileFrom(arguments: []const [:0]const u8) ?[]const u8 {
    for (arguments[1..], 1..) |argument, index| {
        if (std.mem.eql(u8, argument, "--file") and index + 1 < arguments.len) return arguments[index + 1];
    }
    return null;
}
