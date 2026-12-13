//! zui's tour, for any host, renderer and font system: Berthline, a harbour
//! management app for the simulated Port of Saltmere. A target names the
//! three, and `run` runs it through `zui_app`:
//!
//! ```zig
//! const App = zui_tour.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });
//!
//! pub fn main(init: std.process.Init) !void {
//!     try zui_tour.run(App, init, .{ .title = "zui tour (gpu)", .size = .{ 1440, 900 } });
//! }
//! ```
//!
//! The tour gives the font system Atkinson Hyperlegible, its bold and
//! Liberation Mono from `zui_fonts`, and lays text out for the placement
//! the renderer draws. A screen is offered only when the renderer draws
//! what it needs: `clickable_chaos`, the easter egg, needs `.transform`.
//! The Harbour map draws a material only for a `MaterialHandle` of
//! patterns, and frost only with `.backdrop_blur`; otherwise it shows what
//! they lower to.

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_profile = @import("zui_profile");
const zui_tracy = @import("zui_tracy");
const shared = @import("shared.zig");
const host_services = @import("host_services.zig");
const perf = @import("perf.zig");
const messages_module = @import("messages.zig");
/// Every design the tour can be drawn in, zui's default first.
pub const designs = @import("designs.zig");

/// The tour's messages: a `zui_locale.Catalog` of English with the
/// pseudo-locales `en-XA` and `ar-XB`, and the languages `--locale` takes.
pub const messages = messages_module;
pub const Screen = shared.Screen;
pub const Typeface = shared.Typeface;
pub const Section = shared.Section;
pub const Role = shared.Role;
pub const Delivery = shared.Delivery;
pub const Units = shared.Units;
pub const PerformanceReadout = shared.PerformanceReadout;
pub const Sources = shared.Sources;
pub const FrameReason = perf.FrameReason;
pub const Perf = perf.Perf;
pub const Stopwatch = perf.Stopwatch;
pub const Kit = @import("kit.zig").Kit;
/// The port model the tour simulates, and the feed that runs it for the
/// tour and shows it to its pages.
pub const port_feed = @import("port_feed.zig");
pub const port = port_feed.port;
pub const Tour = @import("tour.zig").Tour;
pub const stage_id = @import("tour.zig").stage_id;
pub const root_id = @import("tour.zig").root_id;
pub const rail_screens_id = @import("tour.zig").rail_screens_id;
pub const rail_id = @import("tour.zig").rail_id;
pub const title_bar_id = @import("tour.zig").title_bar_id;
pub const banner_id = @import("tour.zig").banner_id;
pub const search_id = @import("tour.zig").search_id;
pub const palette_id = @import("tour.zig").palette_id;
pub const port_readout_ids = @import("tour.zig").port_readout_ids;
pub const account_id = @import("tour.zig").account_id;
pub const account_menu_id = @import("tour.zig").account_menu_id;
pub const shortcuts_dialog_id = @import("tour.zig").shortcuts_dialog_id;
pub const sign_out_dialog_id = @import("tour.zig").sign_out_dialog_id;
pub const about_dialog_id = @import("tour.zig").about_dialog_id;
pub const about_wave_id = @import("tour.zig").about_wave_id;
pub const wave_clicks_to_make_waves = @import("tour.zig").wave_clicks_to_make_waves;
pub const make_waves_query = @import("tour.zig").make_waves_query;
/// The Handbook's ids: its sections, views, trail, cards and gesture pad.
pub const handbook = @import("screens/handbook.zig");
pub const view_options_id = @import("tour.zig").view_options_id;
pub const view_options_panel_id = @import("tour.zig").view_options_panel_id;
pub const strip_id = @import("tour.zig").strip_id;
pub const WindowRequest = @import("tour.zig").WindowRequest;
pub const settings_sections_id = @import("screens/settings.zig").sections_id;
pub const settings_rules_id = @import("screens/settings.zig").rules_id;
pub const settings_restart_banner_id = @import("screens/settings.zig").restart_banner_id;
pub const settings_appearance_id = @import("screens/settings.zig").appearance_id;
pub const settings_accessibility_id = @import("screens/settings.zig").accessibility_id;
pub const settings_appearance_listed = @import("screens/settings.zig").appearance_settings;
pub const settings_accessibility_listed = @import("screens/settings.zig").accessibility_settings;
pub const status_bar_id = @import("tour.zig").status_bar_id;
pub const port_status_ids = @import("tour.zig").port_status_ids;
pub const diagnostics_warning_id = @import("tour.zig").diagnostics_warning_id;
pub const watch_id = @import("tour.zig").watch_id;
pub const watch_close_id = @import("tour.zig").watch_close_id;
pub const watch_compare_id = @import("tour.zig").watch_compare_id;
pub const watch_readout_ids = @import("tour.zig").watch_readout_ids;
pub const FramesPerMinute = @import("tour.zig").FramesPerMinute;
pub const scenario_dropdown_id = @import("tour.zig").scenario_dropdown_id;
pub const port_switcher_id = @import("tour.zig").port_switcher_id;
pub const performance_readout_id = @import("tour.zig").performance_readout_id;
pub const performance_readout_ids = @import("tour.zig").performance_readout_ids;
pub const performance_panel_id = @import("tour.zig").performance_panel_id;
pub const performance_counters_id = @import("tour.zig").performance_counters_id;
pub const RailRows = @import("tour.zig").RailRows;

/// What a target names: the tour's host, renderer and font system.
pub const Config = struct {
    Host: type,
    Renderer: type,
    /// A font system, such as `zui_truetype.Text`: it declares
    /// `addFont(bytes) !FontId`, `zuiMeasure` and `zuiFingerprint`.
    Text: type,
    /// `zui_debug`'s inspector, which F12 toggles, and its zone timer,
    /// which passes each zone on to Tracy when zui is built with
    /// `-Dzui-tracy`. Off, neither is compiled in.
    inspector: bool = true,
    /// The renderer as the tour names it on its screens, such as "gpu".
    renderer_name: []const u8,
};

/// How a run of the tour behaves: the start screen, a smoke test's cycle
/// and frame limit, and what a target does around the tour, as its flags
/// say. A run with a frame limit fails, by its exit code, when a frame's
/// diagnostics were not ok or anything overflowed.
///
/// ```sh
/// --screen <name>              start on one screen
/// --design <name>              draw in one design: default, or one of zui_themes', such as fluent
/// --locale <tag>               show the tour in en, or in a pseudo-locale: en-XA, accented and 40% longer, or ar-XB, the same and right to left
/// --frames <count>             quit after this many frames, printing whether every frame was ok
/// --cycle <frames>             move to the next screen every this many frames, in live mode
/// --visit-every-screen <frames> show every offered screen for this many frames each, then quit; not with --frames or --cycle
/// --list-screens               for the target: print the offered screens, one a line, then quit
/// --zui-debug                  open zui_debug's inspector, which F12 toggles
/// --watch                      open the watch above the status bar
/// --measure-idle               print the CPU time an idle tour uses over 10 s, then quit
/// --hidden                     for the target: keep the window hidden
/// --screenshot <path>          for the target: save the window once the tour settles, then quit
/// --measure-startup            for the target: measure the time to the first presented frame
/// ```
pub const Options = struct {
    screen: ?Screen = null,
    /// Its place in `designs.all`.
    design: ?usize = null,
    /// One of `messages.tags`, as the user wrote it.
    locale: ?[]const u8 = null,
    frame_limit: ?u64 = null,
    cycle_every: ?u32 = null,
    /// Frames to show each offered screen for, in a run that ends once
    /// it has shown them all.
    visit_every_screen: ?u32 = null,
    list_screens: bool = false,
    zui_debug: bool = false,
    hidden: bool = false,
    screenshot_path: ?[:0]const u8 = null,
    measure_idle: bool = false,
    measure_startup: bool = false,
    watch: bool = false,

    pub const usage = "--screen <name>, --design <name>, --locale <tag>, --frames <count>, --cycle <frames>, --visit-every-screen <frames>, --list-screens, --zui-debug, --watch, --hidden, --screenshot <path>, --measure-idle or --measure-startup";

    /// The options `arguments` give, the program's name first.
    pub fn parse(arguments: []const [:0]const u8) error{ UnknownArgument, UnknownScreen, UnknownDesign, UnknownLocale, ConflictingArguments, InvalidCharacter, Overflow }!Options {
        var options: Options = .{};
        var index: usize = 1;
        while (index < arguments.len) : (index += 1) {
            const argument = arguments[index];
            const has_value = index + 1 < arguments.len;
            if (std.mem.eql(u8, argument, "--screen") and has_value) {
                index += 1;
                options.screen = std.meta.stringToEnum(Screen, arguments[index]) orelse return error.UnknownScreen;
            } else if (std.mem.eql(u8, argument, "--design") and has_value) {
                index += 1;
                options.design = designs.indexOf(arguments[index]) orelse return error.UnknownDesign;
            } else if (std.mem.eql(u8, argument, "--locale") and has_value) {
                index += 1;
                if (!messages_module.isOffered(arguments[index])) return error.UnknownLocale;
                options.locale = arguments[index];
            } else if (std.mem.eql(u8, argument, "--frames") and has_value) {
                index += 1;
                options.frame_limit = try std.fmt.parseInt(u64, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--cycle") and has_value) {
                index += 1;
                options.cycle_every = try std.fmt.parseInt(u32, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--visit-every-screen") and has_value) {
                index += 1;
                options.visit_every_screen = try std.fmt.parseInt(u32, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--list-screens")) {
                options.list_screens = true;
            } else if (std.mem.eql(u8, argument, "--screenshot") and has_value) {
                index += 1;
                options.screenshot_path = arguments[index];
                options.hidden = true;
            } else if (std.mem.eql(u8, argument, "--hidden")) {
                options.hidden = true;
            } else if (std.mem.eql(u8, argument, "--measure-idle")) {
                options.hidden = true;
                options.measure_idle = true;
            } else if (std.mem.eql(u8, argument, "--measure-startup")) {
                options.hidden = true;
                options.measure_startup = true;
            } else if (std.mem.eql(u8, argument, "--zui-debug")) {
                options.zui_debug = true;
            } else if (std.mem.eql(u8, argument, "--watch")) {
                options.watch = true;
            } else {
                return error.UnknownArgument;
            }
        }
        if (options.visit_every_screen != null and (options.frame_limit != null or options.cycle_every != null)) return error.ConflictingArguments;
        return options;
    }
};

/// The frames a run takes to show each of `screen_count` screens for
/// `frames_on_each` frames.
pub fn framesToVisitEveryScreen(frames_on_each: u32, screen_count: usize) u64 {
    return @as(u64, frames_on_each) * screen_count;
}

/// The tour as `zui_app` runs an application on `config.Host`, drawn by
/// `config.Renderer` in `config.Text`'s fonts. It times each frame for the
/// strip on its `stopwatch`, and reads the renderer's `layer_overflows`
/// and `glyphOverflows()` when it counts them, and `submitMicroseconds()`
/// when the renderer reports how long drawing took, as one whose frames a
/// page draws after `zuiSubmit` has returned does. Its `init` takes its `Options`
/// from the process's arguments; a target that does more around the tour
/// holds an `App` and calls `initWith`, with `startOf` its own `Start`,
/// and each hook itself.
pub fn App(comptime config: Config) type {
    return struct {
        const Self = @This();

        pub const Host = config.Host;
        pub const Renderer = config.Renderer;
        pub const kit = Kit(.{
            .Renderer = Renderer,
            .FontSystem = config.Text,
            .inspector = config.inspector,
            .renderer_name = config.renderer_name,
        });
        pub const Text = kit.Text;
        pub const Ui = kit.Ui;
        /// Each of the tour's sources may sleep on a thread of its own at
        /// once, beside the UI thread and the collector's writer.
        pub const profile: zui_profile.Config = .{ .max_threads = 96 };

        const counts_layer_overflows = @hasField(Renderer, "layer_overflows");
        const counts_glyph_overflows = @hasDecl(Renderer, "glyphOverflows");
        const reports_submit_time = @hasDecl(Renderer, "submitMicroseconds");
        const services = zui_app.ServicesOf(Host);
        const reads_files = services.has_file_dialogs and builtin.os.tag != .freestanding;

        tour: Tour(kit),
        sources: *Sources,
        host: *Host,
        renderer: *Renderer,
        io: std.Io,
        options: Options,
        stopwatch: Stopwatch = .io,
        frames_drawn: u64 = 0,
        next: zui.NextFrame = .immediately,
        previous_params: ?zui.FrameParams = null,
        reason: FrameReason = .first,
        polled_at: zui.Instant = .zero,
        declare_started_at: zui.Instant = .zero,
        declared_at: zui.Instant = .zero,
        observed_at: zui.Instant = .zero,
        observed: Observed = .{},
        measure_calls_seen: u64 = 0,
        idle_measurement: ?IdleMeasurement = null,
        every_frame_ok: bool = true,
        /// Whether a run with a frame limit ended with every frame ok and
        /// nothing overflowed; set by `deinit`.
        run_was_clean: bool = true,

        const Observed = struct {
            elements: u32 = 0,
            commands: u32 = 0,
            diagnostics: zui.Diagnostics = .{},
        };

        pub fn init(app: *Self, start: zui_app.Start(Self)) !void {
            if (builtin.os.tag == .freestanding) return app.initWith(start, .{});
            const process = start.process orelse return app.initWith(start, .{});
            const options = Options.parse(try process.minimal.args.toSlice(process.arena.allocator())) catch |err| {
                std.log.err("{t}; the tour takes {s}", .{ err, Options.usage });
                return err;
            };
            try app.initWith(start, options);
        }

        pub fn initWith(app: *Self, start: zui_app.Start(Self), options: Options) !void {
            app.* = .{
                .tour = undefined,
                .sources = &app.tour.sources,
                .host = start.host,
                .renderer = start.renderer,
                .io = start.io,
                .options = options,
            };
            if (kit.ZoneTimer != void) kit.ZoneTimer.useClock(start.io);
            app.tour.init(start.io, .zero, start.text.fonts);
            app.tour.host_waker = start.waker;
            app.tour.host_services.offers = .{ .clipboard = services.has_clipboard, .file_dialogs = reads_files };
            if (reads_files) app.tour.host_services.files = .{ .context = app, .readFn = HostFiles.read, .writeFn = HostFiles.write };
            if (options.screen) |screen| app.tour.show(screen);
            if (options.design) |design| app.tour.appearance.chooseDesign(design);
            if (options.locale) |tag| app.tour.chooseLanguage(tag);
            app.tour.cycle_every = options.cycle_every;
            if (options.visit_every_screen) |frames_on_each| {
                app.tour.cycle_every = frames_on_each;
                app.options.frame_limit = framesToVisitEveryScreen(frames_on_each, kit.offered_screens.len);
            }
            app.tour.zui_debug_open = options.zui_debug;
            if (options.watch) app.tour.openWatch();
            if (options.measure_idle) {
                app.tour.heartbeat = false;
                app.idle_measurement = .{ .launched_at = app.now() };
            }
            if (options.screenshot_path != null) app.tour.live = true;
        }

        /// `start`, a `zui_app.Start` of a target's application around
        /// this one, as this one's.
        pub fn startOf(start: anytype) zui_app.Start(Self) {
            return .{ .gpa = start.gpa, .io = start.io, .process = start.process, .host = start.host, .renderer = start.renderer, .text = start.text, .waker = start.waker, .windows = {} };
        }

        /// Stops the tour's producers, so the sources outlive them.
        pub fn deinit(app: *Self) void {
            app.tour.deinit();
            if (app.options.frame_limit == null) return;
            const tour_perf = &app.tour.perf;
            app.run_was_clean = app.every_frame_ok and tour_perf.layer_overflows == 0 and tour_perf.glyph_overflows == 0;
            if (counts_layer_overflows or counts_glyph_overflows) {
                std.log.info("drew {d} frames, {d} layer overflows, {d} glyph atlas overflows, diagnostics ok: {}", .{ app.frames_drawn, tour_perf.layer_overflows, tour_perf.glyph_overflows, app.every_frame_ok });
            } else {
                std.log.info("drew {d} frames, diagnostics ok: {}", .{ app.frames_drawn, app.every_frame_ok });
            }
        }

        /// Whether the run, once it has ended, was clean: true without a
        /// frame limit.
        pub fn runWasClean(app: *const Self) bool {
            return app.run_was_clean;
        }

        pub fn zuiRecord(app: *Self, record: *zui.RecordBuilder) void {
            if (app.previous_params == null) app.tour.started_at = record.params.now;
            // The host measured the viewport at the zoom of the record
            // before, and the tour may have zoomed since.
            const polled_zoom = record.params.zoom;
            record.params.zoom = app.tour.zoom;
            record.params.viewport = .{ record.params.viewport[0] * polled_zoom / app.tour.zoom, record.params.viewport[1] * polled_zoom / app.tour.zoom };
            app.tour.followSystem(record.events());
            for (app.tour.environment_changes.drain()) |change| record.append(.{ .environment = change });
            app.tour.perf.dropped_input_events +|= record.dropped_events;
            app.reason = app.frameReason(record);
            app.previous_params = record.params;
            app.polled_at = app.now();
        }

        pub fn zuiDeclare(app: *Self, ui: *Ui) void {
            const declare_zone = zui_profile.zone(@src());
            defer declare_zone.end();
            if (app.idle_measurement) |*measurement| {
                if (measurement.reportAt(ui.now(), app.frames_drawn, app.tour.wakes.load(.monotonic))) |report| {
                    // Measuring idle is a native target's flag, and a
                    // freestanding build has no stderr to print to.
                    if (builtin.os.tag != .freestanding) std.debug.print("{f}\n", .{report});
                    app.idle_measurement = null;
                    app.closeHost();
                    // The host sees it closed only when it polls again, and an idle screen asks for no frame.
                    ui.requestFrame();
                } else {
                    ui.requestFrameAt(measurement.nextCheckpoint());
                }
            }
            app.declare_started_at = app.now();
            app.tour.declare(ui);
            if (app.tour.window_request) |request| app.applyWindowRequest(request);
            app.tour.window_request = null;
            app.declared_at = app.now();
            const background = app.tour.background();
            if (@hasField(Renderer, "clear_color")) app.renderer.clear_color = background;
        }

        pub fn zuiObserve(app: *Self, ui: *const Ui, frame: *const Ui.Frame) void {
            app.observed_at = app.now();
            app.observed = .{ .elements = frame.elementCount(), .commands = @intCast(frame.commands().len), .diagnostics = frame.diagnostics };
            app.every_frame_ok = app.every_frame_ok and frame.diagnostics.ok();
            app.tour.observe(ui, frame);
        }

        /// After each frame: records what it cost, runs the tour's
        /// loaders, and closes the host at the frame limit.
        pub fn zuiLoader(app: *Self, ui: *const Ui, _: std.Io) void {
            const loader_zone = zui_profile.zone(@src());
            defer loader_zone.end();
            app.recordPerf(ui);
            app.tour.afterFrame(ui);
            app.callHostServices();
            zui_tracy.frameMark();

            app.frames_drawn += 1;
            if (app.options.frame_limit) |limit| if (app.frames_drawn == limit) app.closeHost();

            app.next = ui.nextFrame(app.sources);
            app.tour.perf.next_frame = app.next;
            app.tour.perf.next_frame_seconds = switch (app.next) {
                .at => |deadline| deadline.secondsSince(ui.now()),
                else => 0,
            };
        }

        /// Makes the clipboard and file dialog calls the pages asked for.
        /// A call the host refuses is answered as failed, through the
        /// source the host answers into.
        fn callHostServices(app: *Self) void {
            const asked = &app.tour.host_services;
            if (comptime services.has_clipboard) if (asked.takeCopy()) |copy| {
                services.clipboard.write(app.host, copy.text) catch app.answerRefused(copy.request);
            };
            if (comptime reads_files) if (asked.takeDialog()) |dialog| {
                services.file_dialogs.show(app.host, .main, dialog.request().serviceRequest(), dialog.options(), .of(&app.sources.host_replies)) catch app.answerRefused(dialog.request());
            };
        }

        fn answerRefused(app: *Self, request: host_services.Request) void {
            app.tour.waker().wakeIf(app.sources.host_replies.publish(.{ .request = request.serviceRequest(), .kind = .failed }) catch .already_pending);
        }

        /// The files the host's dialogs chose, read and written in the
        /// working directory's file system.
        const HostFiles = struct {
            fn read(context: *anyopaque, path: []const u8, buffer: []u8) host_services.FileError![]u8 {
                const app: *Self = @ptrCast(@alignCast(context));
                const bytes = std.Io.Dir.cwd().readFile(app.io, path, buffer) catch |err| return switch (err) {
                    error.FileNotFound => error.FileNotFound,
                    error.AccessDenied, error.PermissionDenied => error.AccessDenied,
                    error.NameTooLong => error.PathTooLong,
                    else => error.Failed,
                };
                if (bytes.len == buffer.len) return error.TooLarge;
                return bytes;
            }

            fn write(context: *anyopaque, path: []const u8, bytes: []const u8) host_services.FileError!void {
                const app: *Self = @ptrCast(@alignCast(context));
                std.Io.Dir.cwd().writeFile(app.io, .{ .sub_path = path, .data = bytes }) catch |err| return switch (err) {
                    error.FileNotFound => error.FileNotFound,
                    error.AccessDenied, error.PermissionDenied => error.AccessDenied,
                    error.NameTooLong => error.PathTooLong,
                    else => error.Failed,
                };
            }
        };

        /// Does what a caption button of the tour's title bar asked, on a
        /// host that can.
        fn applyWindowRequest(app: *Self, request: WindowRequest) void {
            switch (request) {
                .minimize => if (@hasDecl(Host, "minimize")) app.host.minimize(),
                .toggle_maximized => if (@hasDecl(Host, "toggleMaximized")) app.host.toggleMaximized(),
                .close => app.closeHost(),
            }
        }

        /// Ends the run after this frame, on a host that can close its window.
        pub fn closeHost(app: *Self) void {
            if (@hasDecl(Host, "close")) app.host.close() else std.log.err("zui_tour: {s} cannot close its window, so the run goes on", .{@typeName(Host)});
        }

        fn now(app: *Self) zui.Instant {
            return app.stopwatch.read(app.io);
        }

        /// What ended the host's wait for this frame.
        fn frameReason(app: *const Self, record: *const zui.RecordBuilder) FrameReason {
            const previous = app.previous_params orelse return .first;
            if (record.events().len != 0) return .input;
            const params = record.params;
            if (!std.meta.eql(params.viewport, previous.viewport) or !std.meta.eql(params.scale, previous.scale) or params.zoom != previous.zoom) return .resize;
            if (sourcesPending(app.sources)) return .source;
            return switch (app.next) {
                .immediately, .next_display_frame => .requested,
                .at => .timer,
                // The host's wait ended for input that made no event of zui's.
                .on_event => .input,
            };
        }

        fn recordPerf(app: *Self, ui: *const Ui) void {
            const loaded_at = app.now();
            const tour_perf = &app.tour.perf;
            const measure_calls = ui.measureCalls() - app.measure_calls_seen;
            app.measure_calls_seen = ui.measureCalls();
            tour_perf.record(.{
                .begin_frame_us = microsecondsBetween(app.polled_at, app.declare_started_at),
                .declare_us = microsecondsBetween(app.declare_started_at, app.declared_at),
                .end_frame_us = microsecondsBetween(app.declared_at, app.observed_at),
                .elements = app.observed.elements,
                .commands = app.observed.commands,
                .measure_calls = @intCast(measure_calls),
                .reason = app.reason,
            });
            tour_perf.zui_frames += 1;
            tour_perf.countFrameAt(ui.now().secondsSince(app.tour.started_at));
            tour_perf.measure_calls_total += measure_calls;
            tour_perf.submit_us = if (reports_submit_time) app.renderer.submitMicroseconds() else microsecondsBetween(app.observed_at, loaded_at);
            tour_perf.diagnostics = app.observed.diagnostics;
            tour_perf.wakes = app.tour.wakes.load(.monotonic);
            if (counts_layer_overflows) tour_perf.layer_overflows = app.renderer.layer_overflows;
            if (counts_glyph_overflows) tour_perf.glyph_overflows = app.renderer.glyphOverflows();
        }
    };
}

/// `--measure-idle`: the CPU time the tour uses while idle, read by the
/// process itself at two frames it asks for with `requestFrameAt`, so the
/// run ends on its own and needs no outside sampler.
const IdleMeasurement = struct {
    const warm_up_seconds = 5;
    const measured_seconds = 10;

    launched_at: zui.Instant,
    start: ?Checkpoint = null,

    const Checkpoint = struct { at: zui.Instant, cpu_nanoseconds: u64, frames: u64, wakes: u32 };

    const Report = struct {
        cpu_nanoseconds: u64,
        seconds: f32,
        frames: u64,
        wakes: u32,

        pub fn format(self: Report, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            try writer.print("idle: {d:.1} ms of CPU over {d:.1} s ({d:.3}% of one core), {d} frames, {d} wakes", .{
                @as(f64, @floatFromInt(self.cpu_nanoseconds)) / std.time.ns_per_ms,
                self.seconds,
                @as(f64, @floatFromInt(self.cpu_nanoseconds)) / (self.seconds * std.time.ns_per_s) * 100,
                self.frames,
                self.wakes,
            });
        }
    };

    fn nextCheckpoint(self: *const IdleMeasurement) zui.Instant {
        if (self.start) |start| return start.at.addSeconds(measured_seconds);
        return self.launched_at.addSeconds(warm_up_seconds);
    }

    /// Called in every frame; the frame at the end of the measurement
    /// counts toward it.
    fn reportAt(self: *IdleMeasurement, at: zui.Instant, frames: u64, wakes: u32) ?Report {
        if (at.isBefore(self.nextCheckpoint())) return null;
        const checkpoint: Checkpoint = .{ .at = at, .cpu_nanoseconds = processCpuNanoseconds(), .frames = frames, .wakes = wakes };
        const start = self.start orelse {
            self.start = checkpoint;
            return null;
        };
        return .{
            .cpu_nanoseconds = checkpoint.cpu_nanoseconds - start.cpu_nanoseconds,
            .seconds = checkpoint.at.secondsSince(start.at),
            .frames = checkpoint.frames - start.frames,
            .wakes = checkpoint.wakes - start.wakes,
        };
    }
};

const windows = std.os.windows;
extern "kernel32" fn GetProcessTimes(process: windows.HANDLE, creation: *windows.FILETIME, exit: *windows.FILETIME, kernel: *windows.FILETIME, user: *windows.FILETIME) callconv(.winapi) windows.BOOL;

/// User and kernel time of every thread of this process; 0 where the
/// system keeps no account of it.
fn processCpuNanoseconds() u64 {
    switch (builtin.os.tag) {
        .windows => {
            var times: [4]windows.FILETIME = undefined;
            if (GetProcessTimes(windows.GetCurrentProcess(), &times[0], &times[1], &times[2], &times[3]) == .FALSE) return 0;
            return (fileTimeTicks(times[2]) + fileTimeTicks(times[3])) * 100;
        },
        .freestanding, .wasi => return 0,
        else => {
            const usage = std.posix.getrusage(std.posix.rusage.SELF);
            return timevalNanoseconds(usage.utime) + timevalNanoseconds(usage.stime);
        },
    }
}

fn fileTimeTicks(time: windows.FILETIME) u64 {
    return @as(u64, time.dwHighDateTime) << 32 | time.dwLowDateTime;
}

fn timevalNanoseconds(time: anytype) u64 {
    return @as(u64, @intCast(time.sec)) * std.time.ns_per_s + @as(u64, @intCast(time.usec)) * std.time.ns_per_us;
}

/// Runs `Target`, a target's application around a tour's `App` or the
/// `App` itself, as `zui_app.run` does, and fails with
/// `error.TourRunNotClean` when a run with a frame limit had a frame that
/// was not ok or anything overflowed. `Target` declares
/// `pub fn runWasClean(*const Target) bool`.
///
/// ```zig
/// pub fn main(init: std.process.Init) !void {
///     try zui_tour.run(App, init, .{ .title = "zui tour (gpu)", .size = .{ 1440, 900 } });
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
    if (!session.app.runWasClean()) return error.TourRunNotClean;
}

fn sourcesPending(sources: *const Sources) bool {
    inline for (@typeInfo(Sources).@"struct".fields) |field| {
        if (@field(sources, field.name).zuiPending()) return true;
    }
    return false;
}

fn microsecondsBetween(earlier: zui.Instant, later: zui.Instant) f32 {
    return later.secondsSince(earlier) * std.time.us_per_s;
}
