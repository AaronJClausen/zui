//! zui's appearance review on this host, drawn by the sokol renderer in
//! TrueType fonts, over every `zui_widgets` and `zui_widgets_data`
//! component at `glance`.
//!
//! ```sh
//! zig build review -- --verdicts $PWD/review.zon                         # judge each permutation; the verdicts are written as they change
//! zig build review -- --frames 60                                        # draw 60 frames, then quit
//! zig build review -- --screenshot $PWD/review.bmp                       # save the window once the review settles, then quit (Windows)
//! zig build review -- --verdicts $PWD/review.zon --images $PWD/report/images --report $PWD/report  # an image of each permutation, and the report beside them
//! zig build review -- --workbench Button --design $PWD/button.zon        # the workbench, restyled each time button.zon is saved
//! zig build review -- --workbench Button --design $PWD/scratch.zon --measure-restyle 40  # save scratch.zon 40 times and print how soon each was drawn
//! ```

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_draw = @import("zui_draw");
const zui_host = @import("zui_host");
const zui_sokol = @import("zui_sokol");
const zui_truetype = @import("zui_truetype");
const zui_review = @import("zui_review");
const SokolRenderer = @import("sokol_renderer.zig").SokolRenderer;
const capture = @import("capture.zig");

const sg = zui_sokol.sokol.gfx;

const Review = zui_review.App(.{ .Host = zui_host.Host, .Renderer = SokolRenderer, .Text = zui_truetype.Text, .renderer_name = "sokol" });

/// The window is always shown, `--hidden` or not: the sokol renderer draws
/// only into a window the compositor shows.
pub fn main(init: std.process.Init) !void {
    try zui_review.run(ReviewOnHost, init, .{ .title = "zui review (zui_host, sokol)", .size = zui_review.window_size, .resizable = false });
}

/// The most a verdict file written by the review holds: each verdict's
/// key, remark and the rest of its line.
const verdict_file_capacity = 2048 * (zui_review.max_key_bytes + zui_review.max_remark_bytes + 128);

/// The largest drawing the CPU reference makes of a window.
const reference_size_limit: [2]u32 = .{ 3840, 2160 };

/// The review, reading and writing its verdict file, its report and the
/// image of each permutation, which the CPU reference draws.
const ReviewOnHost = struct {
    pub const Host = Review.Host;
    pub const Renderer = Review.Renderer;
    pub const Text = Review.Text;

    review: Review,
    io: std.Io,
    gpa: std.mem.Allocator,
    verdict_file: []u8,
    design_file: []u8,
    design_modified: ?i96 = null,
    workbench_images: [Review.Bench.most_images]WorkbenchImage = @splat(.{}),
    workbench_sampler: sg.Sampler = .{},
    uploaded_generation: u64 = 0,
    restyles: RestyleMeasurement = .{},

    pub fn init(app: *ReviewOnHost, start: zui_app.Start(ReviewOnHost)) !void {
        try app.review.init(Review.startOf(start));
        errdefer app.review.deinit();
        app.io = start.io;
        app.gpa = start.gpa;
        app.verdict_file = try start.gpa.alloc(u8, verdict_file_capacity);
        errdefer start.gpa.free(app.verdict_file);
        app.design_file = try start.gpa.alloc(u8, zui_review.max_design_file_bytes + 1);
        app.design_modified = null;
        app.workbench_images = @splat(.{});
        app.workbench_sampler = .{};
        app.uploaded_generation = 0;
        app.restyles = .{ .wanted = @min(app.review.options.restyle_measurements orelse 0, RestyleMeasurement.most) };
        if (app.review.workbench) |bench| {
            app.workbench_sampler = sg.makeSampler(.{ .min_filter = .LINEAR, .mag_filter = .LINEAR, .wrap_u = .CLAMP_TO_EDGE, .wrap_v = .CLAMP_TO_EDGE });
            app.uploadWorkbenchImages(bench);
            app.lookAtDesignFile();
        }
        const options = app.review.options;
        if (options.images_directory) |directory| try app.saveImagesOfEachPermutation(directory);
        if (options.verdicts_path) |path| app.readVerdicts(path);
    }

    fn saveImagesOfEachPermutation(app: *ReviewOnHost, directory_path: []const u8) !void {
        var directory = try std.Io.Dir.cwd().createDirPathOpen(app.io, directory_path, .{});
        defer directory.close(app.io);
        var images: ReferenceImages = try .init(app.gpa, app.io, &app.review.storage.examination.text);
        defer images.deinit();
        var painter: PermutationPainter = .{ .images = &images, .directory = directory };
        app.review.paintEachPermutation(&painter);
        if (painter.failed) std.process.exit(1);
    }

    const PermutationPainter = struct {
        images: *ReferenceImages,
        directory: std.Io.Dir,
        failed: bool = false,

        pub fn paint(painter: *PermutationPainter, index: usize, frame: anytype) void {
            var name_buffer: [20]u8 = undefined;
            const name = zui_review.imageFileName(Review.Reviewed, index, &name_buffer);
            const size: [2]u32 = .{ @intFromFloat(zui_review.stage_size[0]), @intFromFloat(zui_review.stage_size[1]) };
            painter.images.save(frame, size, painter.directory, name) catch |err| {
                std.debug.print("could not save {s}: {t}\n", .{ name, err });
                painter.failed = true;
            };
        }
    };

    fn readVerdicts(app: *ReviewOnHost, path: []const u8) void {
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

    fn writeVerdicts(app: *ReviewOnHost) void {
        const path = app.review.options.verdicts_path orelse return;
        var writer: std.Io.Writer = .fixed(app.verdict_file);
        app.review.writeVerdicts(&writer) catch {
            std.log.err("the verdicts outgrew {d} bytes, so {s} is left as it was", .{ app.verdict_file.len, path });
            return;
        };
        std.Io.Dir.cwd().writeFile(app.io, .{ .sub_path = path, .data = writer.buffered() }) catch |err| std.log.err("could not write {s}: {t}", .{ path, err });
        app.review.session().changed = false;
    }

    fn writeReport(app: *ReviewOnHost) !void {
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

    /// Each workbench image made again from the workbench's texels, the
    /// ones before it destroyed.
    fn uploadWorkbenchImages(app: *ReviewOnHost, bench: *const Review.Bench) void {
        const size: [2]i32 = .{ @intCast(bench.grid.image_size[0]), @intCast(bench.grid.image_size[1]) };
        for (app.workbench_images[0..bench.imageCount()], 0..) |*workbench_image, slot| {
            workbench_image.destroy();
            const image = sg.makeImage(.{ .width = size[0], .height = size[1], .pixel_format = .RGBA8, .data = sg.asRange(bench.imageTexels(slot)) });
            const view = sg.makeView(.{ .texture = .{ .image = image } });
            workbench_image.* = .{ .image = image, .view = view };
            app.review.setImage(slot, zui_sokol.imageOf(view, app.workbench_sampler));
        }
        app.uploaded_generation = bench.generation;
    }

    /// Reads the design file into the workbench when it changed since it
    /// was last read, and shows the images of a restyle.
    fn lookAtDesignFile(app: *ReviewOnHost) void {
        const bench = app.review.workbench orelse return;
        if (app.review.options.design_path) |path| read: {
            const stat = std.Io.Dir.cwd().statFile(app.io, path, .{}) catch break :read;
            if (app.design_modified == stat.mtime.nanoseconds) break :read;
            app.design_modified = stat.mtime.nanoseconds;
            const bytes = std.Io.Dir.cwd().readFile(app.io, path, app.design_file[0 .. app.design_file.len - 1]) catch |err| {
                std.log.err("could not read {s}: {t}", .{ path, err });
                break :read;
            };
            if (bytes.len > zui_review.max_design_file_bytes) {
                std.log.err("{s} is longer than {d} bytes, so the workbench keeps its design", .{ path, zui_review.max_design_file_bytes });
                break :read;
            }
            app.design_file[bytes.len] = 0;
            const began = app.now();
            if (app.review.loadDesign(app.design_file[0..bytes.len :0])) |problem| {
                std.log.err("{s}:{d}:{d}: expected {s}; the last good design is kept", .{ path, problem.line, problem.column, problem.expected });
            }
            app.restyles.restyle_ns = app.now().nanoseconds - began.nanoseconds;
        }
        if (app.uploaded_generation != bench.generation) app.uploadWorkbenchImages(bench);
    }

    fn now(app: *const ReviewOnHost) zui.Instant {
        return .fromTimestamp(std.Io.Timestamp.now(app.io, .awake));
    }

    /// With `--measure-restyle`: notes when the save before was drawn, and
    /// saves the design file again once the workbench rests.
    fn measureRestyle(app: *ReviewOnHost) void {
        const measurement = &app.restyles;
        const bench = app.review.workbench orelse return;
        const path = app.review.options.design_path orelse return;
        if (measurement.awaited_generation) |awaited| {
            if (app.review.declared_generation < awaited) return;
            measurement.record(app.now().nanoseconds - measurement.saved_at.nanoseconds);
            measurement.awaited_generation = null;
            measurement.frames_at_rest = 0;
        }
        measurement.frames_at_rest += 1;
        if (app.review.frames < zui_review.settling_frames or measurement.frames_at_rest < 3) return;
        if (measurement.count == measurement.wanted) {
            measurement.report();
            app.review.closeHost();
            return;
        }
        const contents = RestyleMeasurement.designs[measurement.count % RestyleMeasurement.designs.len];
        var saving_path: [std.fs.max_path_bytes]u8 = undefined;
        const saving = std.fmt.bufPrint(&saving_path, "{s}.saving", .{path}) catch return;
        std.Io.Dir.cwd().writeFile(app.io, .{ .sub_path = saving, .data = contents }) catch |err| {
            std.log.err("could not write {s}: {t}", .{ saving, err });
            std.process.exit(1);
        };
        std.Io.Dir.rename(.cwd(), saving, .cwd(), path, app.io) catch |err| {
            std.log.err("could not rename {s} to {s}: {t}", .{ saving, path, err });
            std.process.exit(1);
        };
        measurement.saved_at = app.now();
        measurement.awaited_generation = bench.generation + 1;
    }

    pub fn deinit(app: *ReviewOnHost) void {
        if (app.review.session().changed) app.writeVerdicts();
        app.writeReport() catch |err| std.log.err("could not write the report: {t}", .{err});
        if (app.review.workbench != null) {
            for (&app.workbench_images) |*workbench_image| workbench_image.destroy();
            sg.destroySampler(app.workbench_sampler);
        }
        app.gpa.free(app.design_file);
        app.gpa.free(app.verdict_file);
        app.review.deinit();
    }

    pub fn runWasClean(app: *const ReviewOnHost) bool {
        return app.review.runWasClean();
    }

    pub fn zuiRecord(app: *ReviewOnHost, record: *zui.RecordBuilder) void {
        app.review.zuiRecord(record);
    }

    pub fn zuiDeclare(app: *ReviewOnHost, ui: *Review.Ui) void {
        app.review.zuiDeclare(ui);
    }

    pub fn zuiObserve(app: *ReviewOnHost, ui: *const Review.Ui, frame: *const Review.Ui.Frame) void {
        app.review.zuiObserve(ui, frame);
    }

    /// Writes the verdicts when they change, reads the workbench's design
    /// file when it changed, and saves the screenshot once the review
    /// settles. With `--images` the images are saved already, so it quits.
    pub fn zuiLoader(app: *ReviewOnHost, ui: *const Review.Ui, io: std.Io) void {
        app.review.zuiLoader(ui, io);
        if (app.review.designCheckDue()) app.lookAtDesignFile();
        if (app.restyles.wanted > 0) app.measureRestyle();
        if (app.review.session().changed) app.writeVerdicts();
        if (app.review.options.images_directory != null) app.review.closeHost();
        const path = app.review.options.screenshot_path orelse return;
        if (app.review.frames != zui_review.settling_frames) return;
        if (comptime builtin.os.tag == .windows) {
            capture.saveClientArea(app.gpa, io, app.review.host.hwnd, path) catch |err| std.log.err("could not save {s}: {t}", .{ path, err });
        } else {
            std.log.err("could not save {s}: this host does not capture its window yet", .{path});
        }
        app.review.closeHost();
    }
};

/// A texture of the workbench as sokol_gfx holds it.
const WorkbenchImage = struct {
    image: sg.Image = .{},
    view: sg.View = .{},

    fn destroy(workbench_image: *WorkbenchImage) void {
        if (workbench_image.view.id != 0) sg.destroyView(workbench_image.view);
        if (workbench_image.image.id != 0) sg.destroyImage(workbench_image.image);
        workbench_image.* = .{};
    }
};

/// Frames drawn by the CPU reference and saved as PNG files.
const ReferenceImages = struct {
    renderer: zui_draw.CpuRenderer,
    gpa: std.mem.Allocator,
    io: std.Io,

    /// `text` is what the frames saved were measured with.
    fn init(gpa: std.mem.Allocator, io: std.Io, text: anytype) !ReferenceImages {
        return .{
            .renderer = try .init(gpa, text, .{ .target_size_limit = reference_size_limit, .capacities = .{ .primitives = 1 << 14 } }),
            .gpa = gpa,
            .io = io,
        };
    }

    fn deinit(images: *ReferenceImages) void {
        images.renderer.deinit(images.gpa);
    }

    /// Draws `frame` into `size` pixels and writes it to `sub_path` of `directory`.
    fn save(images: *ReferenceImages, frame: anytype, size: [2]u32, directory: std.Io.Dir, sub_path: []const u8) !void {
        try images.renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
        const drawn = images.renderer.sdrTarget();
        var encoded: std.Io.Writer.Allocating = .init(images.gpa);
        defer encoded.deinit();
        try zui_draw.png.write(images.gpa, &encoded.writer, .{ .width = drawn.width, .height = drawn.height, .texels = drawn.texels });
        try directory.writeFile(images.io, .{ .sub_path = sub_path, .data = encoded.written() });
    }
};

/// How soon each save of the design file was drawn: from the moment the
/// saved file was in place to the end of the first frame that showed it,
/// a look at the file, the restyle and a frame drawn.
const RestyleMeasurement = struct {
    const most = 256;

    /// Each save alternates between these, each restyling every
    /// permutation: the page and every surface take the neutral's hue.
    const designs = [_][]const u8{
        ".{ .seeds = .{ .neutral = .{ .lightness = 0.5, .chroma = 0.05, .hue = 30 } } }\n",
        ".{ .seeds = .{ .neutral = .{ .lightness = 0.5, .chroma = 0.02, .hue = 258 } } }\n",
    };

    wanted: u32 = 0,
    count: u32 = 0,
    latencies_ns: [most]u64 = undefined,
    saved_at: zui.Instant = .zero,
    awaited_generation: ?u64 = null,
    frames_at_rest: u32 = 0,
    /// The last restyle's own time: parsing the file, then examining and
    /// drawing every permutation.
    restyle_ns: u64 = 0,
    slowest_restyle_ns: u64 = 0,

    fn record(measurement: *RestyleMeasurement, latency_ns: u64) void {
        measurement.latencies_ns[measurement.count] = latency_ns;
        measurement.count += 1;
        measurement.slowest_restyle_ns = @max(measurement.slowest_restyle_ns, measurement.restyle_ns);
    }

    fn report(measurement: *RestyleMeasurement) void {
        const latencies = measurement.latencies_ns[0..measurement.count];
        std.mem.sort(u64, latencies, {}, std.sort.asc(u64));
        const median = latencies[latencies.len / 2];
        const slowest = latencies[latencies.len - 1];
        std.debug.print("restyled {d} saves: median {d:.1} ms, slowest {d:.1} ms from the save to the frame that showed it (the slowest restyle itself {d:.1} ms); within 50 ms: {}\n", .{
            latencies.len,
            milliseconds(median),
            milliseconds(slowest),
            milliseconds(measurement.slowest_restyle_ns),
            slowest <= 50 * std.time.ns_per_ms,
        });
    }

    fn milliseconds(nanoseconds: u64) f64 {
        return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_ms;
    }
};
