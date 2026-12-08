const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const Frames = @import("support").Frames;
const App = @import("app.zig").App;
const ui_types = @import("ui.zig");

pub fn main(init: std.process.Init) !void {
    try zui_app.run(Program, init, .{ .title = "zui windows", .size = .{ 360, 480 } });
}

const Program = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = ui_types.Renderer;
    pub const Text = ui_types.Text;

    app: App = undefined,
    windows: zui_app.Windows(Program) = undefined,
    host: *Host = undefined,
    waker: zui.Waker = undefined,
    frames: Frames = .{},

    pub fn init(program: *Program, start: zui_app.Start(Program)) !void {
        const arguments = try start.process.?.minimal.args.toSlice(start.process.?.arena.allocator());
        program.* = .{ .windows = start.windows, .host = start.host, .waker = start.waker, .frames = try .from(arguments) };
        try program.app.init(start.text);
        program.app.windowOpened(.main);
    }

    pub fn zuiSources(program: *Program, window: zui.WindowId) *ui_types.Sources {
        return program.app.sourcesOf(window);
    }

    pub fn zuiDeclare(program: *Program, ui: *ui_types.Ui, window: zui.WindowId) void {
        if (program.frames.limit != null) ui.requestFrame();
        program.app.declare(ui, window);
    }

    pub fn zuiLoader(program: *Program, _: *const ui_types.Ui, window: zui.WindowId, _: std.Io) void {
        if (window != .main) return;
        const app = &program.app;
        if (app.wants_inspector and app.inspector() == null) {
            const opened = program.windows.open(.{ .title = App.inspector_window_title, .size = .{ 360, 480 } }) catch {
                app.wants_inspector = false;
                return;
            };
            app.windowOpened(opened);
            app.publish_needed = true;
        } else if (!app.wants_inspector) {
            if (app.inspector()) |inspector| program.windows.close(inspector);
        }
        app.publishChanges(program.waker);
        if (program.frames.counted(program.waker) == .stop) program.host.close();
    }

    pub fn zuiWindowClosed(program: *Program, window: zui.WindowId) void {
        program.app.windowClosed(window);
        program.app.publishChanges(program.waker);
        if (window == .main) if (program.app.inspector()) |inspector| program.windows.close(inspector);
    }
};
