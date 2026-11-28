//! zui's appearance review, run by `zui_app` on raylib's window, in
//! TrueType fonts, over every `zui_widgets` and `zui_widgets_data`
//! component at `glance`.
//!
//! ```sh
//! zig build review -- --verdicts $PWD/review.zon                         # judge each permutation; the verdicts are written as they change
//! zig build review -- --hidden --frames 60                               # draw 60 frames in a hidden window, then quit
//! zig build review -- --screenshot $PWD/review.png                       # render offscreen, save a PNG and quit
//! zig build review -- --verdicts $PWD/review.zon --images $PWD/report/images --report $PWD/report  # an image of each permutation, and the report beside them
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_raylib = @import("zui_raylib");
const zui_truetype = @import("zui_truetype");
const zui_review = @import("zui_review");

const Review = zui_review.App(.{ .Host = zui_raylib.Host, .Renderer = zui_raylib.Renderer, .Text = zui_truetype.Text, .renderer_name = "raylib" });

pub fn main(init: std.process.Init) !void {
    const options = try zui_review.Options.parse(try init.minimal.args.toSlice(init.arena.allocator()));
    const size: [2]u32 = if (options.images_directory != null) .{ @intFromFloat(zui_review.stage_size[0]), @intFromFloat(zui_review.stage_size[1]) } else zui_review.window_size;
    try zui_app.run(ReviewOnRaylib, init, .{ .title = "zui review (raylib)", .size = size, .visible = !options.hidden, .resizable = false });
}

/// The most a verdict file written by the review holds: each verdict's
/// key, remark and the rest of its line.
const verdict_file_capacity = 2048 * (zui_review.max_key_bytes + zui_review.max_remark_bytes + 128);

/// The review, reading and writing its verdict file, its report and the
/// image of each permutation, which raylib's window gives drawn offscreen.
const ReviewOnRaylib = struct {
    pub const Host = Review.Host;
    pub const Renderer = Review.Renderer;
    pub const Text = Review.Text;

    review: Review,
    io: std.Io,
    gpa: std.mem.Allocator,
    verdict_file: []u8,

    pub fn init(app: *ReviewOnRaylib, start: zui_app.Start(ReviewOnRaylib)) !void {
        try app.review.init(Review.startOf(start));
        errdefer app.review.deinit();
        app.io = start.io;
        app.gpa = start.gpa;
        app.verdict_file = try start.gpa.alloc(u8, verdict_file_capacity);
        const options = app.review.options;
        if (options.screenshot_path != null or options.images_directory != null) start.renderer.drawOffscreen();
        if (options.images_directory) |directory| try std.Io.Dir.cwd().createDirPath(app.io, directory);
        if (options.verdicts_path) |path| app.readVerdicts(path);
    }

    fn readVerdicts(app: *ReviewOnRaylib, path: []const u8) void {
        const source = std.Io.Dir.cwd().readFileAllocOptions(app.io, path, app.gpa, .limited(verdict_file_capacity), .of(u8), 0) catch |err| switch (err) {
            error.FileNotFound => return,
            else => {
                std.log.err("could not read {s}: {t}", .{ path, err });
                return;
            },
        };
        defer app.gpa.free(source);
        const outcome = app.review.readVerdicts(source);
        if (outcome.problem) |problem| std.log.err("{s}:{d}:{d}: expected {s}; the verdicts before it are kept", .{ path, problem.line, problem.column, problem.expected });
        if (!app.review.storage.verdicts.keptEverything()) std.log.err("{s}: {d} verdicts left out for want of room, {d} with too long a key, {d} remarks cut", .{ path, app.review.storage.verdicts.dropped, app.review.storage.verdicts.keys_too_long, app.review.storage.verdicts.remarks_cut });
    }

    fn writeVerdicts(app: *ReviewOnRaylib) void {
        const path = app.review.options.verdicts_path orelse return;
        var writer: std.Io.Writer = .fixed(app.verdict_file);
        app.review.writeVerdicts(&writer) catch {
            std.log.err("the verdicts outgrew {d} bytes, so {s} is left as it was", .{ app.verdict_file.len, path });
            return;
        };
        std.Io.Dir.cwd().writeFile(app.io, .{ .sub_path = path, .data = writer.buffered() }) catch |err| std.log.err("could not write {s}: {t}", .{ path, err });
        app.review.session().changed = false;
    }

    fn writeReport(app: *ReviewOnRaylib) !void {
        const path = app.review.options.report_directory orelse return;
        var directory = try std.Io.Dir.cwd().createDirPathOpen(app.io, path, .{});
        defer directory.close(app.io);
        var report: std.Io.Writer.Allocating = .init(app.gpa);
        defer report.deinit();
        try app.review.writeMarkdown(&report.writer, .{});
        try directory.writeFile(app.io, .{ .sub_path = "review.md", .data = report.written() });
        report.clearRetainingCapacity();
        try app.review.writeHtml(&report.writer, .{});
        try directory.writeFile(app.io, .{ .sub_path = "review.html", .data = report.written() });
        std.debug.print("wrote {s}/review.md and review.html\n", .{path});
    }

    pub fn deinit(app: *ReviewOnRaylib) void {
        if (app.review.session().changed) app.writeVerdicts();
        app.writeReport() catch |err| std.log.err("could not write the report: {t}", .{err});
        app.gpa.free(app.verdict_file);
        app.review.deinit();
    }

    pub fn zuiRecord(app: *ReviewOnRaylib, record: *zui.RecordBuilder) void {
        app.review.zuiRecord(record);
    }

    pub fn zuiDeclare(app: *ReviewOnRaylib, ui: *Review.Ui) void {
        app.review.zuiDeclare(ui);
    }

    pub fn zuiObserve(app: *ReviewOnRaylib, ui: *const Review.Ui, frame: *const Review.Ui.Frame) void {
        app.review.zuiObserve(ui, frame);
    }

    /// Writes the verdicts when they change, and saves the screenshot or
    /// the image each permutation is due.
    pub fn zuiLoader(app: *ReviewOnRaylib, ui: *const Review.Ui, io: std.Io) void {
        app.review.zuiLoader(ui, io);
        if (app.review.session().changed) app.writeVerdicts();
        if (app.review.options.screenshot_path) |path| if (app.review.frames == zui_review.settling_frames) {
            app.save(path);
            app.review.closeHost();
        };
        if (app.review.imageDue()) |index| {
            var name_buffer: [20]u8 = undefined;
            var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
            const path = std.fmt.bufPrintZ(&path_buffer, "{s}/{s}", .{ app.review.options.images_directory.?, zui_review.imageFileName(Review.Reviewed, index, &name_buffer) }) catch {
                std.debug.print("the images' directory's path is too long\n", .{});
                std.process.exit(1);
            };
            app.save(path);
            if (index + 1 == Review.Reviewed.count) app.review.closeHost();
        }
    }

    fn save(app: *ReviewOnRaylib, path: [:0]const u8) void {
        app.review.renderer.saveScreenshot(path) catch |err| {
            std.debug.print("could not save {s}: {t}\n", .{ path, err });
            std.process.exit(1);
        };
        if (app.review.options.images_directory == null) std.debug.print("saved {s}\n", .{path});
    }
};
