//! zui's appearance review: every permutation of an application's
//! components, each with its axis values and what the audit found, judged
//! one at a time and kept as verdicts. A target names its host, renderer
//! and font system, and `zui_app` runs it:
//!
//! ```zig
//! const App = zui_review.App(.{ .Host = zui_raylib.Host, .Renderer = zui_raylib.Renderer, .Text = zui_truetype.Text, .renderer_name = "raylib" });
//!
//! pub fn main(init: std.process.Init) !void {
//!     try zui_app.run(App, init, .{ .title = "zui review (raylib)", .size = zui_review.window_size });
//! }
//! ```
//!
//! The module reads and writes no file: a target gives it the verdict
//! file's bytes, `readVerdicts`, and takes the verdicts and the report as
//! it writes them, `writeVerdicts` and `writeMarkdownReport`.

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const zui_widgets_views = @import("zui_widgets_views");
const zui_design = @import("zui_design");
const text_file = @import("text.zig");
const catalog_file = @import("catalog.zig");
const verdicts_file = @import("verdicts.zig");
const session_file = @import("session.zig");
const examination_file = @import("examination.zig");
const describe = @import("describe.zig");
const report_file = @import("report.zig");
const design_file = @import("design_file.zig");
const workbench_file = @import("workbench.zig");
const zon = @import("zon.zig");

pub const Typeface = text_file.Typeface;
pub const Text = text_file.Text;
pub const Catalog = catalog_file.Catalog;
pub const PermutationSkin = catalog_file.PermutationSkin;
pub const typesOf = catalog_file.typesOf;
pub const stage_size = catalog_file.stage_size;
pub const stage_id = catalog_file.stage_id;
pub const Judgement = verdicts_file.Judgement;
pub const Verdict = verdicts_file.Verdict;
pub const Verdicts = verdicts_file.Verdicts;
pub const ReadOutcome = verdicts_file.ReadOutcome;
pub const max_key_bytes = verdicts_file.max_key_bytes;
pub const max_remark_bytes = verdicts_file.max_remark_bytes;
pub const Status = session_file.Status;
pub const Selector = session_file.Selector;
pub const Counts = session_file.Counts;
pub const Draft = session_file.Draft;
pub const Session = session_file.Session;
pub const Examination = examination_file.Examination;
pub const ExaminedRenderer = examination_file.ExaminedRenderer;
pub const StoredFinding = examination_file.StoredFinding;
pub const Result = examination_file.Result;
pub const environmentOf = examination_file.environmentOf;
pub const designInFonts = examination_file.designInFonts;
pub const writeFinding = describe.writeFinding;
pub const writeAxesAwayFromDefaults = describe.writeAxesAwayFromDefaults;
pub const ReportOptions = report_file.ReportOptions;
pub const CheckSummary = report_file.CheckSummary;
pub const writeMarkdownReport = report_file.writeMarkdown;
pub const writeHtmlReport = report_file.writeHtml;
pub const writeCheck = report_file.writeCheck;
pub const imageFileName = report_file.imageFileName;
pub const DesignRead = design_file.DesignRead;
pub const readDesign = design_file.readDesign;
pub const Workbench = workbench_file.Workbench;
pub const WorkbenchGrid = workbench_file.Grid;
pub const Problem = zon.Problem;

/// Every component `zui_widgets`, `zui_widgets_data` and
/// `zui_widgets_views` preview: what the
/// review shows when an application names none.
pub const widget_components = typesOf(zui_widgets.previews.all ++ zui_widgets_data.previews.all ++ zui_widgets_views.previews.all);

/// The window a target opens.
pub const window_size: [2]u32 = .{ 1200, 760 };

/// What a target names: the review's host, renderer and font system, and
/// what it reviews.
pub const Config = struct {
    Host: type,
    Renderer: type,
    /// A font system, such as `zui_truetype.Text`: it declares
    /// `addFont(bytes) !FontId`, `zuiMeasure` and `zuiFingerprint`.
    Text: type,
    /// The renderer as the review names it, such as "raylib".
    renderer_name: []const u8,
    /// Each a type with `declare`, and `zuiPreviews` when it has
    /// content to show, as `Catalog` takes.
    components: []const type = widget_components,
    level: zui_design.Level = .glance,
    /// The design the components are styled by; its fonts are the review's.
    design: zui.design.Design = zui_design.default,
    /// The most verdicts the review keeps.
    verdict_capacity: usize = 2048,
    /// The most findings the review keeps, of every permutation.
    finding_capacity: usize = 8192,
};

/// The longest design file a target reads for the workbench.
pub const max_design_file_bytes = 64 * 1024;

/// How often the workbench asks for a frame, for its target to look at
/// the design file, on a host without a file watch.
pub const design_poll_interval_ns = 10 * std.time.ns_per_ms;

/// How a run of the review behaves, as its flags say:
///
/// ```sh
/// --frames <count>     quit after this many frames, printing whether every frame was ok
/// --hidden             for the target: keep the window hidden
/// --screenshot <path>  for the target: save the window once the review settles, then quit
/// --verdicts <path>    for the target: read the verdicts from this file, and write them back as they change
/// --report <dir>       for the target: write review.md and review.html into this directory as the review ends
/// --images <dir>       for the target: save an image of each permutation into this directory, then quit
/// --workbench <name>   show one component's permutations in a grid, by its type name or its last part, such as Button
/// --design <path>      for the target: the workbench's design file, read again each time it is saved
/// --measure-restyle <count>  for the target: save the design file this many times, then print how soon each save was drawn, and quit
/// ```
pub const Options = struct {
    frame_limit: ?u64 = null,
    hidden: bool = false,
    screenshot_path: ?[:0]const u8 = null,
    verdicts_path: ?[:0]const u8 = null,
    report_directory: ?[:0]const u8 = null,
    images_directory: ?[:0]const u8 = null,
    workbench_component: ?[]const u8 = null,
    design_path: ?[:0]const u8 = null,
    restyle_measurements: ?u32 = null,

    pub const usage = "--frames <count>, --hidden, --screenshot <path>, --verdicts <path>, --report <dir>, --images <dir>, --workbench <component>, --design <path> or --measure-restyle <count>";

    /// The options `arguments` give, the program's name first.
    pub fn parse(arguments: []const [:0]const u8) error{ UnknownArgument, InvalidCharacter, Overflow }!Options {
        var options: Options = .{};
        var index: usize = 1;
        while (index < arguments.len) : (index += 1) {
            const argument = arguments[index];
            const has_value = index + 1 < arguments.len;
            if (std.mem.eql(u8, argument, "--frames") and has_value) {
                index += 1;
                options.frame_limit = try std.fmt.parseInt(u64, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--screenshot") and has_value) {
                index += 1;
                options.screenshot_path = arguments[index];
                options.hidden = true;
            } else if (std.mem.eql(u8, argument, "--verdicts") and has_value) {
                index += 1;
                options.verdicts_path = arguments[index];
            } else if (std.mem.eql(u8, argument, "--report") and has_value) {
                index += 1;
                options.report_directory = arguments[index];
            } else if (std.mem.eql(u8, argument, "--images") and has_value) {
                index += 1;
                options.images_directory = arguments[index];
                options.hidden = true;
            } else if (std.mem.eql(u8, argument, "--workbench") and has_value) {
                index += 1;
                options.workbench_component = arguments[index];
            } else if (std.mem.eql(u8, argument, "--design") and has_value) {
                index += 1;
                options.design_path = arguments[index];
            } else if (std.mem.eql(u8, argument, "--measure-restyle") and has_value) {
                index += 1;
                options.restyle_measurements = try std.fmt.parseInt(u32, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--hidden")) {
                options.hidden = true;
            } else {
                return error.UnknownArgument;
            }
        }
        return options;
    }
};

/// Frames a permutation takes to settle on the review's stage.
pub const settling_frames = examination_file.settling_frames;

/// Frames each image of `--images` takes: empty ones that clear what the
/// permutation before left, then the permutation settling.
pub const frames_per_image = examination_file.clearing_frames + examination_file.settling_frames;

/// The review as `zui_app` runs an application on `config.Host`, drawn by
/// `config.Renderer` in `config.Text`'s fonts. Every permutation is
/// examined at `init`, alone on a stage in a context of its own; the
/// review shows the one under the cursor on its own stage, in the
/// permutation's environment, and keeps its own text in the default look
/// and reading direction. Its `init` takes its `Options` from the
/// process's arguments; a target that does more holds an `App` and calls
/// `initWith`, with `startOf` its own `Start`.
///
/// With `Options.workbench_component`, it is the workbench instead: that
/// component's permutations in a grid, each drawn by zui's CPU reference
/// into an image, under a design the target reads from a file and hands to
/// `loadDesign` each time it is saved, with a badge on each permutation
/// the audit finds fault with. The target shows the images through
/// `setImage`, on a renderer with images; on a host with a file watch, the
/// review watches the design file's directory and `designCheckDue` says
/// when it changed.
pub fn App(comptime config: Config) type {
    return struct {
        const Self = @This();

        pub const Host = config.Host;
        pub const Renderer = config.Renderer;
        pub const Text = text_file.Text(config.Text, Renderer);
        pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Self.Text }));
        pub const Tokens = zui.design.Tokens(Ui, void);
        pub const Reviewed = Catalog(config.components, config.level);
        pub const Examined = Examination(Reviewed, config.Text);
        pub const ReviewSession = Session(Reviewed);
        pub const Bench = Workbench(Reviewed, Examined);

        const services = zui_app.ServicesOf(Host);
        /// True when the renderer draws images, so the workbench's grid
        /// shows its permutations' images.
        pub const shows_images = @hasDecl(Renderer, "ImageHandle");
        const ImageHandle = if (shows_images) Renderer.ImageHandle else void;

        /// What the review keeps beside the context, allocated at `init`.
        pub const Storage = struct {
            examination: Examined,
            verdict_room: [config.verdict_capacity]Verdict,
            finding_room: [config.finding_capacity]StoredFinding,
            hashes: [Reviewed.count]u64,
            verdicts: Verdicts,
            session: ReviewSession,
        };

        host: *Host,
        renderer: *Renderer,
        gpa: std.mem.Allocator,
        options: Options,
        storage: *Storage,
        design: zui.design.Design,
        chrome_tokens: Tokens,
        stage_tokens: Tokens,
        stage_tokens_for: ?usize = null,
        environment_for: ?usize = null,
        frames_since_change: u32 = 0,
        stage_origin: ?[2]f32 = null,
        /// Frames drawn so far.
        frames: u64 = 0,
        diagnostics_ok: bool = true,
        layer_overflows: u32 = 0,
        glyph_overflows: u32 = 0,
        run_was_clean: bool = true,
        waker: zui.Waker,
        io: std.Io,
        /// The component under work, with `Options.workbench_component`.
        workbench: ?*Bench = null,
        images: [Bench.most_images]?ImageHandle = @splat(null),
        /// The workbench's restyle the last frame declared.
        declared_generation: u64 = 0,
        design_watch: if (services.has_file_watch) DesignFileWatch else void = if (services.has_file_watch) .{} else {},
        design_watch_started: bool = false,

        const counts_layer_overflows = @hasField(Renderer, "layer_overflows");
        const counts_glyph_overflows = @hasDecl(Renderer, "glyphOverflows");

        pub fn init(app: *Self, start: zui_app.Start(Self)) !void {
            if (builtin.os.tag == .freestanding) return app.initWith(start, .{});
            const process = start.process orelse return app.initWith(start, .{});
            const options = Options.parse(try process.minimal.args.toSlice(process.arena.allocator())) catch |err| {
                std.log.err("{t}; the review takes {s}", .{ err, Options.usage });
                return err;
            };
            try app.initWith(start, options);
        }

        pub fn initWith(app: *Self, start: zui_app.Start(Self), options: Options) !void {
            const storage = try start.gpa.create(Storage);
            errdefer start.gpa.destroy(storage);
            try storage.examination.init(start.gpa, start.io, &storage.finding_room);
            app.* = .{
                .host = start.host,
                .renderer = start.renderer,
                .gpa = start.gpa,
                .options = options,
                .storage = storage,
                .design = designInFonts(config.design, start.text.fonts),
                .chrome_tokens = .{},
                .stage_tokens = .{},
                .waker = start.waker,
                .io = start.io,
            };
            storage.verdicts = .init(&storage.verdict_room);
            storage.session = .{ .verdicts = &storage.verdicts, .hashes = &storage.hashes };
            _ = zui_design.resolve(app.design, .{}, &app.chrome_tokens);
            if (options.workbench_component) |name| {
                try app.openWorkbench(start.gpa, name);
            } else {
                app.examine(config.design);
            }
            const page = encoded(app.chrome_tokens.colors.get(.idle).get(.background));
            if (@hasField(Renderer, "clear_color")) start.renderer.clear_color = page;
            if (@hasField(Renderer, "background")) start.renderer.background = page;
        }

        /// `start`, a `zui_app.Start` of a target's application around
        /// this one, as this one's.
        pub fn startOf(start: anytype) zui_app.Start(Self) {
            return .{ .gpa = start.gpa, .io = start.io, .process = start.process, .host = start.host, .renderer = start.renderer, .text = start.text, .waker = start.waker, .windows = {} };
        }

        pub fn deinit(app: *Self) void {
            if (app.options.frame_limit != null) {
                app.run_was_clean = app.diagnosticsOk() and app.layer_overflows == 0 and app.glyph_overflows == 0;
                if (counts_layer_overflows or counts_glyph_overflows) {
                    std.log.info("drew {d} frames, {d} layer overflows, {d} glyph atlas overflows, diagnostics ok: {}", .{ app.frames, app.layer_overflows, app.glyph_overflows, app.diagnosticsOk() });
                } else {
                    std.log.info("drew {d} frames, diagnostics ok: {}", .{ app.frames, app.diagnosticsOk() });
                }
            }
            if (app.workbench) |bench| {
                bench.deinit(app.gpa);
                app.gpa.destroy(bench);
            }
            app.storage.examination.deinit(app.gpa);
            app.gpa.destroy(app.storage);
        }

        /// Whether the run, once it has ended, was clean: true without a
        /// frame limit.
        pub fn runWasClean(app: *const Self) bool {
            return app.run_was_clean;
        }

        fn openWorkbench(app: *Self, gpa: std.mem.Allocator, name: []const u8) !void {
            const component = Reviewed.componentNamed(name) orelse {
                std.log.err("zui_review: no component is named {s}; the review has {f}", .{ name, ComponentNames(Reviewed){} });
                return error.UnknownComponent;
            };
            const bench = try gpa.create(Bench);
            errdefer gpa.destroy(bench);
            bench.* = try .init(gpa, app.io, component, &app.storage.examination.text, workbenchArea(window_size));
            app.workbench = bench;
            bench.restyle(&app.storage.examination, config.design);
            if (services.has_file_watch) if (app.options.design_path) |path| {
                app.design_watch.name = std.fs.path.basename(path);
            };
        }

        /// Reads `source`, a design file, over `Config.design`, and
        /// restyles every permutation of the workbench by it: each examined,
        /// audited and drawn again before the next frame. A file that is not
        /// a design file keeps the design before it, and the workbench shows
        /// its problem, which this returns.
        pub fn loadDesign(app: *Self, source: [:0]const u8) ?Problem {
            const bench = app.workbench orelse return null;
            switch (readDesign(config.design, source)) {
                .design => |design| bench.restyle(&app.storage.examination, design),
                .problem => |problem| bench.problem = problem,
            }
            app.frames_since_change = 0;
            app.waker.wake();
            return bench.problem;
        }

        /// True when the target should look at the workbench's design file
        /// again: on a host with a file watch, once after each change in
        /// its directory that names it; on another, every frame, which the
        /// workbench asks for every `design_poll_interval_ns`.
        pub fn designCheckDue(app: *Self) bool {
            if (app.workbench == null) return false;
            if (services.has_file_watch) {
                if (app.design_watch_started) return app.design_watch.changed.swap(false, .acq_rel);
            }
            return true;
        }

        /// Shows the workbench's image `slot`, counted from its
        /// component's first permutation, as `handle`, which the target
        /// fills from `Bench.imageTexels(slot)` after each restyle.
        pub fn setImage(app: *Self, slot: usize, handle: ImageHandle) void {
            app.images[slot] = handle;
        }

        fn watchDesignFile(app: *Self) void {
            app.design_watch_started = true;
            const path = app.options.design_path orelse return;
            const directory = std.fs.path.dirname(path) orelse ".";
            services.file_watch.watch(app.host, directory, .of(&app.design_watch)) catch |err| {
                std.log.err("zui_review: could not watch {s}, so the workbench looks at {s} every frame: {t}", .{ directory, path, err });
                app.design_watch_started = false;
            };
        }

        /// True when every frame the review drew, and every permutation it
        /// examined, reported no trouble.
        pub fn diagnosticsOk(app: *const Self) bool {
            return app.diagnostics_ok and app.storage.examination.diagnosticsOk();
        }

        /// The cursor, the verdicts and the keys.
        pub fn session(app: *Self) *ReviewSession {
            return &app.storage.session;
        }

        /// Each permutation's hash and findings.
        pub fn examination(app: *const Self) *const Examined {
            return &app.storage.examination;
        }

        /// Examines every permutation again, under `design` in the
        /// review's fonts: what restyling the components does to them.
        pub fn examine(app: *Self, design: zui.design.Design) void {
            app.design = designInFonts(design, app.storage.examination.text.fonts);
            app.storage.examination.examineAll(design);
            for (&app.storage.hashes, app.storage.examination.results) |*hash, result| hash.* = result.hash;
            app.stage_tokens_for = null;
        }

        /// Replaces the verdicts with those of `source`, a verdict file.
        pub fn readVerdicts(app: *Self, source: [:0]const u8) ReadOutcome {
            const outcome = app.storage.verdicts.read(source);
            app.storage.session.changed = false;
            if (app.storage.session.nextAsked(Reviewed.count - 1)) |first| app.storage.session.cursor = first;
            return outcome;
        }

        /// The verdict file, as `readVerdicts` reads it.
        pub fn writeVerdicts(app: *const Self, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            return app.storage.verdicts.write(writer);
        }

        /// The report, in Markdown.
        pub fn writeMarkdown(app: *const Self, writer: *std.Io.Writer, options: ReportOptions) std.Io.Writer.Error!void {
            return writeMarkdownReport(Reviewed, &app.storage.examination, &app.storage.session, writer, options);
        }

        /// The report, as an HTML page.
        pub fn writeHtml(app: *const Self, writer: *std.Io.Writer, options: ReportOptions) std.Io.Writer.Error!void {
            return writeHtmlReport(Reviewed, &app.storage.examination, &app.storage.session, writer, options);
        }

        /// With `--images`, the permutation whose image the frame just
        /// drawn shows, for the target to save; null between them.
        pub fn imageDue(app: *const Self) ?usize {
            if (app.options.images_directory == null or app.frames == 0 or app.frames % frames_per_image != 0) return null;
            return @intCast(app.frames / frames_per_image - 1);
        }

        pub fn zuiRecord(app: *Self, record: *zui.RecordBuilder) void {
            if (app.workbench != null) {
                keepEnvironmentUnpinned(record);
                return;
            }
            const review_session = &app.storage.session;
            if (app.options.images_directory != null) {
                review_session.cursor = @intCast(@min(app.frames / frames_per_image, Reviewed.count - 1));
                record.event_count = 0;
            } else {
                record.event_count = review_session.takeInput(record.event_buffer[0..record.event_count], app.stage_origin);
            }
            keepEnvironmentUnpinned(record);
            if (app.environment_for != review_session.cursor) {
                for (environmentOf(Reviewed.permutation(review_session.cursor).axes)) |change| record.append(.{ .environment = change });
                app.environment_for = review_session.cursor;
                app.frames_since_change = 0;
            }
        }

        pub fn zuiDeclare(app: *Self, ui: *Ui) void {
            const index = app.storage.session.cursor;
            if (app.options.frame_limit != null or app.options.images_directory != null or app.frames_since_change < settling_frames) ui.requestFrame();
            app.frames_since_change +|= 1;
            if (app.workbench) |bench| {
                if (!services.has_file_watch or !app.design_watch_started) ui.requestFrameAt(ui.now().addNanoseconds(design_poll_interval_ns));
                app.declareWorkbench(ui, bench);
                app.declared_generation = bench.generation;
                return;
            }
            if (app.stage_tokens_for != index) {
                _ = zui_design.resolve(app.design, Reviewed.permutation(index).axes.preferences(.{}), &app.stage_tokens);
                app.stage_tokens_for = index;
            }
            if (app.options.images_directory != null) {
                if (app.frames % frames_per_image < examination_file.clearing_frames) return;
                app.declareStage(ui, index);
                return;
            }
            app.declareReview(ui, index);
        }

        pub fn zuiObserve(app: *Self, _: *const Ui, frame: *const Ui.Frame) void {
            app.diagnostics_ok = app.diagnostics_ok and frame.diagnostics.ok();
            app.stage_origin = if (frame.rectOf(stage_id)) |rect| .{ rect.x, rect.y } else null;
        }

        /// Counts the frame and closes the host at the frame limit; in the
        /// workbench, on a host with a file watch, it starts watching the
        /// design file's directory.
        pub fn zuiLoader(app: *Self, _: *const Ui, _: std.Io) void {
            app.frames += 1;
            if (services.has_file_watch and app.workbench != null and !app.design_watch_started) app.watchDesignFile();
            if (counts_layer_overflows) app.layer_overflows = app.renderer.layer_overflows;
            if (counts_glyph_overflows) app.glyph_overflows = app.renderer.glyphOverflows();
            if (app.options.frame_limit) |limit| if (app.frames == limit) app.closeHost();
        }

        /// Ends the run after this frame, on a host that can close its window.
        pub fn closeHost(app: *Self) void {
            if (@hasDecl(Host, "close")) app.host.close() else std.log.err("zui_review: {s} cannot close its window, so the run goes on", .{@typeName(Host)});
        }

        fn declareStage(app: *Self, ui: *Ui, index: usize) void {
            Reviewed.openStage(ui, &app.stage_tokens, index);
            Reviewed.declare(ui, &app.stage_tokens, index);
            if (app.storage.session.draft) |draft| if (draft.region) |region| app.declareRegion(ui, region);
            if (app.storage.session.draft == null) if (app.storage.session.verdictOf(index)) |verdict| if (verdict.region) |region| app.declareRegion(ui, region);
            ui.close();
        }

        fn declareRegion(app: *const Self, ui: *Ui, region: zui.Rect) void {
            ui.box(.{
                .layout = .{ .sizing = .{ .width = .fixed(region.width), .height = .fixed(region.height) } },
                .decoration = .{ .border = .{ .color = app.color(.focus), .widths = .all(2) } },
                .floating = .{ .offset = .{ region.x, region.y }, .capture = false, .z = 2 },
            });
        }

        fn color(app: *const Self, role: zui.design.ColorRole) Ui.Color {
            return app.chrome_tokens.colors.get(.idle).get(role);
        }

        fn textStyle(app: *const Self, role: zui.design.TypeRole, color_role: zui.design.ColorRole) Ui.TextStyle {
            var style = app.chrome_tokens.text_styles.get(role);
            style.color = app.color(color_role);
            style.wrap = .none;
            return style;
        }

        fn print(app: *const Self, ui: *Ui, role: zui.design.TypeRole, color_role: zui.design.ColorRole, comptime format: []const u8, arguments: anytype) void {
            var buffer: [512]u8 = undefined;
            var writer: std.Io.Writer = .fixed(&buffer);
            writer.print(format, arguments) catch {};
            ui.text(writer.buffered(), app.textStyle(role, color_role));
        }

        fn declareReview(app: *Self, ui: *Ui, index: usize) void {
            const review_session = &app.storage.session;
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow }, .padding = .all(24), .child_gap = 16, .mirrored = .no },
                .decoration = .{ .background = app.color(.background) },
            });
            defer ui.close();
            const counts = review_session.counts();
            app.print(ui, .title, .on_surface, "Appearance review: {d} permutations at {t}, on {s}", .{ Reviewed.count, Reviewed.level, config.renderer_name });
            app.print(ui, .body, .on_surface_muted, "{d} accepted, {d} flagged, {d} stale, {d} unanswered; {d} fail the audit", .{ counts.accepted, counts.flagged, counts.stale, counts.unanswered, app.failingAuditCount() });
            {
                ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow, .height = .grow }, .child_gap = 24 } });
                defer ui.close();
                ui.open(.{ .layout = .{ .padding = .all(1) }, .decoration = .{ .border = .{ .color = app.color(.outline), .widths = .all(1) } } });
                app.declareStage(ui, index);
                ui.close();
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow }, .child_gap = 6 }, .clip = .both });
                defer ui.close();
                app.declareAbout(ui, index);
            }
            app.print(ui, .caption, .on_surface_muted, "Y accepts, N flags, R remarks; Left and Right step, Up and Down move along the chosen axis, [ and ] choose it", .{});
        }

        fn failingAuditCount(app: *const Self) usize {
            var failing: usize = 0;
            for (app.storage.examination.results) |result| failing += @intFromBool(result.failsAudit());
            return failing;
        }

        fn declareAbout(app: *Self, ui: *Ui, index: usize) void {
            const review_session = &app.storage.session;
            const component = Reviewed.componentOf(index);
            const shown = Reviewed.permutation(index);
            app.print(ui, .title, .on_surface, "{s}", .{Reviewed.componentName(component)});
            app.print(ui, .body, .on_surface_muted, "permutation {d} of {d}, {d} of this component's {d}", .{ index + 1, Reviewed.count, index - Reviewed.starts[component] + 1, Reviewed.starts[component + 1] - Reviewed.starts[component] });
            const status = review_session.status(index);
            const verdict = review_session.verdictOf(index);
            if (verdict) |given| {
                if (given.remark_len != 0) {
                    app.print(ui, .body_strong, statusColor(status), "{t}: \"{s}\"", .{ status, given.remark() });
                } else {
                    app.print(ui, .body_strong, statusColor(status), "{t}", .{status});
                }
            } else {
                app.print(ui, .body_strong, statusColor(status), "{t}", .{status});
            }
            if (review_session.draft) |*draft| {
                app.print(ui, .body, .on_surface_accent, "Remark: {s}_", .{draft.text()});
                app.print(ui, .caption, .on_surface_muted, "drag over the part it is about; Enter keeps it, Escape drops it", .{});
            }
            ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(4) } } });
            for (std.enums.values(Selector)) |selector| {
                const chosen = selector == review_session.selector;
                const color_role: zui.design.ColorRole = if (chosen) .on_surface_accent else .on_surface;
                const marker = if (chosen) ">" else " ";
                if (selector.axis()) |axis| {
                    app.print(ui, .code, color_role, "{s} {s:<21} {f}", .{ marker, @tagName(selector), AxisValue{ .permutation = shown, .axis = axis, .preview_name = Reviewed.key(index).preview } });
                } else {
                    app.print(ui, .code, color_role, "{s} {s:<21} {d} of {d}", .{ marker, "component", component + 1, Reviewed.component_count });
                }
            }
            ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(4) } } });
            const findings = app.storage.examination.findingsOf(index);
            const result = app.storage.examination.results[index];
            if (findings.len == 0 and result.findings_dropped == 0) {
                app.print(ui, .body_strong, .on_surface, "The audit found nothing", .{});
                return;
            }
            app.print(ui, .body_strong, .on_surface, "The audit found {d}", .{findings.len + result.findings_dropped});
            const shown_most = 10;
            for (findings[0..@min(findings.len, shown_most)]) |stored| {
                var buffer: [384]u8 = undefined;
                var writer: std.Io.Writer = .fixed(&buffer);
                writeFinding(&writer, stored) catch {};
                ui.text(writer.buffered(), app.textStyle(.caption, .on_surface));
            }
            const unshown = findings.len -| shown_most + result.findings_dropped;
            if (unshown > 0) app.print(ui, .caption, .on_surface_muted, "and {d} more", .{unshown});
        }

        fn declareWorkbench(app: *Self, ui: *Ui, bench: *const Bench) void {
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow }, .padding = .all(workbench_padding), .child_gap = 12, .mirrored = .no },
                .decoration = .{ .background = app.color(.background) },
            });
            defer ui.close();
            const first = bench.first();
            const count = bench.imageCount();
            var failing: usize = 0;
            for (app.storage.examination.results[first..][0..count]) |result| failing += @intFromBool(result.failsAudit());
            const source = app.options.design_path orelse "the review's design";
            app.print(ui, .title, .on_surface, "Workbench: {s}, {d} permutations at {t}, on {s}", .{ Reviewed.componentName(bench.component), count, Reviewed.level, config.renderer_name });
            app.print(ui, .body, .on_surface_muted, "{s}, restyled {d} times; {d} fail the audit", .{ source, bench.generation, failing });
            if (bench.problem) |problem| {
                app.print(ui, .body_strong, .danger, "{s}:{d}:{d}: expected {s}; the last good design is kept", .{ source, problem.line, problem.column, problem.expected });
            }
            {
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow }, .child_gap = workbench_file.tile_gap }, .clip = .both });
                defer ui.close();
                var slot: usize = 0;
                while (slot < count) {
                    ui.open(.{ .layout = .{ .direction = .left_to_right, .child_gap = workbench_file.tile_gap } });
                    defer ui.close();
                    const row_end = @min(count, slot + bench.grid.columns);
                    while (slot < row_end) : (slot += 1) app.declareTile(ui, bench, slot);
                }
            }
            app.print(ui, .caption, .on_surface_muted, "Save the design file to restyle every permutation; a badge marks each the audit finds fault with", .{});
        }

        fn declareTile(app: *Self, ui: *Ui, bench: *const Bench, slot: usize) void {
            const index = bench.first() + slot;
            const size: [2]f32 = .{ @floatFromInt(bench.grid.image_size[0]), @floatFromInt(bench.grid.image_size[1]) };
            const outline = workbench_file.tile_outline;
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size[0] + 2 * outline) }, .child_gap = 4 }, .clip = .horizontal });
            defer ui.close();
            {
                var buffer: [256]u8 = undefined;
                var writer: std.Io.Writer = .fixed(&buffer);
                writeAxesAwayFromDefaults(&writer, Reviewed.permutation(index).axes) catch {};
                ui.text(writer.buffered(), app.textStyle(.caption, .on_surface_muted));
            }
            ui.open(.{
                .id = .indexed("zui_review.workbench_tile", slot),
                .layout = .{ .sizing = .{ .width = .fixed(size[0] + 2 * outline), .height = .fixed(size[1] + 2 * outline) }, .padding = .all(outline) },
                .decoration = .{ .border = .{ .color = app.color(.outline), .widths = .all(outline) } },
            });
            defer ui.close();
            if (shows_images) {
                if (app.images[slot]) |handle| {
                    ui.image(.{ .handle = handle }, .{ .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } } });
                } else {
                    app.print(ui, .caption, .on_surface_muted, "drawn, with no image to show it in", .{});
                }
            } else {
                app.print(ui, .caption, .on_surface_muted, "drawn, on a renderer without images", .{});
            }
            const result = app.storage.examination.results[index];
            if (result.failsAudit()) app.declareBadge(ui, slot, app.storage.examination.findingsOf(index), result.findings_dropped);
        }

        fn declareBadge(app: *Self, ui: *Ui, slot: usize, findings: []const StoredFinding, dropped: u16) void {
            var checks: std.EnumSet(zui_design.AuditCheck) = .initEmpty();
            for (findings) |stored| checks.insert(stored.finding.check());
            var buffer: [192]u8 = undefined;
            var writer: std.Io.Writer = .fixed(&buffer);
            writer.print("{d} found:", .{findings.len + dropped}) catch {};
            var iterator = checks.iterator();
            while (iterator.next()) |check| writer.print(" {t}", .{check}) catch {};
            ui.open(.{
                .id = workbenchBadgeId(slot),
                .layout = .{ .padding = .{ .left = 8, .right = 8, .top = 4, .bottom = 4 } },
                .decoration = .{ .background = app.color(.danger), .corner_radius = .all(4) },
                .floating = .{ .offset = .{ 6, 6 }, .capture = false, .z = 2 },
            });
            ui.text(writer.buffered(), app.textStyle(.caption, .on_danger));
            ui.close();
        }

        fn statusColor(status: Status) zui.design.ColorRole {
            return switch (status) {
                .accepted => .on_surface,
                .flagged => .danger,
                .stale, .unanswered => .on_surface_accent,
            };
        }
    };
}

const AxisValue = struct {
    permutation: zui_design.Permutation,
    axis: zui_design.Axis,
    preview_name: []const u8,

    pub fn format(value: AxisValue, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        inline for (std.meta.fields(zui_design.Axes), 0..) |field, field_index| {
            if (@intFromEnum(value.axis) == field_index) {
                const axis_value = @field(value.permutation.axes, field.name);
                return if (field.type == bool) writer.print("{}", .{axis_value}) else writer.print("{t}", .{axis_value});
            }
        }
        try writer.writeAll(value.preview_name);
    }
};

/// Drops what the host says of the settings a permutation sets, so the
/// stage shows the permutation's and not the user's.
fn keepEnvironmentUnpinned(record: *zui.RecordBuilder) void {
    var kept: usize = 0;
    for (record.event_buffer[0..record.event_count]) |event| {
        const pinned = switch (event) {
            .environment => |change| switch (change) {
                .theme, .contrast, .text_scale, .reduced_motion, .reduced_transparency, .direction, .accent => true,
                else => false,
            },
            else => false,
        };
        if (pinned) continue;
        record.event_buffer[kept] = event;
        kept += 1;
    }
    record.event_count = kept;
}

fn encoded(color: anytype) zui.Color {
    return if (@TypeOf(color) == zui.Color) color else color.toColor();
}

/// The element of the badge on the workbench's permutation `slot`,
/// counted from its component's first.
pub fn workbenchBadgeId(slot: usize) zui.Id {
    return .indexed("zui_review.workbench_badge", slot);
}

/// The title, the line under it, a problem's line and the caption below
/// the grid, with the gaps between them.
const workbench_header_height: f32 = 120;

/// The space around the workbench's page.
const workbench_padding: f32 = 24;

/// Where the workbench's grid is laid out in a window of `size`.
fn workbenchArea(size: [2]u32) [2]f32 {
    return .{ @as(f32, @floatFromInt(size[0])) - 2 * workbench_padding, @as(f32, @floatFromInt(size[1])) - 2 * workbench_padding - workbench_header_height };
}

/// Where a host's file watch says a change in the design file's directory
/// happened, from the host's thread: a flag the target's next look takes.
const DesignFileWatch = struct {
    /// The design file's name in its directory.
    name: []const u8 = "",
    changed: std.atomic.Value(bool) = .init(false),

    pub fn publish(watch: *DesignFileWatch, change: zui.FileChange) zui.Wake {
        const names_the_file = change.kind == .rescan or std.mem.eql(u8, change.pathBytes(), watch.name);
        if (!names_the_file) return .already_pending;
        return if (watch.changed.swap(true, .acq_rel)) .already_pending else .needed;
    }
};

fn ComponentNames(comptime Reviewed: type) type {
    return struct {
        pub fn format(_: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            for (0..Reviewed.component_count) |component| {
                if (component > 0) try writer.writeAll(", ");
                try writer.writeAll(Reviewed.componentName(component));
            }
        }
    };
}

/// Runs `Target`, a target's application around a review's `App` or the
/// `App` itself, as `zui_app.run` does, and fails with
/// `error.ReviewRunNotClean` when a run with a frame limit had a frame that
/// was not ok or anything overflowed. `Target` declares
/// `pub fn runWasClean(*const Target) bool`.
///
/// ```zig
/// pub fn main(init: std.process.Init) !void {
///     try zui_review.run(ReviewOnRaylib, init, .{ .title = "zui review (raylib)", .size = zui_review.window_size });
/// }
/// ```
pub fn run(comptime Target: type, init: std.process.Init, options: zui_app.Options) !void {
    const session = try init.gpa.create(zui_app.Session(Target));
    defer init.gpa.destroy(session);
    try session.start(.{ .gpa = init.gpa, .io = init.io, .process = init }, options);
    {
        errdefer session.stop();
        while (try session.step()) |next| session.wait(next);
    }
    session.stop();
    if (!session.app.runWasClean()) return error.ReviewRunNotClean;
}
