const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const Frames = @import("support").Frames;
const App = @import("app.zig").App;
const ui_types = @import("ui.zig");
const Sources = @import("producer.zig").Sources;

pub fn main(init: std.process.Init) !void {
    try zui_app.run(Program, init, .{ .title = "zui feed", .size = .{ 520, 640 } });
}

const Program = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = ui_types.Renderer;
    pub const Text = ui_types.Text;

    app: App = undefined,
    sources: *Sources = undefined,
    io: std.Io = undefined,
    host: *Host = undefined,
    waker: zui.Waker = undefined,
    frames: Frames = .{},

    pub fn init(program: *Program, start: zui_app.Start(Program)) !void {
        const arguments = try start.process.?.minimal.args.toSlice(start.process.?.arena.allocator());
        program.* = .{ .io = start.io, .host = start.host, .waker = start.waker, .frames = try .from(arguments) };
        try program.app.init(start.text);
        program.sources = &program.app.sources;
    }

    pub fn deinit(program: *Program) void {
        program.app.deinit(program.io);
    }

    pub fn zuiDeclare(program: *Program, ui: *ui_types.Ui) void {
        program.app.declare(ui);
    }

    pub fn zuiLoader(program: *Program, _: *const ui_types.Ui, io: std.Io) void {
        program.app.startWork(io, program.waker);
        if (program.frames.counted(program.waker) == .stop) program.host.close();
    }
};
