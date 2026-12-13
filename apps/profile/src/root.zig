//! The viewer of a profiled run: a zui application, generic over host,
//! renderer and font system, that shows a trace `zui_profile` wrote and its
//! analysis by `zui-profile report`. A target reads the trace and its
//! `report.json` and hands their bytes to `initWith`; the module reads and
//! writes no file.
//!
//! ```zig
//! const Viewer = zui_profile_viewer.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });
//!
//! pub fn init(app: *ViewerOnHost, start: zui_app.Start(ViewerOnHost)) !void {
//!     const input: zui_profile_viewer.Input = .{ .trace = trace_bytes, .report = report_bytes, .trace_name = "zui-profile.trace" };
//!     try app.viewer.initWith(Viewer.startOf(start), input, options);
//! }
//! ```

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_design = @import("zui_design");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const zui_widgets_views = @import("zui_widgets_views");
const model_file = @import("model.zig");
const report_file = @import("report.zig");
const text_file = @import("text.zig");

pub const Model = model_file.Model;
pub const LoadError = model_file.LoadError;
pub const Event = model_file.Event;
pub const EventKind = model_file.EventKind;
pub const Report = report_file.Report;
pub const report_schema_version = report_file.schema_version;
pub const Typeface = text_file.Typeface;
pub const Text = text_file.Text;

/// The viewer's parts, one a screen.
pub const Screen = enum { findings, timeline, frame, frames, zones, functions, limits };

/// The window a target opens.
pub const window_size: [2]u32 = .{ 1440, 900 };

/// What a target hands the viewer: the trace's bytes and its
/// `report.json`'s, which `init` reads whole and does not keep.
pub const Input = struct {
    trace: []const u8,
    report: []const u8,
    /// The trace as the window's header names it.
    trace_name: []const u8 = "",
};

/// What a target names: the viewer's host, renderer and font system.
pub const Config = struct {
    Host: type,
    Renderer: type,
    /// A font system, such as `zui_truetype.Text`: it declares
    /// `addFont(bytes) !FontId`, `zuiMeasure` and `zuiFingerprint`.
    Text: type,
    /// The renderer as the viewer names it, such as "gpu".
    renderer_name: []const u8,
};

/// How a run of the viewer behaves, as its flags say:
///
/// ```sh
/// <trace> [<report.json>]           the trace, and its report, report.json beside the trace unless named
/// --screen <name>                   start on this screen: findings, timeline, frame, frames, zones, functions or limits
/// --frames <count>                  quit after this many frames, printing whether every frame was ok
/// --visit-every-screen <frames>     show each screen for this many frames, then quit, failing if a frame was not ok
/// ```
pub const Options = struct {
    trace_path: ?[]const u8 = null,
    report_path: ?[]const u8 = null,
    screen: Screen = .findings,
    frame_limit: ?u64 = null,
    frames_per_screen: ?u32 = null,

    pub const usage = "<trace> [<report.json>] [--screen <name>] [--frames <count>] [--visit-every-screen <frames>]";

    /// The options `arguments` give, the program's name first.
    pub fn parse(arguments: []const []const u8) error{ UnknownArgument, UnknownScreen, InvalidCharacter, Overflow }!Options {
        var options: Options = .{};
        var index: usize = 1;
        while (index < arguments.len) : (index += 1) {
            const argument = arguments[index];
            const has_value = index + 1 < arguments.len;
            if (std.mem.eql(u8, argument, "--screen") and has_value) {
                index += 1;
                options.screen = std.meta.stringToEnum(Screen, arguments[index]) orelse return error.UnknownScreen;
            } else if (std.mem.eql(u8, argument, "--frames") and has_value) {
                index += 1;
                options.frame_limit = try std.fmt.parseInt(u64, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--visit-every-screen") and has_value) {
                index += 1;
                options.frames_per_screen = try std.fmt.parseInt(u32, arguments[index], 10);
            } else if (std.mem.startsWith(u8, argument, "--")) {
                return error.UnknownArgument;
            } else if (options.trace_path == null) {
                options.trace_path = argument;
            } else if (options.report_path == null) {
                options.report_path = argument;
            } else {
                return error.UnknownArgument;
            }
        }
        return options;
    }
};

/// The bins of the frame times' distribution: the last holds every frame
/// past twice the display's frame interval.
pub const histogram_bins = 21;

/// The most points the frame times' line is drawn with, each the slowest
/// frame of its stretch.
pub const most_frame_time_points = 600;

/// The most markers and missed frames the timeline's track shows.
pub const most_track_marks = 512;

/// The most zone boxes the timeline declares in a frame; those past it,
/// and those narrower than a unit, are counted beneath it.
pub const most_timeline_boxes = 1500;

const timeline_row_height = 18;
const least_view_ns = 10 * std.time.ns_per_us;

/// The viewer as `zui_app` runs an application on `config.Host`, drawn by
/// `config.Renderer` in `config.Text`'s fonts. Its memory is taken at
/// `initWith`, sized by the trace; nothing is allocated after it.
pub fn App(comptime config: Config) type {
    return struct {
        const Self = @This();

        pub const Host = config.Host;
        pub const Renderer = config.Renderer;
        pub const Text = text_file.Text(config.Text, Renderer);
        pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{
            .Text = Self.Text,
            .limits = .{ .max_elements = 8192, .max_render_commands = 16384, .max_text_bytes = 256 * 1024 },
        }));
        pub const Tokens = zui.design.Tokens(Ui, void);
        const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
        const services = zui_app.ServicesOf(Host);

        host: *Host,
        renderer: *Renderer,
        gpa: std.mem.Allocator,
        options: Options,
        model: Model,
        trace_name: []const u8,
        design: zui.design.Design,
        tokens: Tokens = .{},
        tokens_for: ?zui_design.Preferences = null,
        screen: Screen,
        selected_frame: u32 = 0,
        event_room: []Event,
        events: []Event,
        explained_frame: ?u32 = null,
        zone_order: []u16,
        zone_sort: zui_widgets_data.Sort = .{},
        function_order: []u16,
        function_sort: zui_widgets_data.Sort = .{},
        histogram: [histogram_bins]f32 = @splat(0),
        histogram_label_room: [histogram_bins][12]u8 = undefined,
        histogram_labels: [histogram_bins][]const u8 = undefined,
        frame_times: []f32,
        track_markers: []f64,
        track_ranges: []zui_widgets_views.TimeRange,
        view_start_ns: u64 = 0,
        view_span_ns: u64 = 1,
        playhead_seconds: f64 = 0,
        /// Past `most_timeline_boxes`, or too narrow to see, in the last timeline.
        timeline_boxes_not_drawn: u32 = 0,
        /// Opened between frames.
        finding_whose_source_to_open: ?usize = null,
        frames_drawn: u64 = 0,
        frames_on_screen: u32 = 0,
        diagnostics_ok: bool = true,
        /// Whether every frame of each screen was ok, for those shown.
        screens_ok: std.EnumArray(Screen, bool) = .initFill(true),
        screens_shown: std.EnumSet(Screen) = .initEmpty(),
        run_was_clean: bool = true,

        /// Without a target to hand it a trace, the viewer has nothing to
        /// show: a target calls `initWith`.
        pub fn init(_: *Self, _: zui_app.Start(Self)) !void {
            std.log.err("zui_profile_viewer: a target hands the viewer its trace through initWith", .{});
            return error.NoTrace;
        }

        /// Reads `input` into the model, and takes every buffer the viewer
        /// draws from.
        pub fn initWith(app: *Self, start: zui_app.Start(Self), input: Input, options: Options) !void {
            var model = try Model.load(start.gpa, input.trace, input.report);
            errdefer model.deinit();
            const gpa = start.gpa;
            const event_room = try gpa.alloc(Event, model.most_events_in_a_frame);
            errdefer gpa.free(event_room);
            const zone_order = try gpa.alloc(u16, model.report.zones.len);
            errdefer gpa.free(zone_order);
            const function_order = try gpa.alloc(u16, model.report.functions.len);
            errdefer gpa.free(function_order);
            const frame_times = try gpa.alloc(f32, @min(model.frames.len, most_frame_time_points));
            errdefer gpa.free(frame_times);
            const track_markers = try gpa.alloc(f64, @min(markCount(&model), most_track_marks));
            errdefer gpa.free(track_markers);
            const track_ranges = try gpa.alloc(zui_widgets_views.TimeRange, @min(missedCount(&model), most_track_marks));
            app.* = .{
                .host = start.host,
                .renderer = start.renderer,
                .gpa = gpa,
                .options = options,
                .model = model,
                .trace_name = input.trace_name,
                .design = designInFonts(zui_design.default, start.text.fonts),
                .screen = options.screen,
                .event_room = event_room,
                .events = event_room[0..0],
                .zone_order = zone_order,
                .function_order = function_order,
                .frame_times = frame_times,
                .track_markers = track_markers,
                .track_ranges = track_ranges,
            };
            for (app.zone_order, 0..) |*slot, index| slot.* = @intCast(index);
            for (app.function_order, 0..) |*slot, index| slot.* = @intCast(index);
            app.fillHistogram();
            app.fillFrameTimes();
            app.fillTrack();
            app.selectFrame(app.model.slowestFrame() orelse 0);
            if (options.frames_per_screen != null) app.screen = std.enums.values(Screen)[0];
        }

        /// `start`, a `zui_app.Start` of a target's application around
        /// this one, as this one's.
        pub fn startOf(start: anytype) zui_app.Start(Self) {
            return .{ .gpa = start.gpa, .io = start.io, .process = start.process, .host = start.host, .renderer = start.renderer, .text = start.text, .waker = start.waker, .windows = {} };
        }

        pub fn deinit(app: *Self) void {
            if (app.options.frame_limit != null or app.options.frames_per_screen != null) {
                app.run_was_clean = app.diagnosticsOk();
                std.log.info("drew {d} frames, diagnostics ok: {}", .{ app.frames_drawn, app.diagnosticsOk() });
            }
            app.gpa.free(app.track_ranges);
            app.gpa.free(app.track_markers);
            app.gpa.free(app.frame_times);
            app.gpa.free(app.function_order);
            app.gpa.free(app.zone_order);
            app.gpa.free(app.event_room);
            app.model.deinit();
        }

        /// Whether the run, once it has ended, was clean: true without a
        /// frame limit.
        pub fn runWasClean(app: *const Self) bool {
            return app.run_was_clean;
        }

        /// True when every frame drawn reported no trouble.
        pub fn diagnosticsOk(app: *const Self) bool {
            return app.diagnostics_ok;
        }

        /// Shows frame `number` in the frame's detail and the timeline.
        pub fn selectFrame(app: *Self, number: u32) void {
            if (app.model.frames.len == 0) return;
            app.selected_frame = @min(number, @as(u32, @intCast(app.model.frames.len - 1)));
            const frame = app.model.frames[app.selected_frame];
            app.events = app.model.explainFrame(app.selected_frame, app.event_room);
            app.explained_frame = app.selected_frame;
            const length = @max(frame.end - frame.begin, least_view_ns);
            app.view_start_ns = frame.begin -| length / 2;
            app.view_span_ns = length * 2;
            app.playhead_seconds = nanosecondsToSeconds(app.view_start_ns);
        }

        /// Shows `screen`.
        pub fn show(app: *Self, screen: Screen) void {
            app.screen = screen;
            app.frames_on_screen = 0;
        }

        pub fn zuiDeclare(app: *Self, ui: *Ui) void {
            if (app.options.frame_limit != null or app.options.frames_per_screen != null) ui.requestFrame();
            app.resolveTokens(ui);
            const widgets: Widgets = .{ .skin = .{ .tokens = &app.tokens } };
            ui.open(.{
                .id = .of("viewer"),
                .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(app.tokens.space(.l)), .child_gap = app.tokens.space(.m) },
                .decoration = .{ .background = app.color(.background) },
            });
            defer ui.close();
            app.declareHeader(ui, widgets);
            const labels: zui_widgets.TagLabels(Screen) = .{ .findings = "Findings", .timeline = "Timeline", .frame = "Frame", .frames = "Frame times", .zones = "Zones", .functions = "Functions", .limits = "Limits" };
            if (widgets.tabs(ui, .of("screens"), &app.screen, .{ .label = "Parts of the run", .labels = labels })) app.frames_on_screen = 0;
            ui.open(.{ .id = .of("screen"), .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = app.tokens.space(.s) }, .clip = .both });
            defer ui.close();
            switch (app.screen) {
                .findings => app.declareFindings(ui, widgets),
                .timeline => app.declareTimeline(ui, widgets),
                .frame => app.declareFrame(ui, widgets),
                .frames => app.declareFrameTimes(ui, widgets),
                .zones => app.declareZones(ui, widgets),
                .functions => app.declareFunctions(ui, widgets),
                .limits => app.declareLimits(ui, widgets),
            }
        }

        pub fn zuiObserve(app: *Self, _: *const Ui, frame: *const Ui.Frame) void {
            const ok = frame.diagnostics.ok();
            app.diagnostics_ok = app.diagnostics_ok and ok;
            app.screens_ok.set(app.screen, app.screens_ok.get(app.screen) and ok);
            app.screens_shown.insert(app.screen);
        }

        /// Counts the frame, steps through the screens with
        /// `--visit-every-screen`, closes the host at the frame limit, and
        /// hands the host a finding's source to open.
        pub fn zuiLoader(app: *Self, _: *const Ui, _: std.Io) void {
            app.frames_drawn += 1;
            app.frames_on_screen += 1;
            if (app.finding_whose_source_to_open) |index| {
                app.finding_whose_source_to_open = null;
                app.openFindingSource(index);
            }
            if (app.options.frames_per_screen) |per_screen| if (app.frames_on_screen >= per_screen) {
                std.log.info("{t}: {d} frames, diagnostics ok: {}", .{ app.screen, app.frames_on_screen, app.screens_ok.get(app.screen) });
                const next = @intFromEnum(app.screen) + 1;
                if (next == std.enums.values(Screen).len) return app.closeHost();
                app.show(@enumFromInt(next));
            };
            if (app.options.frame_limit) |limit| if (app.frames_drawn == limit) app.closeHost();
        }

        /// Ends the run after this frame, on a host that can close its window.
        pub fn closeHost(app: *Self) void {
            if (@hasDecl(Host, "close")) app.host.close() else std.log.err("zui_profile_viewer: {s} cannot close its window, so the run goes on", .{@typeName(Host)});
        }

        fn openFindingSource(app: *Self, index: usize) void {
            const location = app.model.report.findings[index].location;
            const file = location.file orelse return;
            if (!services.has_open_url) return;
            var buffer: [std.fs.max_path_bytes + 16]u8 = undefined;
            const url = std.fmt.bufPrint(&buffer, "file://{s}", .{file}) catch return;
            services.open_url.open(app.host, url) catch |err| std.log.err("zui_profile_viewer: could not open {s}: {t}", .{ url, err });
        }

        fn resolveTokens(app: *Self, ui: *const Ui) void {
            const preferences: zui_design.Preferences = .from(ui.environment(), .{});
            if (app.tokens_for) |resolved_for| if (std.meta.eql(resolved_for, preferences)) return;
            _ = zui_design.resolve(app.design, preferences, &app.tokens);
            app.tokens_for = preferences;
        }

        fn color(app: *const Self, role: zui.design.ColorRole) Ui.Color {
            return app.tokens.colors.get(.idle).get(role);
        }

        fn textStyle(app: *const Self, role: zui.design.TypeRole, color_role: zui.design.ColorRole) Ui.TextStyle {
            var style = app.tokens.text_styles.get(role);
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

        fn row(app: *const Self, ui: *Ui) void {
            ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow }, .child_gap = app.tokens.space(.m) } });
        }

        fn declareHeader(app: *Self, ui: *Ui, _: Widgets) void {
            const run = app.model.report.run;
            const frames = app.model.report.frames;
            var length_bytes: [32]u8 = undefined;
            app.print(ui, .title, .on_surface, "{s}{s}{s}{s}{s}{s}: {d} frames over {s}", .{
                if (run.application.len > 0) run.application else "the run",
                if (run.application.len > 0 and run.application_source != null) " (" else "",
                if (run.application.len > 0) run.application_source orelse "" else "",
                if (run.application.len > 0 and run.application_source != null) ")" else "",
                if (app.trace_name.len > 0) ", " else "",
                app.trace_name,
                frames.count,
                durationText(&length_bytes, app.model.duration_ns),
            });
            app.print(ui, .body, .on_surface_muted, "commit {s}{s}{s}{s}, {s}, {s}, {s}; {d} findings; drawn by {s}", .{
                run.commit orelse "unknown",
                if (run.commit_source != null) " (" else "",
                run.commit_source orelse "",
                if (run.commit_source != null) ")" else "",
                run.build_mode orelse "an unknown build mode",
                run.target,
                run.machine.cpu orelse "an unknown CPU",
                app.model.report.findings.len,
                config.renderer_name,
            });
            if (!run.steady) {
                app.row(ui);
                defer ui.close();
                app.print(ui, .body, .warning, "Not a steady machine:", .{});
                for (run.unsteady_reasons) |reason| app.print(ui, .body, .warning, "{s}", .{reason});
            }
            for (run.missing) |missing| app.print(ui, .body, .warning, "{s}", .{missing.reason});
            if (!app.model.complete) app.print(ui, .body, .warning, "the run ended before zui_profile.deinit: the trace holds what was written until then", .{});
        }

        fn declareFindings(app: *Self, ui: *Ui, widgets: Widgets) void {
            const findings = app.model.report.findings;
            if (findings.len == 0) {
                app.print(ui, .body, .on_surface_muted, "No findings: nothing in the run cost the UI thread enough to name.", .{});
                return;
            }
            const area = widgets.scrollArea(ui, .of("findings"), .{ .child_gap = app.tokens.space(.s), .label = "Findings" });
            defer area.end(ui);
            for (findings, 0..) |finding, index| {
                ui.open(.{
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = .all(app.tokens.space(.m)), .child_gap = app.tokens.space(.xs) },
                    .decoration = .{ .background = app.color(.surface_raised), .border = .{ .color = app.color(.outline_muted), .widths = .all(1) } },
                });
                defer ui.close();
                app.print(ui, .body_strong, .on_surface, "{d}. {s}", .{ finding.rank, finding.title });
                app.print(ui, .body, .on_surface_muted, "{s}: {d:.3} ms on the UI thread over {d} times, {d:.3} ms each; {d} frames missed; fixing it saves about {d:.3} ms", .{
                    finding.kind,
                    finding.cost.ui_thread_ms,
                    finding.cost.occurrences,
                    finding.cost.per_occurrence_ms,
                    finding.cost.frames_missed,
                    finding.cost.saving_estimate_ms,
                });
                app.row(ui);
                defer ui.close();
                var location_bytes: [256]u8 = undefined;
                const location = locationText(&location_bytes, finding.location);
                if (finding.location.file != null and services.has_open_url) {
                    if (widgets.button(ui, .indexed("finding.source", index), location, .{ .variant = .secondary, .size = .small })) app.finding_whose_source_to_open = index;
                } else {
                    app.print(ui, .code, .on_surface, "{s}", .{location});
                }
                if (finding.frames.len > 0) {
                    var label_bytes: [48]u8 = undefined;
                    const label = std.fmt.bufPrint(&label_bytes, "Frame {d}", .{finding.frames[0]}) catch "Frame";
                    if (widgets.button(ui, .indexed("finding.frame", index), label, .{ .variant = .secondary, .size = .small })) {
                        app.selectFrame(finding.frames[0]);
                        app.show(.frame);
                    }
                    if (finding.frames_count > 1) app.print(ui, .caption, .on_surface_muted, "and {d} more frames", .{finding.frames_count - 1});
                }
            }
        }

        fn declareFrameButtons(app: *Self, ui: *Ui, widgets: Widgets) void {
            app.row(ui);
            defer ui.close();
            const count = app.model.frames.len;
            if (widgets.button(ui, .of("frame.previous"), "Previous frame", .{ .variant = .secondary, .size = .small, .disabled = app.selected_frame == 0 })) app.selectFrame(app.selected_frame -| 1);
            if (widgets.button(ui, .of("frame.next"), "Next frame", .{ .variant = .secondary, .size = .small, .disabled = app.selected_frame + 1 >= count })) app.selectFrame(app.selected_frame + 1);
            if (widgets.button(ui, .of("frame.slowest"), "Slowest frame", .{ .variant = .secondary, .size = .small, .disabled = count == 0 })) app.selectFrame(app.model.slowestFrame() orelse 0);
        }

        fn declareTimeline(app: *Self, ui: *Ui, widgets: Widgets) void {
            const views = zui_widgets_views.of(widgets);
            {
                app.row(ui);
                defer ui.close();
                app.declareFrameButtons(ui, widgets);
                if (widgets.button(ui, .of("timeline.zoom_in"), "Zoom in", .{ .variant = .secondary, .size = .small })) app.zoomBy(0.5);
                if (widgets.button(ui, .of("timeline.zoom_out"), "Zoom out", .{ .variant = .secondary, .size = .small })) app.zoomBy(2);
                app.print(ui, .body, .on_surface_muted, "{d:.3} ms from {d:.3} s", .{ nanosecondsToMilliseconds(app.view_span_ns), nanosecondsToSeconds(app.view_start_ns) });
            }
            if (views.timeline(ui, .of("timeline.track"), &app.playhead_seconds, .{
                .duration = @max(nanosecondsToSeconds(app.model.duration_ns), 0.001),
                .markers = app.track_markers,
                .ranges = app.track_ranges,
                .label = "Where in the run",
            })) {
                app.view_start_ns = std.math.lossyCast(u64, app.playhead_seconds * std.time.ns_per_s);
            }
            app.print(ui, .caption, .on_surface_muted, "Marks are dots on the track, frames that missed their display frame are ranges on it.", .{});
            const area = widgets.scrollArea(ui, .of("timeline.threads"), .{ .child_gap = app.tokens.space(.s), .label = "Threads" });
            defer area.end(ui);
            const canvas_width = if (ui.rectOf(.indexed("timeline.canvas", 0))) |rect| rect.width else @as(f32, @floatFromInt(window_size[0])) - 2 * app.tokens.space(.l);
            var drawn: u32 = 0;
            app.timeline_boxes_not_drawn = 0;
            for (app.model.threads, 0..) |*thread, index| {
                if (thread.spans.len == 0 and thread.ios.len == 0 and thread.waits.len == 0 and thread.marks.len == 0) continue;
                var role_bytes: [32]u8 = undefined;
                app.print(ui, .label_strong, .on_surface, "{s}{s}{d}", .{ roleText(&role_bytes, thread.role), if (thread.os_id != null) ", thread " else "", thread.os_id orelse 0 });
                const levels: f32 = @floatFromInt(@as(u32, thread.levels) + 1);
                ui.open(.{
                    .id = .indexed("timeline.canvas", index),
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(levels * timeline_row_height) } },
                    .decoration = .{ .background = app.color(.surface_sunken) },
                    .clip = .both,
                });
                defer ui.close();
                drawn = app.declareSpans(ui, thread, canvas_width, drawn);
                drawn = app.declareLane(ui, thread, canvas_width, drawn, levels - 1);
            }
            if (app.timeline_boxes_not_drawn > 0) app.print(ui, .caption, .on_surface_muted, "{d} zones too narrow to see, or past the {d} drawn at once; zoom in to see them", .{ app.timeline_boxes_not_drawn, most_timeline_boxes });
        }

        /// Shows `factor` times the span the timeline shows, about its
        /// middle, from a hundredth of a millisecond to the whole run.
        pub fn zoomBy(app: *Self, factor: f64) void {
            const middle = app.view_start_ns + app.view_span_ns / 2;
            const span = std.math.clamp(std.math.lossyCast(u64, @as(f64, @floatFromInt(app.view_span_ns)) * factor), least_view_ns, @max(app.model.duration_ns, least_view_ns));
            app.view_span_ns = span;
            app.view_start_ns = middle -| span / 2;
            app.playhead_seconds = nanosecondsToSeconds(app.view_start_ns);
        }

        fn xOf(app: *const Self, instant: u64, width: f32) f32 {
            const offset = @as(f64, @floatFromInt(instant)) - @as(f64, @floatFromInt(app.view_start_ns));
            return @floatCast(std.math.clamp(offset / @as(f64, @floatFromInt(app.view_span_ns)), -1, 2) * width);
        }

        fn declareSpans(app: *Self, ui: *Ui, thread: *const model_file.Thread, width: f32, drawn_before: u32) u32 {
            var drawn = drawn_before;
            const view_end = app.view_start_ns + app.view_span_ns;
            var index = thread.firstSpanEndingAfter(app.view_start_ns);
            const label_style = app.textStyle(.caption, .on_accent_container);
            while (index < thread.spans.len and thread.spans[index].begin < view_end) : (index += 1) {
                const span = thread.spans[index];
                if (span.end <= app.view_start_ns) continue;
                const left = @max(app.xOf(span.begin, width), 0);
                const right = @min(app.xOf(span.end, width), width);
                if (right - left < 1 or drawn == most_timeline_boxes) {
                    app.timeline_boxes_not_drawn += 1;
                    continue;
                }
                drawn += 1;
                const kind = app.model.zone(span.zone).kind;
                const fill: zui.design.ColorRole = switch (kind) {
                    .application_zone => .secondary_container,
                    .collector => .surface_overlay,
                    else => .accent_container,
                };
                ui.open(.{
                    .floating = .{ .attach_to = .parent, .offset = .{ left, @as(f32, @floatFromInt(span.depth)) * timeline_row_height }, .z = 0, .capture = false, .clip = .target },
                    .layout = .{ .sizing = .{ .width = .fixed(right - left), .height = .fixed(timeline_row_height - 1) }, .padding = .{ .left = 2 } },
                    .decoration = .{ .background = app.color(fill), .border = .{ .color = app.color(if (span.cut) .danger else .outline_muted), .widths = .all(if (span.cut) 1 else 0) } },
                    .clip = .both,
                });
                if (right - left > 40) ui.text(app.model.zoneName(span.zone), label_style);
                ui.close();
            }
            return drawn;
        }

        fn declareLane(app: *Self, ui: *Ui, thread: *const model_file.Thread, width: f32, drawn_before: u32, level: f32) u32 {
            var drawn = drawn_before;
            const top = level * timeline_row_height;
            const view_end = app.view_start_ns + app.view_span_ns;
            for (thread.ios) |done| {
                if (done.end <= app.view_start_ns or done.begin >= view_end) continue;
                drawn = app.laneBox(ui, app.xOf(done.begin, width), app.xOf(done.end, width), width, top, .warning_container, drawn);
            }
            for (thread.waits) |waited| {
                if (waited.end <= app.view_start_ns or waited.begin >= view_end) continue;
                drawn = app.laneBox(ui, app.xOf(waited.begin, width), app.xOf(waited.end, width), width, top + timeline_row_height / 2, .danger_container, drawn);
            }
            for (thread.marks) |mark| {
                if (mark.at < app.view_start_ns or mark.at >= view_end) continue;
                const x = app.xOf(mark.at, width);
                drawn = app.laneBox(ui, x - 1, x + 2, width, top, .accent, drawn);
            }
            return drawn;
        }

        fn laneBox(app: *Self, ui: *Ui, left_x: f32, right_x: f32, width: f32, top: f32, fill: zui.design.ColorRole, drawn: u32) u32 {
            const left = @max(left_x, 0);
            const right = @min(@max(right_x, left + 1), width);
            if (drawn == most_timeline_boxes or right <= left) {
                app.timeline_boxes_not_drawn += 1;
                return drawn;
            }
            ui.box(.{
                .floating = .{ .attach_to = .parent, .offset = .{ left, top }, .z = 1, .capture = false, .clip = .target },
                .layout = .{ .sizing = .{ .width = .fixed(right - left), .height = .fixed(timeline_row_height / 2) } },
                .decoration = .{ .background = app.color(fill) },
            });
            return drawn + 1;
        }

        fn declareFrame(app: *Self, ui: *Ui, widgets: Widgets) void {
            if (app.model.frames.len == 0) {
                app.print(ui, .body, .on_surface_muted, "The trace holds no frame: no thread ran begin_frame.", .{});
                return;
            }
            const frame = app.model.frames[app.selected_frame];
            const budget_ms = app.model.report.frames.display_interval_ms;
            const work_ms = nanosecondsToMilliseconds(frame.work_ns);
            {
                app.row(ui);
                defer ui.close();
                app.print(ui, .title, if (work_ms > budget_ms) .danger else .on_surface, "Frame {d}: {d:.3} ms of work against {d:.3} ms{s}", .{ app.selected_frame, work_ms, budget_ms, if (work_ms > budget_ms) ", missed its display frame" else "" });
                app.declareFrameButtons(ui, widgets);
                if (widgets.button(ui, .of("frame.timeline"), "Show on the timeline", .{ .variant = .secondary, .size = .small })) app.show(.timeline);
            }
            const data = zui_widgets_data.of(widgets);
            const rows: EventRows = .{ .model = &app.model, .events = app.events, .frame = app.selected_frame, .frame_begin = frame.begin };
            _ = data.table(ui, .of("frame.events"), EventRow, rows, .{ .columns = &event_columns, .label = "What the frame did, in order" });
        }

        fn declareFrameTimes(app: *Self, ui: *Ui, widgets: Widgets) void {
            const frames = app.model.report.frames;
            const views = zui_widgets_views.of(widgets);
            app.print(ui, .title, .on_surface, "{d} frames against a display frame of {d:.3} ms: {d} missed", .{ frames.count, frames.display_interval_ms, frames.missed });
            app.print(ui, .body, .on_surface_muted, "median {d:.3} ms, 95th percentile {d:.3} ms, 99th {d:.3} ms, slowest {d:.3} ms", .{ frames.median_ms orelse 0, frames.p95_ms orelse 0, frames.p99_ms orelse 0, frames.max_ms orelse 0 });
            const series = [_]zui_widgets_views.Series{.{ .name = "Frames", .values = &app.histogram }};
            if (views.chart(ui, .of("frames.distribution"), &series, .{ .kind = .bar, .x_labels = &app.histogram_labels, .legend = false, .label = "Frames by their work in milliseconds; the last bar is past twice the display frame", .height = .fixed(260) })) |bin| {
                app.print(ui, .caption, .on_surface_muted, "{d} frames up to {s} ms", .{ @as(u64, @intFromFloat(app.histogram[bin])), app.histogram_labels[bin] });
            }
            app.print(ui, .label_strong, .on_surface, "Each frame's work over the run, the dashed line the display frame", .{});
            views.sparkline(ui, .of("frames.over_time"), app.frame_times, .{ .baseline = @floatCast(frames.display_interval_ms), .label = "Frame times in milliseconds", .height = 96 });
        }

        fn declareZones(app: *Self, ui: *Ui, widgets: Widgets) void {
            const data = zui_widgets_data.of(widgets);
            const rows: ZoneRows = .{ .zones = app.model.report.zones, .order = app.zone_order };
            const shown = data.table(ui, .of("zones"), report_file.Zone, rows, .{ .columns = &zone_columns, .sort = &app.zone_sort, .label = "Zones by total time" });
            if (shown.sorted) sortZones(app.model.report.zones, app.zone_order, app.zone_sort);
        }

        fn declareFunctions(app: *Self, ui: *Ui, widgets: Widgets) void {
            if (app.model.report.functions.len == 0) {
                app.print(ui, .body, .on_surface_muted, "No function was sampled: the run had no sampling.", .{});
                return;
            }
            const data = zui_widgets_data.of(widgets);
            const rows: FunctionRows = .{ .functions = app.model.report.functions, .order = app.function_order };
            const shown = data.table(ui, .of("functions"), report_file.Function, rows, .{ .columns = &function_columns, .sort = &app.function_sort, .label = "Functions by their samples" });
            if (shown.sorted) sortFunctions(app.model.report.functions, app.function_order, app.function_sort);
        }

        fn declareLimits(app: *Self, ui: *Ui, widgets: Widgets) void {
            app.print(ui, .body, .on_surface_muted, "Each limit's high-water mark against its value; past nine tenths it is near.", .{});
            const data = zui_widgets_data.of(widgets);
            _ = data.table(ui, .of("limits"), report_file.Limit, app.model.report.limits, .{ .columns = &limit_columns, .label = "Limits" });
        }

        fn fillHistogram(app: *Self) void {
            const budget_ns = app.model.report.frames.display_interval_ms * std.time.ns_per_ms;
            const bin_ns = 2 * budget_ns / (histogram_bins - 1);
            for (app.model.frames) |frame| {
                const bin = @min(@as(usize, @intFromFloat(@as(f64, @floatFromInt(frame.work_ns)) / bin_ns)), histogram_bins - 1);
                app.histogram[bin] += 1;
            }
            for (&app.histogram_labels, &app.histogram_label_room, 0..) |*label, *room, bin| {
                label.* = if (bin == histogram_bins - 1)
                    "more"
                else
                    std.fmt.bufPrint(room, "{d:.1}", .{@as(f64, @floatFromInt(bin + 1)) * bin_ns / std.time.ns_per_ms}) catch "?";
            }
        }

        fn fillFrameTimes(app: *Self) void {
            const frames = app.model.frames;
            for (app.frame_times, 0..) |*point, index| {
                const first = index * frames.len / app.frame_times.len;
                const last = @max(first + 1, (index + 1) * frames.len / app.frame_times.len);
                var slowest: u64 = 0;
                for (frames[first..last]) |frame| slowest = @max(slowest, frame.work_ns);
                point.* = @floatCast(nanosecondsToMilliseconds(slowest));
            }
        }

        fn fillTrack(app: *Self) void {
            var marks: usize = 0;
            for (app.model.threads) |thread| for (thread.marks) |mark| {
                if (marks == app.track_markers.len) break;
                app.track_markers[marks] = nanosecondsToSeconds(mark.at);
                marks += 1;
            };
            const budget_ns = app.model.report.frames.display_interval_ms * std.time.ns_per_ms;
            var ranges: usize = 0;
            for (app.model.frames) |frame| {
                if (@as(f64, @floatFromInt(frame.work_ns)) <= budget_ns) continue;
                if (ranges == app.track_ranges.len) break;
                app.track_ranges[ranges] = .{ .start = nanosecondsToSeconds(frame.begin), .end = nanosecondsToSeconds(frame.end) };
                ranges += 1;
            }
        }

        fn markCount(model: *const Model) usize {
            var count: usize = 0;
            for (model.threads) |thread| count += thread.marks.len;
            return count;
        }

        fn missedCount(model: *const Model) usize {
            const budget_ns = model.report.frames.display_interval_ms * std.time.ns_per_ms;
            var count: usize = 0;
            for (model.frames) |frame| count += @intFromBool(@as(f64, @floatFromInt(frame.work_ns)) > budget_ns);
            return count;
        }
    };
}

/// `design` set in `fonts`, a viewer `Text`'s `fonts`.
fn designInFonts(design: zui.design.Design, fonts: anytype) zui.design.Design {
    var result = design;
    result.type.fonts = .{ .regular = fontIndex(fonts.regular), .strong = fontIndex(fonts.bold), .monospace = fontIndex(fonts.mono) };
    return result;
}

fn fontIndex(font: anytype) u32 {
    return switch (@typeInfo(@TypeOf(font))) {
        .@"enum" => @intFromEnum(font),
        else => font,
    };
}

fn nanosecondsToSeconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_s;
}

fn nanosecondsToMilliseconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_ms;
}

/// `function` at `file:line`, or as much of it as the report knows.
fn locationText(buffer: []u8, location: report_file.SourceLocation) []const u8 {
    const file = location.file orelse return location.function;
    const line = knownLine(location) orelse return std.fmt.bufPrint(buffer, "{s} in {s}", .{ location.function, file }) catch location.function;
    return std.fmt.bufPrint(buffer, "{s} at {s}:{d}", .{ location.function, file, line }) catch location.function;
}

/// The location's line, which a limit or the collector, having none,
/// reports as 0.
fn knownLine(location: report_file.SourceLocation) ?u32 {
    const line = location.line orelse return null;
    return if (line == 0) null else line;
}

/// Seconds from one second, milliseconds below.
fn durationText(buffer: []u8, nanoseconds: u64) []const u8 {
    if (nanoseconds >= std.time.ns_per_s) return std.fmt.bufPrint(buffer, "{d:.1} s", .{nanosecondsToSeconds(nanoseconds)}) catch "";
    return std.fmt.bufPrint(buffer, "{d:.1} ms", .{nanosecondsToMilliseconds(nanoseconds)}) catch "";
}

fn roleText(buffer: []u8, role: model_file.Role) []const u8 {
    return switch (role) {
        .ui => "UI thread",
        .writer => "the collector's writer",
        .ring => |ring| std.fmt.bufPrint(buffer, "ring {d}", .{ring}) catch "a thread",
    };
}

/// The thread as `report.json` names it: `ui`, `writer` or its ring.
fn reportedThread(buffer: []u8, role: model_file.Role) []const u8 {
    return switch (role) {
        .ui => "ui",
        .writer => "writer",
        .ring => |ring| std.fmt.bufPrint(buffer, "{d}", .{ring}) catch "",
    };
}

/// The call site the report names for a wait on `role`'s thread in
/// `frame`, which the trace alone does not, its stack being addresses.
fn waitSite(report: *const Report, role: model_file.Role, frame: u32) ?report_file.Wait {
    var thread_bytes: [8]u8 = undefined;
    const thread = reportedThread(&thread_bytes, role);
    for (report.waits) |wait| {
        if (!std.mem.eql(u8, wait.thread, thread)) continue;
        if (std.mem.indexOfScalar(u32, wait.frames, frame) != null) return wait;
    }
    return null;
}

const Column = zui_widgets_data.Column;

/// One row of the frame's detail.
const EventRow = struct {
    model: *const Model,
    event: Event,
    frame: u32,
    frame_begin: u64,
};

const EventRows = struct {
    model: *const Model,
    events: []const Event,
    frame: u32,
    frame_begin: u64,

    pub fn count(rows: EventRows) usize {
        return rows.events.len;
    }

    pub fn row(rows: EventRows, index: usize) EventRow {
        return .{ .model = rows.model, .event = rows.events[index], .frame = rows.frame, .frame_begin = rows.frame_begin };
    }
};

const event_columns = [_]Column(EventRow){
    .{ .title = "At, ms", .text = eventAt, .width = 96, .numeric = true, .sortable = false },
    .{ .title = "Thread", .text = eventThread, .width = 180, .sortable = false },
    .{ .title = "What", .text = eventWhat, .sortable = false },
    .{ .title = "Took, ms", .text = eventTook, .width = 96, .numeric = true, .sortable = false },
    .{ .title = "Bytes", .text = eventBytes, .width = 112, .numeric = true, .sortable = false },
};

fn eventAt(row: *const EventRow, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.3}", .{nanosecondsToMilliseconds(row.event.at -| row.frame_begin)}) catch "";
}

fn eventThread(row: *const EventRow, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return roleText(buffer, row.model.threads[row.event.thread].role);
}

fn eventWhat(row: *const EventRow, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    const indent = @min(@as(usize, row.event.depth) * 2, 32);
    @memset(buffer[0..indent], ' ');
    const name = row.model.zoneName(row.event.zone);
    const rest = switch (row.event.kind) {
        .zone => std.fmt.bufPrint(buffer[indent..], "{s}", .{name}),
        .io => std.fmt.bufPrint(buffer[indent..], "I/O {s}", .{name}),
        .wait => if (waitSite(&row.model.report, row.model.threads[row.event.thread].role, row.frame)) |site|
            std.fmt.bufPrint(buffer[indent..], "waited in {s} for {s}", .{ site.location.function, site.waited_for orelse name })
        else
            std.fmt.bufPrint(buffer[indent..], "waited in {s}", .{name}),
        .mark => std.fmt.bufPrint(buffer[indent..], "mark \"{s}\"", .{name}),
    } catch return name;
    return buffer[0 .. indent + rest.len];
}

fn eventTook(row: *const EventRow, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    if (row.event.kind == .mark) return "";
    return std.fmt.bufPrint(buffer, "{d:.3}", .{nanosecondsToMilliseconds(row.event.duration)}) catch "";
}

fn eventBytes(row: *const EventRow, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    if (row.event.kind != .io or row.event.bytes == 0) return "";
    return std.fmt.bufPrint(buffer, "{d}", .{row.event.bytes}) catch "";
}

const ZoneRows = struct {
    zones: []const report_file.Zone,
    order: []const u16,

    pub fn count(rows: ZoneRows) usize {
        return rows.order.len;
    }

    pub fn row(rows: ZoneRows, index: usize) report_file.Zone {
        return rows.zones[rows.order[index]];
    }
};

/// The zone table's columns that sort: by time, by count and by misses.
const ZoneColumn = enum(usize) { name, thread, count, total, self, median, p95, max, misses };

const zone_columns = [_]Column(report_file.Zone){
    .{ .title = "Zone", .text = zoneName, .sortable = false },
    .{ .title = "Thread", .text = zoneThread, .width = 80, .sortable = false },
    .{ .title = "Calls", .text = zoneCount, .width = 88, .numeric = true },
    .{ .title = "Total, ms", .text = zoneTotal, .width = 96, .numeric = true },
    .{ .title = "Self, ms", .text = zoneSelf, .width = 96, .numeric = true },
    .{ .title = "Median, µs", .text = zoneMedian, .width = 104, .numeric = true, .sortable = false },
    .{ .title = "95th, µs", .text = zoneP95, .width = 96, .numeric = true, .sortable = false },
    .{ .title = "Slowest, µs", .text = zoneMax, .width = 104, .numeric = true, .sortable = false },
    .{ .title = "Misses/k instr.", .text = zoneMisses, .width = 128, .numeric = true },
};

fn zoneName(zone: *const report_file.Zone, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return zone.name;
}

fn zoneThread(zone: *const report_file.Zone, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return zone.thread;
}

fn zoneCount(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}", .{zone.count}) catch "";
}

fn zoneTotal(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.3}", .{zone.total_ms}) catch "";
}

fn zoneSelf(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.3}", .{zone.self_ms}) catch "";
}

fn zoneMedian(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1}", .{zone.median_us}) catch "";
}

fn zoneP95(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1}", .{zone.p95_us}) catch "";
}

fn zoneMax(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1}", .{zone.max_us}) catch "";
}

fn zoneMisses(zone: *const report_file.Zone, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    const misses = zone.missesPerKiloInstruction() orelse return "";
    return std.fmt.bufPrint(buffer, "{d:.2}", .{misses}) catch "";
}

/// Orders `order`, indices into `zones`, as `sort` says; by total time,
/// slowest first, when no column is chosen.
pub fn sortZones(zones: []const report_file.Zone, order: []u16, sort: zui_widgets_data.Sort) void {
    const Context = struct {
        zones: []const report_file.Zone,
        column: ZoneColumn,
        descending: bool,

        fn key(context: @This(), index: u16) f64 {
            const zone = context.zones[index];
            return switch (context.column) {
                .count => @floatFromInt(zone.count),
                .self => zone.self_ms,
                .misses => zone.missesPerKiloInstruction() orelse -1,
                else => zone.total_ms,
            };
        }

        fn lessThan(context: @This(), a: u16, b: u16) bool {
            const first = context.key(a);
            const second = context.key(b);
            return if (context.descending) first > second else first < second;
        }
    };
    const column: ZoneColumn = if (sort.column) |chosen| @enumFromInt(chosen) else .total;
    const descending = if (sort.column == null) true else sort.descending;
    std.sort.pdq(u16, order, Context{ .zones = zones, .column = column, .descending = descending }, Context.lessThan);
}

const FunctionRows = struct {
    functions: []const report_file.Function,
    order: []const u16,

    pub fn count(rows: FunctionRows) usize {
        return rows.order.len;
    }

    pub fn row(rows: FunctionRows, index: usize) report_file.Function {
        return rows.functions[rows.order[index]];
    }
};

const FunctionColumn = enum(usize) { function, location, samples, share, self_share, count };

const function_columns = [_]Column(report_file.Function){
    .{ .title = "Function", .text = functionName, .width = 240, .sortable = false },
    .{ .title = "Where", .text = functionLocation, .sortable = false },
    .{ .title = "Samples", .text = functionSamples, .width = 96, .numeric = true },
    .{ .title = "Share", .text = functionShare, .width = 88, .numeric = true },
    .{ .title = "Own share", .text = functionSelfShare, .width = 104, .numeric = true },
    .{ .title = "Calls", .text = functionCount, .width = 88, .numeric = true },
};

fn functionName(function: *const report_file.Function, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return function.location.function;
}

fn functionLocation(function: *const report_file.Function, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    const file = function.location.file orelse return "";
    const line = knownLine(function.location) orelse return file;
    return std.fmt.bufPrint(buffer, "{s}:{d}", .{ file, line }) catch file;
}

fn functionSamples(function: *const report_file.Function, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}", .{function.samples}) catch "";
}

fn functionShare(function: *const report_file.Function, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1}%", .{function.share * 100}) catch "";
}

fn functionSelfShare(function: *const report_file.Function, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1}%", .{function.self_share * 100}) catch "";
}

fn functionCount(function: *const report_file.Function, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    const calls = function.count orelse return "";
    return std.fmt.bufPrint(buffer, "{d}", .{calls}) catch "";
}

/// Orders `order`, indices into `functions`, as `sort` says.
pub fn sortFunctions(functions: []const report_file.Function, order: []u16, sort: zui_widgets_data.Sort) void {
    const Context = struct {
        functions: []const report_file.Function,
        column: FunctionColumn,
        descending: bool,

        fn key(context: @This(), index: u16) f64 {
            const function = context.functions[index];
            return switch (context.column) {
                .share => function.share,
                .self_share => function.self_share,
                .count => if (function.count) |calls| @floatFromInt(calls) else -1,
                else => @floatFromInt(function.samples),
            };
        }

        fn lessThan(context: @This(), a: u16, b: u16) bool {
            const first = context.key(a);
            const second = context.key(b);
            return if (context.descending) first > second else first < second;
        }
    };
    const column: FunctionColumn = if (sort.column) |chosen| @enumFromInt(chosen) else .samples;
    const descending = if (sort.column == null) true else sort.descending;
    std.sort.pdq(u16, order, Context{ .functions = functions, .column = column, .descending = descending }, Context.lessThan);
}

const limit_columns = [_]Column(report_file.Limit){
    .{ .title = "Limit", .text = limitName, .sortable = false },
    .{ .title = "Of", .text = limitOwner, .width = 112, .sortable = false },
    .{ .title = "Value", .text = limitValue, .width = 112, .numeric = true, .sortable = false },
    .{ .title = "High water", .text = limitHighWater, .width = 112, .numeric = true, .sortable = false },
    .{ .title = "Used", .text = limitUsed, .width = 88, .numeric = true, .sortable = false },
    .{ .title = "In frame", .text = limitFrame, .width = 88, .numeric = true, .sortable = false },
    .{ .title = "Dropped", .text = limitDropped, .width = 96, .numeric = true, .sortable = false },
};

fn limitName(limit: *const report_file.Limit, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return limit.name;
}

fn limitOwner(limit: *const report_file.Limit, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return limit.owner;
}

fn limitValue(limit: *const report_file.Limit, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}", .{limit.value}) catch "";
}

fn limitHighWater(limit: *const report_file.Limit, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}", .{limit.high_water}) catch "";
}

fn limitUsed(limit: *const report_file.Limit, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    const high_water_share = limit.highWaterShare();
    return std.fmt.bufPrint(buffer, "{d:.0}%{s}", .{ high_water_share * 100, if (high_water_share >= 0.9) ", near" else "" }) catch "";
}

fn limitFrame(limit: *const report_file.Limit, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    const frame = limit.frame orelse return "";
    return std.fmt.bufPrint(buffer, "{d}", .{frame}) catch "";
}

fn limitDropped(limit: *const report_file.Limit, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}", .{limit.dropped}) catch "";
}
