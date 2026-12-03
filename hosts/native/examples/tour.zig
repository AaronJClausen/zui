//! zui's tour on this host in TrueType fonts, drawn on Windows by the GPU
//! renderer through a Direct3D 12 swapchain composed over the window's
//! backdrop, and on Linux by the sokol renderer with OpenGL through EGL.
//!
//! ```sh
//! zig build tour                               # interactive window
//! zig build tour -- --screen incidents         # start on one screen
//! zig build tour -- --watch                    # open the watch above the status bar
//! zig build tour -- --visit-every-screen 30   # show every screen for 30 frames, then quit, failing if a frame was not clean
//! zig build tour -- --list-screens             # print the screens this host is offered, one a line
//! zig build tour -- --measure-idle             # report the CPU time used over 10 idle seconds
//! zig build tour -- --screenshot tour.bmp      # save the window after a few frames, then quit (Windows)
//! ```

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const zui_truetype = @import("zui_truetype");
const zui_tour = @import("zui_tour");
const window_renderer = @import("window_renderer.zig");
const capture = @import("capture.zig");

const Tour = zui_tour.App(.{ .Host = zui_host.Host, .Renderer = window_renderer.WindowRenderer, .Text = zui_truetype.Text, .renderer_name = window_renderer.name });

/// The window is always shown, as the sokol renderer draws only into a
/// window the compositor shows.
pub fn main(init: std.process.Init) !void {
    const options = try zui_tour.Options.parse(try init.minimal.args.toSlice(init.arena.allocator()));
    if (options.list_screens) return listOfferedScreens(init.io);
    try zui_tour.run(TourOnHost, init, .{ .title = "zui tour (zui_host, " ++ window_renderer.name ++ ")", .size = .{ 1440, 900 }, .title_bar = .custom });
}

/// `--list-screens`: the screens this target is offered, one a line, on
/// standard output.
fn listOfferedScreens(io: std.Io) !void {
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    const stdout = &stdout_writer.interface;
    for (Tour.kit.offered_screens) |screen| try stdout.print("{t}\n", .{screen});
    try stdout.flush();
}

/// Frames drawn before a screenshot, so it shows a settled layout.
const screenshot_after_frames = 5;

/// The tour, with the screenshot this host's window can give.
const TourOnHost = struct {
    pub const Host = Tour.Host;
    pub const Renderer = Tour.Renderer;
    pub const Text = Tour.Text;
    pub const profile = Tour.profile;

    tour: Tour,
    sources: *zui_tour.Sources,
    gpa: std.mem.Allocator,

    pub fn init(app: *TourOnHost, start: zui_app.Start(TourOnHost)) !void {
        app.sources = &app.tour.tour.sources;
        app.gpa = start.gpa;
        try app.tour.init(Tour.startOf(start));
    }

    pub fn deinit(app: *TourOnHost) void {
        app.tour.deinit();
    }

    pub fn runWasClean(app: *const TourOnHost) bool {
        return app.tour.runWasClean();
    }

    pub fn zuiRecord(app: *TourOnHost, record: *zui.RecordBuilder) void {
        app.tour.zuiRecord(record);
    }

    pub fn zuiDeclare(app: *TourOnHost, ui: *Tour.Ui) void {
        app.tour.zuiDeclare(ui);
    }

    pub fn zuiObserve(app: *TourOnHost, ui: *const Tour.Ui, frame: *const Tour.Ui.Frame) void {
        app.tour.zuiObserve(ui, frame);
    }

    pub fn zuiLoader(app: *TourOnHost, ui: *const Tour.Ui, io: std.Io) void {
        app.tour.zuiLoader(ui, io);
        const path = app.tour.options.screenshot_path orelse return;
        if (app.tour.frames != screenshot_after_frames) return;
        if (comptime builtin.os.tag == .windows) {
            capture.saveClientArea(app.gpa, io, app.tour.host.hwnd, path) catch |err| std.log.err("could not save {s}: {t}", .{ path, err });
        } else {
            std.log.err("could not save {s}: this host does not capture its window yet", .{path});
        }
        app.tour.closeHost();
    }
};
