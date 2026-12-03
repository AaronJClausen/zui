//! zui's profile viewer on this host, drawn by the GPU renderer in
//! TrueType fonts, on a trace `zui_profile` wrote and the `report.json`
//! `zui-profile report` wrote beside it. `zui-profile view <trace>` writes
//! the report and starts this program.
//!
//! ```sh
//! zig build profile-viewer -- zui-profile.trace                          # the trace and report.json beside it
//! zig build profile-viewer -- run.trace out/report.json --screen timeline
//! zig build profile-viewer -- run.trace --visit-every-screen 30         # show every screen for 30 frames, then quit, failing if a frame was not clean
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const zui_truetype = @import("zui_truetype");
const zui_profile_viewer = @import("zui_profile_viewer");
const window_renderer = @import("window_renderer.zig");

const Viewer = zui_profile_viewer.App(.{ .Host = zui_host.Host, .Renderer = window_renderer.WindowRenderer, .Text = zui_truetype.Text, .renderer_name = window_renderer.name });

/// The largest trace read: a run of hours at the default capacities.
const most_trace_bytes = 8 << 30;
/// The largest `report.json` read.
const most_report_bytes = 64 << 20;

pub fn main(init: std.process.Init) !void {
    const session = try init.gpa.create(zui_app.Session(ViewerOnHost));
    defer init.gpa.destroy(session);
    try session.start(.{ .gpa = init.gpa, .io = init.io, .process = init }, .{ .title = "zui profile viewer (zui_host, " ++ window_renderer.name ++ ")", .size = zui_profile_viewer.window_size });
    {
        errdefer session.stop();
        while (try session.step()) |next| session.wait(next);
    }
    session.stop();
    if (!session.app.runWasClean()) return error.ViewerRunNotClean;
}

/// The viewer, on the trace and report the arguments name, read here and
/// freed once the viewer has read them.
const ViewerOnHost = struct {
    pub const Host = Viewer.Host;
    pub const Renderer = Viewer.Renderer;
    pub const Text = Viewer.Text;

    viewer: Viewer,
    viewer_gpa: CountingAllocator,
    allocations_at_open: usize,

    pub fn init(app: *ViewerOnHost, start: zui_app.Start(ViewerOnHost)) !void {
        app.viewer_gpa = .{ .inner = start.gpa };
        var viewer_start = Viewer.startOf(start);
        viewer_start.gpa = app.viewer_gpa.allocator();
        const process = start.process orelse return error.NoArguments;
        const arena = process.arena.allocator();
        const arguments = try process.minimal.args.toSlice(arena);
        const plain = try arena.alloc([]const u8, arguments.len);
        for (plain, arguments) |*argument, terminated| argument.* = terminated;
        const options = zui_profile_viewer.Options.parse(plain) catch |err| {
            std.log.err("{t}; the viewer takes {s}", .{ err, zui_profile_viewer.Options.usage });
            return err;
        };
        const trace_path = options.trace_path orelse {
            std.log.err("the viewer takes {s}", .{zui_profile_viewer.Options.usage});
            return error.NoTrace;
        };
        const report_path = options.report_path orelse try std.fs.path.join(arena, &.{ std.fs.path.dirname(trace_path) orelse ".", "report.json" });
        const cwd = std.Io.Dir.cwd();
        const trace = cwd.readFileAlloc(start.io, trace_path, start.gpa, .limited(most_trace_bytes)) catch |err| {
            std.log.err("could not read {s}: {t}", .{ trace_path, err });
            return err;
        };
        defer start.gpa.free(trace);
        const report = cwd.readFileAlloc(start.io, report_path, start.gpa, .limited(most_report_bytes)) catch |err| {
            std.log.err("could not read {s}: {t}; zui-profile report {s} writes it", .{ report_path, err, trace_path });
            return err;
        };
        defer start.gpa.free(report);
        const began = std.Io.Timestamp.now(start.io, .awake);
        app.viewer.initWith(viewer_start, .{ .trace = trace, .report = report, .trace_name = std.fs.path.basename(trace_path) }, options) catch |err| {
            std.log.err("could not open {s} with {s}: {t}", .{ trace_path, report_path, err });
            return err;
        };
        const opened_ns = began.durationTo(std.Io.Timestamp.now(start.io, .awake)).toNanoseconds();
        app.allocations_at_open = app.viewer_gpa.allocations;
        std.log.info("opened {s}, {d} bytes, {d} frames, in {d:.1} ms, holding {d} bytes", .{ trace_path, trace.len, app.viewer.model.frames.len, @as(f64, @floatFromInt(opened_ns)) / std.time.ns_per_ms, app.viewer.model.bytes });
    }

    pub fn deinit(app: *ViewerOnHost) void {
        std.log.info("the viewer allocated {d} times after opening", .{app.viewer_gpa.allocations - app.allocations_at_open});
        app.viewer.deinit();
    }

    pub fn runWasClean(app: *const ViewerOnHost) bool {
        return app.viewer.runWasClean();
    }

    pub fn zuiDeclare(app: *ViewerOnHost, ui: *Viewer.Ui) void {
        app.viewer.zuiDeclare(ui);
    }

    pub fn zuiObserve(app: *ViewerOnHost, ui: *const Viewer.Ui, frame: *const Viewer.Ui.Frame) void {
        app.viewer.zuiObserve(ui, frame);
    }

    pub fn zuiLoader(app: *ViewerOnHost, ui: *const Viewer.Ui, io: std.Io) void {
        app.viewer.zuiLoader(ui, io);
    }
};

/// The allocator the viewer is given, counting its allocations, so a run
/// can say whether it allocated after opening the trace.
const CountingAllocator = struct {
    inner: std.mem.Allocator,
    allocations: usize = 0,

    fn allocator(counting: *CountingAllocator) std.mem.Allocator {
        return .{ .ptr = counting, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn alloc(context: *anyopaque, length: usize, alignment: std.mem.Alignment, return_address: usize) ?[*]u8 {
        const counting: *CountingAllocator = @ptrCast(@alignCast(context));
        counting.allocations += 1;
        return counting.inner.rawAlloc(length, alignment, return_address);
    }

    fn resize(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, length: usize, return_address: usize) bool {
        const counting: *CountingAllocator = @ptrCast(@alignCast(context));
        counting.allocations += 1;
        return counting.inner.rawResize(memory, alignment, length, return_address);
    }

    fn remap(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, length: usize, return_address: usize) ?[*]u8 {
        const counting: *CountingAllocator = @ptrCast(@alignCast(context));
        counting.allocations += 1;
        return counting.inner.rawRemap(memory, alignment, length, return_address);
    }

    fn free(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, return_address: usize) void {
        const counting: *CountingAllocator = @ptrCast(@alignCast(context));
        counting.inner.rawFree(memory, alignment, return_address);
    }
};
