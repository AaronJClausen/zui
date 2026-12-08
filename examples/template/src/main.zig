const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const ui_types = @import("ui.zig");
const work_types = @import("work.zig");
const App = @import("app.zig").App;

const Ui = ui_types.Ui;

pub fn main(init: std.process.Init) !void {
    try zui_app.run(Program, init, .{ .title = "zui template", .size = .{ 1100, 720 } });
}

const Program = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = ui_types.Renderer;
    pub const Text = ui_types.Text;

    app: App = undefined,
    sources: *work_types.Sources = undefined,
    io: std.Io = undefined,
    host: *Host = undefined,
    waker: zui.Waker = undefined,
    /// Set by `--frames <count>`, which closes the window after that many frames.
    frame_limit: ?u32 = null,
    frames_drawn: u32 = 0,

    pub fn init(program: *Program, start: zui_app.Start(Program)) !void {
        program.* = .{ .io = start.io, .host = start.host, .waker = start.waker };
        if (start.process) |process| program.frame_limit = try frameLimitFrom(process);
        try program.app.init(start.text);
        program.sources = &program.app.sources;
    }

    pub fn deinit(program: *Program) void {
        program.app.deinit(program.io);
    }

    pub fn zuiRecord(program: *Program, record: *zui.RecordBuilder) void {
        const change = program.app.environment_change orelse return;
        program.app.environment_change = null;
        record.append(.{ .environment = change });
    }

    pub fn zuiDeclare(program: *Program, ui: *Ui) void {
        program.app.declare(ui);
    }

    pub fn zuiLoader(program: *Program, _: *const Ui, io: std.Io) void {
        program.app.startWork(io, program.waker);
        if (program.app.environment_change != null) program.waker.wake();
        const limit = program.frame_limit orelse return;
        program.frames_drawn += 1;
        if (program.frames_drawn >= limit) program.host.close() else program.waker.wake();
    }
};

fn frameLimitFrom(process: std.process.Init) !?u32 {
    const arguments = try process.minimal.args.toSlice(process.arena.allocator());
    if (arguments.len == 1) return null;
    if (arguments.len == 3 and std.mem.eql(u8, arguments[1], "--frames")) return try std.fmt.parseInt(u32, arguments[2], 10);
    std.debug.print("expected no arguments, or --frames <count>\n", .{});
    return error.UnknownArgument;
}
