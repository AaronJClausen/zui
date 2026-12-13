//! Berthline's shell: a title bar, the training banner, a rail of pages in
//! sections, the page with its header, and a status bar whose performance
//! readout opens the performance panel.

const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const shared = @import("shared.zig");
const messages_module = @import("messages.zig");
const Messages = messages_module.Messages;
const port_feed = @import("port_feed.zig");
const port_model = port_feed.port;
const captain_portal = @import("screens/captain_portal.zig");
const Screen = shared.Screen;
const Perf = shared.Perf;
const FrameReason = @import("perf.zig").FrameReason;

const rail_least_width = 236;
const rail_most_width = 360;
const title_bar_height = 48;
const caption_button_width = 46;
const caption_glyph_side = 10;
/// A caption glyph's line, drawn as an icon is, which no border width thins.
const caption_glyph_stroke = 1;
const loop_dot_side = 8;
/// The performance panel's counters scroll in no less than this, however
/// short the window.
const performance_panel_least_room = 120;
/// What the panel takes around its counters above the readout: its title,
/// its padding, its gap to the readout and the window's margin.
const performance_panel_chrome = 120;
const strip_sparkline_height = 28;
const shortcut_keys_width = 190;
const tide_widest_capacity = 32;
const frame_step_link_width = 12;
const wave_height = 28;
const wave_bars = 24;

const port_time_ahead_of_utc = std.time.s_per_hour;
const seconds_per_day = std.time.s_per_day;
const port_names = [_][]const u8{ "Port of Saltmere", "Brennock" };
/// The scenario each of `port_names` loads.
const port_scenario_indices = [port_names.len]u8{ scenarioIndex(&port_model.scenarios.spring_tides), scenarioIndex(&port_model.scenarios.quiet_sunday) };
const scenario_names = names: {
    var names: [port_model.scenarios.all.len][]const u8 = undefined;
    for (port_model.scenarios.all, &names) |scenario, *name| name.* = scenario.name;
    break :names names;
};
const compass_points = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };

const ids = zui.ids(.{
    "root",
    "title_bar",
    "port",
    "search",
    "clock",
    "tide",
    "wind",
    "notifications",
    "notifications.count",
    "notifications.panel",
    "account",
    "account.avatar",
    "account.menu",
    "minimize",
    "maximize",
    "close",
    "banner",
    "banner.scenario",
    "rail",
    "rail.scroll",
    "rail.screens",
    "stage",
    "page_header",
    "view_options",
    "view_options.panel",
    "palette",
    "shortcuts",
    "sign_out",
    "sign_out.stay",
    "about",
    "about.wave",
    "about.close",
    "toasts",
    "strip",
    "status_bar",
    "status.connection",
    "status.vessels",
    "status.grid",
    "status.diagnostics",
    "status.telemetry_paused",
    "performance",
    "performance.loop",
    "performance.frame_time",
    "performance.frame_rate",
    "performance.panel",
    "performance.scroll",
    "watch",
    "watch.close",
    "watch.compare",
    "watch.clock",
    "watch.tide",
    "watch.wind",
    "watch.arrival",
    "watch.grid",
    "watch.frames",
});

/// The id of the area every screen lays out in.
pub const stage_id = ids.stage;
/// The id of the rail's `navigationList` of screens; its row for a screen
/// is `rail_screens_id.indexedChild("item", RailRows(kit).rowOf(screen))`.
pub const rail_screens_id = ids.@"rail.screens";
/// The id of the tour's outermost element.
pub const root_id = ids.root;
/// The id of the rail of pages along the window's leading side.
pub const rail_id = ids.rail;
/// The id of the title bar along the top of the window.
pub const title_bar_id = ids.title_bar;
/// The id of the training environment's banner below the title bar.
pub const banner_id = ids.banner;
/// The id of the title bar's search box, which opens the command palette.
pub const search_id = ids.search;
/// The id of the command palette, which the search box and Ctrl+K open.
pub const palette_id = ids.palette;
/// The id of the title bar's port clock, tide and wind readouts.
pub const port_readout_ids = [_]zui.Id{ ids.clock, ids.tide, ids.wind };
/// The id of the button around the user's avatar, which opens the account
/// menu, `account_menu_id`.
pub const account_id = ids.account;
pub const account_menu_id = ids.@"account.menu";
/// The id of the dialog listing every keyboard shortcut.
pub const shortcuts_dialog_id = ids.shortcuts;
/// The id of the dialog *Sign out* opens.
pub const sign_out_dialog_id = ids.sign_out;
/// The id of the *About zui* dialog, which the account menu, the command
/// palette and Settings › About open.
pub const about_dialog_id = ids.about;
/// The wave in *About zui*: three clicks show Sea state 9 where the
/// renderer draws transforms.
pub const about_wave_id = ids.@"about.wave";
/// How many clicks on the wave show Sea state 9.
pub const wave_clicks_to_make_waves = 3;
/// What, typed into the command palette, offers Sea state 9.
pub const make_waves_query = "make waves";
/// The id of the page header's button that opens the screen's own
/// toggles, in the popover `view_options_panel_id`.
pub const view_options_id = ids.view_options;
pub const view_options_panel_id = ids.@"view_options.panel";
/// The id of the strip of the last frames, docked above the status bar.
pub const strip_id = ids.strip;
/// The id of the status bar along the bottom of every screen.
pub const status_bar_id = ids.status_bar;
/// The status bar's amber warning, shown while the last frame's
/// `Diagnostics` are not ok, which opens the performance panel.
pub const diagnostics_warning_id = ids.@"status.diagnostics";
/// The status bar's port readouts: the connection, the vessels tracked and
/// the grid's load.
pub const port_status_ids = [_]zui.Id{ ids.@"status.connection", ids.@"status.vessels", ids.@"status.grid" };
/// The id of the banner's *Scenario* dropdown, which restarts the model.
pub const scenario_dropdown_id = ids.@"banner.scenario";
/// The id of the title bar's port switcher.
pub const port_switcher_id = ids.port;
/// The id of the status bar's performance readout, which opens the
/// performance panel. Its readouts are `performance_readout_ids`.
pub const performance_readout_id = ids.performance;
/// The readouts in the performance readout: the loop's state, the last
/// frame's time and the frames of the last second.
pub const performance_readout_ids = [_]zui.Id{ ids.@"performance.loop", ids.@"performance.frame_time", ids.@"performance.frame_rate" };
/// The id of the performance panel's `popover`; its panel is
/// `performance_panel_id.child("panel")`.
pub const performance_panel_id = ids.@"performance.panel";
/// The id of the performance panel's `scrollArea`, which holds its counters.
pub const performance_counters_id = ids.@"performance.scroll";

/// The watch's pinned `popover` above the status bar; its panel is
/// `watch_id.child("panel")`.
pub const watch_id = ids.watch;
pub const watch_close_id = ids.@"watch.close";
/// The watch's *Compare* toggle, which declares a frame at every refresh.
pub const watch_compare_id = ids.@"watch.compare";
/// The watch's readouts: the port clock, the tide, the wind, the next
/// arrival's countdown and the grid's load.
pub const watch_readout_ids = [_]zui.Id{ ids.@"watch.clock", ids.@"watch.tide", ids.@"watch.wind", ids.@"watch.arrival", ids.@"watch.grid" };

/// The frames declared in each of the last 60 seconds of the tour's
/// clock, as the watch counts them.
pub const FramesPerMinute = struct {
    per_second: [60]u32 = @splat(0),
    /// The whole second the newest count is of.
    second: u64 = 0,

    pub fn count(frames: *FramesPerMinute, seconds: f64) void {
        const now: u64 = @intFromFloat(@max(0, @floor(seconds)));
        if (now >= frames.second + frames.per_second.len) {
            frames.per_second = @splat(0);
        } else {
            var cleared = frames.second + 1;
            while (cleared <= now) : (cleared += 1) frames.per_second[slotOf(cleared)] = 0;
        }
        frames.second = @max(frames.second, now);
        frames.per_second[slotOf(now)] += 1;
    }

    fn slotOf(second: u64) usize {
        return @intCast(second % 60);
    }

    pub fn total(frames: *const FramesPerMinute) u32 {
        var sum: u32 = 0;
        for (frames.per_second) |counted| sum += counted;
        return sum;
    }
};

/// What a custom title bar's caption button asks of the window, for
/// whoever holds the host.
pub const WindowRequest = enum { minimize, toggle_maximized, close };

/// The keys that reach `screen`, as the rail and the command palette
/// show them: Ctrl+, for Settings, F1 for the Handbook, a digit for the
/// first ten.
pub fn ShortcutOf(comptime kit: type) type {
    return struct {
        pub fn of(comptime screen: Screen) []const u8 {
            if (screen == .settings) return "Ctrl+,";
            if (screen == .handbook) return "F1";
            return if (kit.shortcutDigit(screen)) |digit| std.fmt.comptimePrint("Ctrl+{d}", .{digit}) else "";
        }
    };
}

/// The tour's state and its declaration of a frame, through `kit`, a
/// `Kit`. Whoever runs it hands it the frames: `zui_tour.App` through
/// `zui_app`, or a test or a worker that begins and ends them itself.
pub fn Tour(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const shortcut = ShortcutOf(kit);
    const SettingsSection = @import("screens/settings.zig").Using(kit).Section;
    const Command = zui_widgets_data.Command;

    const Screens = struct {
        dashboard: ScreenOf(.dashboard, "Dashboard", @import("screens/dashboard.zig")),
        schedule: ScreenOf(.schedule, "Schedule", @import("screens/schedule.zig")),
        harbour_map: ScreenOf(.harbour_map, "HarbourMap", @import("screens/harbour_map.zig")),
        vessels: ScreenOf(.vessels, "Vessels", @import("screens/vessels.zig")),
        manifests: ScreenOf(.manifests, "Manifests", @import("screens/manifests.zig")),
        inspections: ScreenOf(.inspections, "Inspections", @import("screens/inspections.zig")),
        cargo_flow: ScreenOf(.cargo_flow, "CargoFlow", @import("screens/cargo_flow.zig")),
        telemetry: ScreenOf(.telemetry, "Telemetry", @import("screens/telemetry.zig")),
        incidents: ScreenOf(.incidents, "Incidents", @import("screens/incidents.zig")),
        settings: ScreenOf(.settings, "SettingsPage", @import("screens/settings.zig")),
        handbook: ScreenOf(.handbook, "Handbook", @import("screens/handbook.zig")),
        clickable_chaos: ScreenOf(.clickable_chaos, "ClickableChaos", @import("screens/clickable_chaos.zig")),
        /// Both of the captain portal's pages, which share her vessel and her draft.
        captain_portal: ScreenOf(.request_berth, "CaptainPortal", @import("screens/captain_portal.zig")),

        /// `void` for a screen the renderer is not offered, so it costs nothing.
        fn ScreenOf(comptime screen: Screen, comptime name: []const u8, comptime file: type) type {
            return if (kit.offers(screen)) @field(file.Using(kit), name) else void;
        }
    };

    const ShellCommand = enum { live_mode, performance_panel, keyboard_shortcuts, about_zui };

    const palette_screens = listedPages(kit);
    const command_count = palette_screens.len + @typeInfo(ShellCommand).@"enum".fields.len;

    return struct {
        const Self = @This();

        io: std.Io,
        sources: shared.Sources = .{},
        port_feed: port_feed.PortFeed = undefined,
        /// This frame's snapshot, read as the frame began.
        port_snapshot: *const port_feed.Snapshot = undefined,
        telemetry_frames_unread: u64 = std.math.maxInt(u64),
        /// A scenario to start the model on after this frame.
        pending_scenario_index: ?u8 = null,
        screens: Screens,
        current: Screen = kit.offered_screens[0],
        requested_screen: ?Screen = null,
        perf: Perf = .{},
        environment_changes: shared.EnvironmentQueue = .{},
        wakes: std.atomic.Value(u32) = .init(0),
        /// The tour's messages, in the language the environment's locale
        /// names.
        messages: Messages = undefined,
        messages_memory: [messages_module.memory_bytes]u8 = undefined,
        /// The host's waker, which a producer's wake is passed on to.
        host_waker: ?zui.Waker = null,
        started_at: zui.Instant,
        fonts: kit.Fonts,
        /// The tour's fonts of each face, which every design is set in.
        typefaces: zui.design.Typefaces = .initFill(null),
        /// Set in `typefaces` from `init` on.
        appearance: kit.AppearanceState = kit.appearance_offered,
        /// The environment as the host reported it, the system's, which
        /// the tour's own environment changes do not reach. Dark until a
        /// host reports a theme, so the tour opens dark where none does.
        system_environment: zui.Environment = .{ .theme = .dark },
        settings: shared.Settings = .{},
        /// The role the rail last showed the pages of.
        shown_role: shared.Role = .harbourmaster,
        /// Berth requests filed this session, and how many of them the
        /// harbourmaster had when the notifications were last open.
        requests_filed: u32 = 0,
        requests_seen: u32 = 0,
        /// The serial of the vessel whose request was filed last, or 0.
        latest_request_serial: u32 = 0,

        zoom: f32 = 1,
        /// Refreshes the status bar once a second through `requestFrameAt`,
        /// so an idle tour still shows its counters moving.
        heartbeat: bool = true,
        /// Declares a frame at every display refresh, to watch the costs live.
        live: bool = false,
        /// The performance panel, which the status bar's readout and Ctrl+I
        /// open and close.
        performance_open: bool = false,
        shown_port_index: usize = 0,
        palette_open: bool = false,
        palette_query_bytes: [64]u8 = undefined,
        palette_query: zui_widgets.EditableText = undefined,
        notifications_open: bool = false,
        account_menu_open: bool = false,
        shortcuts_open: bool = false,
        sign_out_open: bool = false,
        about_open: bool = false,
        /// The command palette chose *About zui*, which opens once the
        /// palette has given the focus back.
        open_about_after_palette: bool = false,
        /// Clicks on About zui's wave since it opened.
        wave_clicks: u8 = 0,
        /// The page Escape on Sea state 9 goes back to.
        screen_before_easter_egg: Screen = kit.offered_screens[0],
        view_options_open: bool = false,
        /// Dismissed for the rest of the session.
        banner_dismissed: bool = false,
        /// The watch, a panel pinned above the status bar where the tour
        /// opens no window of its own.
        watch_open: bool = false,
        /// Declares a frame at every refresh while the watch is open, as a
        /// game loop would.
        watch_compare: bool = false,
        watch_frames: FramesPerMinute = .{},
        toast_storage: [4]zui_widgets.ToastEntry = undefined,
        toasts: zui_widgets.ToastQueue = undefined,
        /// What a caption button asked of the window in this frame, for
        /// whoever holds the host to do and clear.
        window_request: ?WindowRequest = null,
        /// What the pages asked of the host's clipboard and file dialogs,
        /// for whoever holds the host to call.
        host_services: shared.host_services.HostServices = .{},
        /// `zui_debug`'s panel over the tour, which F12 toggles.
        zui_debug_open: bool = false,
        zui_debug_inspector: kit.Inspector = if (kit.Inspector == void) {} else .{},
        /// Advances to the next screen every this many zui frames, for smoke tests.
        cycle_every: ?u32 = null,
        frames_on_screen: u32 = 0,

        /// `fonts` are the ids `kit.Text.init` gave the tour's typefaces.
        /// The tour stays where it is from here on.
        pub fn init(tour: *Self, io: std.Io, started_at: zui.Instant, fonts: kit.Fonts) void {
            tour.* = .{ .io = io, .started_at = started_at, .fonts = fonts, .screens = undefined, .typefaces = kit.typefacesOf(fonts) };
            tour.appearance.typefaces = &tour.typefaces;
            tour.messages = messages_module.initIn(&tour.messages_memory);
            tour.settings.init();
            tour.port_feed.init(io, .{ .snapshot = &tour.sources.port_snapshot, .events = &tour.sources.port_events, .telemetry = &tour.sources.port_telemetry }, port_scenario_indices[0]);
            tour.port_snapshot = &tour.port_feed.stand_in;
            tour.palette_query = .init(&tour.palette_query_bytes, "");
            tour.toasts = .init(&tour.toast_storage);
            inline for (@typeInfo(Screens).@"struct".fields) |field| {
                if (field.type != void) @field(tour.screens, field.name) = .{};
                if (comptime hasHook(field.type, "init")) @field(tour.screens, field.name).init();
            }
        }

        /// Shows the tour in the language `tag` names, now and against the
        /// host's locale: the same locale is also asked for as an environment
        /// change, which the messages follow after any the host reported.
        pub fn chooseLanguage(tour: *Self, tag: []const u8) void {
            tour.messages.select(tag);
            tour.environment_changes.push(.{ .locale = zui.Locale.parse(tag) catch .default });
        }

        /// Keeps the environment the host reports in `events`, before the
        /// tour's own changes are appended to them, and follows each change
        /// of reduced motion the user fixed with the user's value, since
        /// core reads it from the environment.
        pub fn followSystem(tour: *Self, events: []const zui.Event) void {
            for (events) |event| switch (event) {
                .environment => |change| {
                    tour.system_environment.apply(change);
                    if (change == .reduced_motion) {
                        tour.appearance.system_reduced_motion = change.reduced_motion;
                        if (tour.appearance.choices.reduced_motion) |fixed| tour.environment_changes.push(.{ .reduced_motion = fixed });
                    }
                },
                else => {},
            };
        }

        /// Stops every producer, so the sources outlive them.
        pub fn deinit(tour: *Self) void {
            tour.port_feed.deinit();
            inline for (@typeInfo(Screens).@"struct".fields) |field| {
                if (comptime hasHook(field.type, "deinit")) @field(tour.screens, field.name).deinit(tour.io);
            }
        }

        /// Shows `screen`, or the first in the rail if this renderer is not
        /// offered it.
        pub fn show(tour: *Self, screen: Screen) void {
            tour.current = if (std.mem.indexOfScalar(Screen, kit.offered_screens, screen) != null) screen else kit.offered_screens[0];
            tour.frames_on_screen = 0;
            tour.view_options_open = false;
        }

        /// Opens the watch: the port clock, the tide, the wind, the next
        /// arrival and the grid, in a panel pinned above the status bar.
        pub fn openWatch(tour: *Self) void {
            if (!tour.watch_open) tour.watch_frames = .{};
            tour.watch_open = true;
        }

        /// Opens the *About zui* dialog.
        pub fn openAbout(tour: *Self) void {
            tour.about_open = true;
            tour.wave_clicks = 0;
        }

        /// Shows Sea state 9 where the renderer draws transforms, until
        /// Escape goes back to the page shown now; elsewhere, nothing.
        pub fn makeWaves(tour: *Self) void {
            if (comptime !kit.offers(.clickable_chaos)) return;
            if (tour.current != .clickable_chaos) tour.screen_before_easter_egg = tour.current;
            tour.about_open = false;
            tour.requested_screen = .clickable_chaos;
        }

        /// Shows the Settings page, at `section` when one is given.
        pub fn openSettings(tour: *Self, section: ?SettingsSection) void {
            if (section) |shown| tour.screens.settings.section = shown;
            tour.requested_screen = .settings;
        }

        pub fn setZoom(tour: *Self, zoom: f32) void {
            tour.zoom = std.math.clamp(@round(zoom * 10) / 10, 0.5, 2);
        }

        pub fn waker(tour: *Self) zui.Waker {
            return .{ .context = tour, .wakeFn = countWake };
        }

        /// Counts each wake, and passes it on to the host, which sleeps
        /// between frames; a headless test has none to wake.
        fn countWake(context: *anyopaque) void {
            const tour: *Self = @ptrCast(@alignCast(context));
            _ = tour.wakes.fetchAdd(1, .monotonic);
            if (tour.host_waker) |host_waker| host_waker.wake();
        }

        fn shell(tour: *Self, ui: *const Ui) Shell {
            const seconds: f64 = ui.now().secondsSince(tour.started_at);
            const followed = tour.appearance.follow(&kit.fittedEnvironment(&tour.system_environment));
            if (followed.pass_on) |change| tour.environment_changes.push(change);
            return .init(&tour.messages, tour.io, seconds, tour.fonts, &tour.appearance, tour.settings.units, tour.settings.stress, &tour.perf, tour.port_feed.viewOf(tour.port_snapshot, tour.telemetry_frames_unread), &tour.sources, tour.waker(), &tour.environment_changes, &tour.requested_screen, &tour.host_services);
        }

        /// The color the tour's page is drawn on, for a renderer to clear
        /// to; valid once a frame has been declared.
        pub fn background(tour: *const Self) zui.Color {
            return tour.appearance.tokens.colors.get(.idle).get(.background);
        }

        pub fn declare(tour: *Self, ui: *Ui) void {
            tour.messages.follow(ui.environment());
            tour.readPort(ui);
            tour.receiveHostReplies(ui);
            var frame_shell = tour.shell(ui);
            tour.followRole();
            tour.countRequests(&frame_shell);
            tour.handleShortcuts(ui);

            ui.open(.{ .id = ids.root, .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .mirrored = tour.messages.mirrored() }, .decoration = .{ .background = frame_shell.colors.get(.background) } });
            tour.titleBar(ui, &frame_shell);
            tour.roleStrip(ui, &frame_shell);
            tour.trainingBanner(ui, &frame_shell);
            {
                ui.open(.{ .layout = .{ .sizing = .grow_both } });
                defer ui.close();
                tour.rail(ui, &frame_shell);
                // Scrolling, not just clipping: a scrolled axis does not pass its
                // content's minimum size up, so a screen too wide for a small
                // window scrolls instead of pushing the title bar off screen. Not
                // vertically: along a scrolled main axis zui never shrinks
                // children, so the screens' own scroll containers would stop
                // fitting the window.
                ui.open(.{
                    .id = ids.stage,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(16), .child_gap = 12 },
                    .scroll = .{ .horizontal = true, .vertical = false },
                });
                tour.pageHeader(ui, &frame_shell);
                tour.declareScreen(ui, &frame_shell);
                ui.close();
            }
            if (tour.settings.performance_readout == .status_bar_and_strip) tour.strip(ui, &frame_shell);
            tour.statusBar(ui, &frame_shell);
            tour.overlays(ui, &frame_shell);
            tour.watch(ui, &frame_shell);
            if (comptime kit.offers(.harbour_map)) if (tour.current == .harbour_map) tour.screens.harbour_map.declareStressRings(ui, &frame_shell);
            ui.close();
            if (kit.Inspector != void and tour.zui_debug_open) tour.zui_debug_inspector.declare(ui);

            if (tour.live or (tour.watch_open and tour.watch_compare)) ui.requestFrame();
            tour.port_feed.followHeartbeat(if (tour.heartbeat) tour.started_at else null);
            if (tour.port_feed.nextChangeAt(ui.now())) |change| ui.requestFrameAt(change);
            if (tour.heartbeat) {
                const next_second = @floor(frame_shell.seconds) + 1;
                ui.requestFrameAt(tour.started_at.addSeconds(next_second));
            }
            tour.advanceCycle();
            if (tour.requested_screen) |screen| {
                tour.show(screen);
                tour.requested_screen = null;
                ui.requestFrame();
            }
        }

        /// Copies what `zui_debug`'s panel shows out of `frame`, while it is open.
        pub fn observe(tour: *Self, ui: *const Ui, frame: *const Ui.Frame) void {
            if (kit.Inspector == void or !tour.zui_debug_open) return;
            tour.zui_debug_inspector.observe(frame, if (ui.primaryPointer()) |pointer| pointer.position else null);
        }

        /// This frame's snapshot and the model's events since the frame before.
        fn readPort(tour: *Self, ui: *Ui) void {
            tour.telemetry_frames_unread = ui.framesSinceRead(.port_telemetry);
            const view = tour.port_feed.view(ui.source(.port_snapshot), ui.source(.port_events).items(), tour.telemetry_frames_unread);
            tour.port_snapshot = view.snapshot;
        }

        /// Hands each of the host's answers to the page that asked.
        fn receiveHostReplies(tour: *Self, ui: *Ui) void {
            var replies = ui.source(.host_replies).items();
            while (replies.next()) |reply| {
                const request = shared.host_services.Request.of(reply.request) orelse continue;
                switch (request) {
                    .copy_imo => if (comptime kit.offers(.vessels)) tour.screens.vessels.receiveHostReply(&tour.messages, reply),
                    .copy_summary, .copy_report, .save_report => if (comptime kit.offers(.dashboard)) tour.screens.dashboard.receiveHostReply(&tour.messages, request, reply),
                    .open_manifest => if (comptime kit.offers(.manifests)) tour.screens.manifests.receiveHostReply(&tour.messages, reply),
                }
            }
        }

        /// Starts the model on a scenario after this frame; the port
        /// switcher and the banner's *Scenario* dropdown ask for it.
        pub fn restartPort(tour: *Self, scenario_index: u8) void {
            tour.pending_scenario_index = scenario_index;
        }

        /// The loaders: start what this frame asked for, stop what it
        /// stopped reading, and keep the model stepping.
        pub fn afterFrame(tour: *Self, ui: *const Ui) void {
            tour.port_feed.followTelemetryDemand(tour.waker(), ui.framesSinceRead(.port_telemetry));
            if (tour.pending_scenario_index) |scenario_index| {
                tour.pending_scenario_index = null;
                tour.port_feed.restart(scenario_index);
                tour.waker().wake();
            }
            tour.port_feed.keepStepping(tour.waker(), ui.now());
            const frame_shell = tour.shell(ui);
            inline for (@typeInfo(Screens).@"struct".fields) |field| {
                if (comptime hasHook(field.type, "afterFrame")) @field(tour.screens, field.name).afterFrame(ui, &frame_shell);
            }
        }

        fn advanceCycle(tour: *Self) void {
            const cycle_every = tour.cycle_every orelse return;
            tour.live = true;
            tour.frames_on_screen += 1;
            if (tour.frames_on_screen < cycle_every) return;
            tour.requested_screen = offeredAfter(tour.current, 1);
        }

        /// The page `steps` places further along the pages a list shows,
        /// wrapping around, past the easter egg.
        fn pageAfter(screen: Screen, steps: isize) Screen {
            const count: isize = @intCast(palette_screens.len);
            const position: isize = @intCast(std.mem.indexOfScalar(Screen, palette_screens, screen) orelse 0);
            return palette_screens[@intCast(@mod(position + steps, count))];
        }

        /// The screen `steps` places further along `kit.offered_screens`, wrapping
        /// around.
        fn offeredAfter(screen: Screen, steps: isize) Screen {
            const count: isize = @intCast(kit.offered_screens.len);
            const position: isize = @intCast(kit.positionOf(screen));
            return kit.offered_screens[@intCast(@mod(position + steps, count))];
        }

        fn declareScreen(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            switch (tour.current) {
                .dashboard => tour.screens.dashboard.declare(ui, frame_shell, tour),
                .vessels => tour.screens.vessels.declare(ui, frame_shell, tour),
                .settings => tour.screens.settings.declare(ui, frame_shell, tour),
                .request_berth => tour.screens.captain_portal.declareRequest(ui, frame_shell),
                .voyage_plan => tour.screens.captain_portal.declareVoyagePlan(ui, frame_shell),
                inline else => |screen| if (comptime kit.offers(screen)) @field(tour.screens, @tagName(screen)).declare(ui, frame_shell) else unreachable,
            }
        }

        fn handleShortcuts(tour: *Self, ui: *Ui) void {
            const control: zui.Modifiers = .{ .control = true };
            const digit_keys = [_]zui.Key{ .digit_1, .digit_2, .digit_3, .digit_4, .digit_5, .digit_6, .digit_7, .digit_8, .digit_9, .digit_0 };
            for (digit_keys[0..@min(digit_keys.len, kit.offered_screens.len)], kit.offered_screens[0..@min(digit_keys.len, kit.offered_screens.len)]) |key, screen| {
                if (ui.chordPressed(.{ .key = key, .modifiers = control })) tour.requested_screen = screen;
            }
            if (ui.chordPressed(.{ .key = .page_down, .modifiers = control })) tour.requested_screen = pageAfter(tour.current, 1);
            if (ui.chordPressed(.{ .key = .page_up, .modifiers = control })) tour.requested_screen = pageAfter(tour.current, -1);
            if (ui.chordPressed(.{ .key = .f1 })) tour.requested_screen = .handbook;
            const overlay_open = tour.palette_open or tour.view_options_open or tour.performance_open or tour.about_open;
            if (tour.current == .clickable_chaos and !overlay_open and ui.chordPressed(.{ .key = .escape })) tour.requested_screen = tour.screen_before_easter_egg;
            if (ui.chordPressed(.{ .key = .equals, .modifiers = control })) tour.setZoom(tour.zoom + 0.1);
            if (ui.chordPressed(.{ .key = .minus, .modifiers = control })) tour.setZoom(tour.zoom - 0.1);
            if (ui.chordPressed(.{ .key = .i, .modifiers = control })) tour.performance_open = !tour.performance_open;
            if (ui.chordPressed(.{ .key = .l, .modifiers = control })) tour.live = !tour.live;
            if (ui.chordPressed(.{ .key = .k, .modifiers = control })) tour.palette_open = true;
            if (ui.chordPressed(.{ .key = .comma, .modifiers = control })) tour.openSettings(null);
            if (kit.Inspector != void and ui.chordPressed(.{ .key = .f12 })) {
                tour.zui_debug_open = !tour.zui_debug_open;
                // The panel stays empty until a frame it observed is followed by another.
                ui.requestFrame();
            }
        }

        /// Berthline's wordmark, the port switcher, the search box, the port's
        /// clock, tide and wind, the notifications and the account menu, and
        /// the caption buttons where the tour draws the window's title bar.
        fn titleBar(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const colors = frame_shell.colors;
            const widgets = frame_shell.widgets;
            const custom = ui.environment().custom_title_bar;
            ui.open(.{
                .id = ids.title_bar,
                .chrome = if (custom) .title_bar else null,
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(title_bar_height) }, .padding = .{ .left = 16, .right = if (custom) 0 else 16 }, .child_gap = 12, .child_alignment = .{ .y = .center } },
                .decoration = .{ .background = colors.get(.surface_chrome), .border = .{ .color = colors.get(.outline_muted), .widths = .{ .bottom = frame_shell.tokens.outline_width } } },
            });
            defer ui.close();
            ui.text("Berthline", .{ .size = 18 * frame_shell.text_scale, .font = frame_shell.fonts.bold, .color = colors.get(.on_surface) });
            if (widgets.dropdown(ui, ids.port, &tour.shown_port_index, &port_names, .{ .label = frame_shell.message(.title_port_label, .{}) })) tour.restartPort(port_scenario_indices[tour.shown_port_index]);
            if (widgets.button(ui, ids.search, frame_shell.message(.title_search_button, .{}), .{ .variant = .secondary, .leading_icon = .search, .width = .grow })) tour.palette_open = true;
            portReadouts(ui, frame_shell);
            tour.notificationsBell(ui, frame_shell);
            tour.accountMenu(ui, frame_shell);
            if (custom) tour.captionButtons(ui, frame_shell);
        }

        /// The port clock, then the tide and the wind, from the model's
        /// snapshot, each in a slot of its own width.
        fn portReadouts(ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const units = frame_shell.units;
            const snapshot = frame_shell.port.snapshot;
            ui.open(.{ .layout = .{ .child_gap = 14, .child_alignment = .{ .y = .center } } });
            defer ui.close();

            const shown = switch (units.clock) {
                .port_time => snapshot.timeOfDay(),
                .utc => snapshot.timeOfDay() + seconds_per_day - port_time_ahead_of_utc,
            } % seconds_per_day;
            const hour = shown / std.time.s_per_hour;
            const minute = shown / std.time.s_per_min % 60;
            const zone = if (units.clock == .utc) "UTC" else "";
            const clock_label = frame_shell.message(.clock_label, .{});
            switch (units.hours) {
                .twenty_four => widgets.readout(ui, ids.clock, .{ .widest = "88:88", .unit = zone, .label = clock_label }, "{d:0>2}:{d:0>2}", .{ hour, minute }),
                .twelve => widgets.readout(ui, ids.clock, .{ .widest = "88:88 PM", .unit = zone, .label = clock_label }, "{d}:{d:0>2} {s}", .{ if (hour % 12 == 0) 12 else hour % 12, minute, if (hour < 12) "AM" else "PM" }),
            }

            const tide_millimetres: f32 = @floatFromInt(snapshot.tide_millimetres);
            const tide_word = if (snapshot.tide_rising) frame_shell.message(.tide_flood, .{}) else frame_shell.message(.tide_ebb, .{});
            var widest_tide_bytes: [tide_widest_capacity]u8 = undefined;
            const tide: kit.Widgets.ReadoutOptions = .{ .widest = widestTide(ui, frame_shell, &widest_tide_bytes), .unit = if (units.depth == .metres) "m" else "ft", .label = frame_shell.message(.tide_label, .{}) };
            widgets.readout(ui, ids.tide, tide, "{s} {d:.1}", .{ tide_word, tide_millimetres / if (units.depth == .metres) @as(f32, 1000) else 304.8 });

            const weather = snapshot.weather;
            const knots = @as(f32, @floatFromInt(weather.wind_deciknots)) / 10;
            const speed = if (units.speed == .knots) knots else knots * 1.852;
            const widest_wind = comptime .{ "NE 888", "SE 888", "SW 888", "NW 888" };
            widgets.readout(ui, ids.wind, .{ .widest = widestOf(ui, widgets, &widest_wind), .unit = if (units.speed == .knots) "kn" else "km/h", .overflow = frame_shell.message(.wind_high, .{}), .label = frame_shell.message(.wind_label, .{}) }, "{s} {d:.0}", .{ compass_points[(@as(u32, weather.direction_degrees) + 22) / 45 % compass_points.len], speed });
        }

        fn notificationsBell(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            ui.open(.{ .layout = .{ .child_gap = 4, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            const notifications_label = frame_shell.message(.notifications_label, .{});
            _ = widgets.button(ui, ids.notifications, frame_shell.message(.notifications_button, .{}), .{ .variant = .tertiary, .size = .small });
            widgets.badgeCount(ui, ids.@"notifications.count", tour.unseenRequests(), .{ .label = notifications_label });
            if (widgets.popover(ui, ids.@"notifications.panel", ids.notifications, &tour.notifications_open, .{ .label = notifications_label })) |panel| {
                widgets.labelWith(ui, notifications_label, .{ .role = .title });
                tour.requestNotice(ui, frame_shell);
                panel.end(ui);
            }
            if (tour.notifications_open and tour.settings.profile.role == .harbourmaster) tour.requests_seen = tour.requests_filed;
        }

        fn requestNotice(tour: *const Self, ui: *Ui, frame_shell: *const Shell) void {
            const vessel = frame_shell.port.snapshot.vesselBySerial(tour.latest_request_serial) orelse return frame_shell.label(ui, .body, frame_shell.message(.notifications_nothing_new, .{}));
            var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
            frame_shell.label(ui, .body, frame_shell.message(.notifications_request, .{ .vessel = messages_module.textOf(vessel.name, &name_bytes) }));
            frame_shell.label(ui, .caption, frame_shell.message(.notifications_counts, .{ .unseen = tour.unseenRequests(), .session = tour.requests_filed }));
        }

        /// The user's initials, opening a menu of their profile, the role,
        /// Settings, the shortcuts, About zui and signing out.
        fn accountMenu(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const profile = &tour.settings.profile;
            const focus_shown = ui.focused(ids.account) and ui.focusVisible();
            ui.open(.{
                .id = ids.account,
                .interactive = true,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = frame_shell.message(.account_label, .{}), .state = .{ .expanded = tour.account_menu_open } },
                .layout = .{ .padding = .all(2) },
                .decoration = .{ .corner_radius = .all(title_bar_height / 2), .border = if (focus_shown) .{ .color = frame_shell.tokens.colors.get(.focused).get(.focus), .widths = .all(frame_shell.tokens.focus_ring_width) } else null },
            });
            const name = profile.name.slice();
            widgets.avatar(ui, ids.@"account.avatar", .{ .name = if (name.len == 0) "?" else name, .size = .small });
            ui.close();
            const opened = widgets.menu(ui, ids.@"account.menu", ids.account, &tour.account_menu_open, .{ .label = frame_shell.message(.account_label, .{}) }) orelse return;
            defer opened.end(ui);
            opened.section(ui, messages_module.roleNameOf(frame_shell.messages, profile.role));
            if (opened.item(ui, frame_shell.message(.account_profile, .{}), .{})) tour.openSettings(.profile);
            const switched_role: shared.Role = switch (profile.role) {
                .harbourmaster => .captain,
                .captain => .harbourmaster,
            };
            if (opened.item(ui, if (switched_role == .captain) frame_shell.message(.account_switch_to_captain, .{}) else frame_shell.message(.switch_to_harbourmaster, .{}), .{})) profile.role = switched_role;
            if (opened.item(ui, frame_shell.message(.settings_title, .{}), .{ .shortcut = "Ctrl+," })) tour.openSettings(null);
            if (opened.item(ui, frame_shell.message(.shortcuts_title, .{}), .{})) tour.shortcuts_open = true;
            opened.separator(ui);
            if (opened.item(ui, frame_shell.message(.about_title, .{}), .{})) tour.openAbout();
            if (opened.item(ui, frame_shell.message(.account_sign_out, .{}), .{})) tour.sign_out_open = true;
        }

        fn captionButtons(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const maximized = ui.environment().window_state == .maximized;
            if (captionButton(ui, frame_shell, ids.minimize, .minimize_button, frame_shell.message(.caption_minimize, .{}), false)) tour.window_request = .minimize;
            if (captionButton(ui, frame_shell, ids.maximize, .maximize_button, if (maximized) frame_shell.message(.caption_restore, .{}) else frame_shell.message(.caption_maximize, .{}), maximized)) tour.window_request = .toggle_maximized;
            if (captionButton(ui, frame_shell, ids.close, .close_button, frame_shell.message(.close_button, .{}), false)) tour.window_request = .close;
        }

        /// True for the keyboard's click or an assistive technology's
        /// invoke. A pointer's press on a caption button is the host's,
        /// which works the button and ends the press without a click.
        fn captionButton(ui: *Ui, frame_shell: *const Shell, id: zui.Id, kind: zui.ChromeKind, label: []const u8, restoring: bool) bool {
            const colors = frame_shell.colors;
            const state = ui.widgetState(id);
            const focus_shown = ui.focused(id) and ui.focusVisible();
            ui.open(.{
                .id = id,
                .chrome = kind,
                .interactive = true,
                .focusable = true,
                .semantics = .{ .role = .button, .label = label },
                .decoration = .{
                    .background = switch (state) {
                        .hovered, .pressed => if (kind == .close_button) colors.get(.danger) else colors.get(.secondary_container),
                        else => null,
                    },
                    .border = if (focus_shown) .{ .color = frame_shell.tokens.colors.get(.focused).get(.focus), .widths = .all(frame_shell.tokens.focus_ring_width) } else null,
                },
                .layout = .{ .sizing = .{ .width = .fixed(caption_button_width), .height = .grow }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            defer ui.close();
            const glyph = if (kind == .close_button and (state == .hovered or state == .pressed)) colors.get(.on_danger) else colors.get(.on_surface);
            switch (kind) {
                .minimize_button => ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(caption_glyph_side), .height = .fixed(caption_glyph_stroke) } }, .decoration = .{ .background = glyph } }),
                .maximize_button => ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(caption_glyph_side), .height = .fixed(caption_glyph_side) } }, .decoration = .{ .border = .{ .color = glyph, .widths = .all(caption_glyph_stroke) }, .corner_radius = .all(if (restoring) 3 else 1) } }),
                else => frame_shell.labelColored(ui, .body, glyph, "X"),
            }
            return ui.clicked(id);
        }

        /// What the simulator runs and at which speed, with a *Scenario*
        /// dropdown beside its close button that starts the model again on
        /// another. The dropdown floats, so the banner keeps its height.
        fn trainingBanner(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            if (tour.banner_dismissed) return;
            const widgets = frame_shell.widgets;
            const snapshot = frame_shell.port.snapshot;
            const message = frame_shell.message(.banner_message, .{ .speed = snapshot.speed.describe(), .scenario = snapshot.scenario().name });
            const shown = widgets.banner(ui, ids.banner, .{ .message = message, .dismissible = true });
            if (shown.dismissed) {
                tour.banner_dismissed = true;
                return;
            }
            ui.open(.{
                .floating = .{ .attach_to = .{ .element = ids.banner.child("close") }, .anchor = .center_right, .attach_point = .center_left, .offset = .{ -12, 0 } },
                .layout = .{ .child_gap = 8, .child_alignment = .{ .y = .center } },
            });
            defer ui.close();
            const scenario_label = frame_shell.message(.banner_scenario_label, .{});
            frame_shell.labelColored(ui, .caption, frame_shell.colors.get(.on_accent_container), scenario_label);
            var chosen: usize = snapshot.scenario_index;
            if (widgets.dropdown(ui, ids.@"banner.scenario", &chosen, &scenario_names, .{ .label = scenario_label })) tour.restartPort(@intCast(chosen));
        }

        /// The page's title and tagline, and the button that opens its own
        /// toggles when it has any.
        fn pageHeader(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            ui.open(.{ .id = ids.page_header, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            frame_shell.label(ui, .heading, messages_module.titleOf(frame_shell.messages, tour.current));
            frame_shell.label(ui, .caption, messages_module.taglineOf(frame_shell.messages, tour.current));
            frame_shell.spacer(ui);
            if (!screenHasMenuToggles(tour.current)) return;
            const view_options_label = frame_shell.message(.view_options_label, .{});
            _ = widgets.button(ui, ids.view_options, view_options_label, .{ .variant = .secondary, .size = .small });
            const panel = widgets.popover(ui, ids.@"view_options.panel", ids.view_options, &tour.view_options_open, .{ .label = view_options_label }) orelse return;
            defer panel.end(ui);
            tour.declareScreenMenuToggles(ui, frame_shell);
        }

        /// The open screen's own toggles, from its `declareMenuToggles`.
        fn declareScreenMenuToggles(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            switch (tour.current) {
                .request_berth, .voyage_plan => {},
                inline else => |screen| if (comptime hasHook(@FieldType(Screens, @tagName(screen)), "declareMenuToggles")) {
                    @field(tour.screens, @tagName(screen)).declareMenuToggles(ui, frame_shell);
                },
            }
        }

        fn screenHasMenuToggles(screen: Screen) bool {
            return switch (screen) {
                .request_berth, .voyage_plan => false,
                inline else => |named| comptime hasHook(@FieldType(Screens, @tagName(named)), "declareMenuToggles"),
            };
        }

        fn rail(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const colors = frame_shell.colors;
            ui.open(.{
                .id = ids.rail,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fitBetween(rail_least_width, rail_most_width), .height = .grow } },
                .decoration = .{ .background = colors.get(.surface_chrome), .border = .{ .color = colors.get(.outline_muted), .widths = .{ .right = frame_shell.tokens.outline_width } } },
            });
            defer ui.close();
            const area = frame_shell.widgets.scrollArea(ui, ids.@"rail.scroll", .{ .padding = .all(10), .child_gap = 4, .label = frame_shell.message(.rail_label, .{}) });
            defer area.end(ui);

            switch (tour.settings.profile.role) {
                inline else => |role| tour.railList(ui, frame_shell, RailRowsFor(kit, role)),
            }
        }

        fn railList(tour: *Self, ui: *Ui, frame_shell: *const Shell, comptime rows: type) void {
            var selected = rows.findRow(tour.current) orelse rows.screens.len;
            const items = rows.itemsIn(frame_shell.messages);
            if (frame_shell.widgets.navigationList(ui, rail_screens_id, &items, &selected, .{ .label = frame_shell.message(.rail_label, .{}) })) {
                tour.requested_screen = rows.screens[selected];
            }
        }

        /// Opens the first page of a role switched to, unless the new
        /// role's rail lists the page shown.
        fn followRole(tour: *Self) void {
            const role = tour.settings.profile.role;
            if (role == tour.shown_role) return;
            tour.shown_role = role;
            switch (role) {
                inline else => |switched| {
                    const rows = RailRowsFor(kit, switched);
                    if (rows.findRow(tour.current) == null) tour.requested_screen = rows.screens[0];
                },
            }
        }

        /// While the captain's portal shows: which role and vessel, and the
        /// way back to the harbourmaster's pages.
        fn roleStrip(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            if (tour.settings.profile.role != .captain) return;
            const colors = frame_shell.colors;
            ui.open(.{
                .id = captain_portal.role_strip_id,
                .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(16, 2), .child_gap = 10, .child_alignment = .{ .y = .center } },
                .decoration = .{ .background = colors.get(.surface_chrome), .border = .{ .color = colors.get(.outline_muted), .widths = .{ .bottom = frame_shell.tokens.outline_width } } },
            });
            defer ui.close();
            ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(3), .height = .fixed(16) } }, .decoration = .{ .background = colors.get(.accent), .corner_radius = .all(1.5) } });
            if (captain_portal.captainVessel(frame_shell.port.snapshot)) |vessel| {
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                frame_shell.label(ui, .body, frame_shell.message(.role_strip_vessel, .{ .vessel = messages_module.textOf(vessel.name, &name_bytes) }));
            } else frame_shell.label(ui, .body, frame_shell.message(.section_captain, .{}));
            if (frame_shell.widgets.button(ui, captain_portal.role_strip_switch_id, frame_shell.message(.switch_to_harbourmaster, .{}), .{ .variant = .tertiary, .size = .small })) tour.settings.profile.role = .harbourmaster;
        }

        /// Counts this frame's berth requests for the notifications bell.
        fn countRequests(tour: *Self, frame_shell: *const Shell) void {
            for (frame_shell.port.events) |event| {
                if (event.kind != .request_filed) continue;
                tour.requests_filed += 1;
                tour.latest_request_serial = event.vessel;
            }
        }

        /// The berth requests filed since the harbourmaster last opened the
        /// notifications, which the bell counts.
        pub fn unseenRequests(tour: *const Self) u32 {
            return tour.requests_filed - tour.requests_seen;
        }

        /// The performance panel's sparkline and the last frame's costs,
        /// docked above the status bar.
        fn strip(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const colors = frame_shell.colors;
            const latest = tour.perf.latest();
            ui.open(.{
                .id = ids.strip,
                .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(16, 4), .child_gap = 16, .child_alignment = .{ .y = .center } },
                .decoration = .{ .background = colors.get(.surface_chrome), .border = .{ .color = colors.get(.outline_muted), .widths = .{ .top = frame_shell.tokens.outline_width } } },
            });
            defer ui.close();
            sparkline(ui, frame_shell, &tour.perf, strip_sparkline_height);
            const microseconds: kit.Widgets.ReadoutOptions = .{ .widest = "99999.9", .unit = "us", .overflow = "99999+" };
            stripStat(ui, frame_shell, "declare", microseconds, "{d:.1}", .{latest.declare_us});
            stripStat(ui, frame_shell, "layout+emit", microseconds, "{d:.1}", .{latest.end_frame_us});
            const count: kit.Widgets.ReadoutOptions = .{ .widest = "99999", .overflow = "9999+" };
            stripStat(ui, frame_shell, "elements", count, "{d}", .{latest.elements});
            stripStat(ui, frame_shell, "commands", count, "{d}", .{latest.commands});
        }

        fn stripStat(ui: *Ui, frame_shell: *const Shell, comptime name: []const u8, options: kit.Widgets.ReadoutOptions, comptime format: []const u8, arguments: anytype) void {
            ui.open(.{ .layout = .{ .child_gap = 6, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            frame_shell.label(ui, .caption, name);
            frame_shell.widgets.readout(ui, .of("strip." ++ name), options, format, arguments);
        }

        /// The bar along the bottom of every screen: the port's connection,
        /// vessels and grid, and how the frames stand, on its leading side,
        /// and at its trailing end the performance readout, which opens the
        /// performance panel, unless Settings hides it.
        fn statusBar(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const data = kit.zui_widgets_data.of(frame_shell.widgets);
            data.statusBar(ui, ids.status_bar, .{ .label = frame_shell.message(.status_label, .{}) });
            defer ui.close();
            portStatus(ui, frame_shell);
            const diagnostics = tour.perf.diagnostics;
            if (diagnostics.ok()) {
                data.statusText(ui, frame_shell.message(.status_diagnostics_ok, .{}));
            } else {
                const count = diagnostics.exceeded.count() + diagnostics.duplicate_ids + diagnostics.refused_publishes;
                const text = frame_shell.message(.status_diagnostics_problems, .{ .count = @as(u32, @intCast(count)) });
                if (diagnosticsWarning(ui, frame_shell, text)) tour.performance_open = true;
            }
            frame_shell.spacer(ui);
            if (tour.settings.performance_readout != .hidden) tour.performanceReadout(ui, frame_shell);
            tour.performancePanel(ui, frame_shell);
        }

        /// The status bar's warning that the last frame dropped or refused
        /// something, in amber; a click or Enter opens the performance
        /// panel, which lists what.
        fn diagnosticsWarning(ui: *Ui, frame_shell: *const Shell, text: []const u8) bool {
            const colors = frame_shell.colors;
            const focus_shown = ui.focused(ids.@"status.diagnostics") and ui.focusVisible();
            ui.open(.{
                .id = ids.@"status.diagnostics",
                .interactive = true,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = text },
                .layout = .{ .padding = .symmetric(8, 1), .child_alignment = .{ .y = .center } },
                .decoration = .{
                    .background = shared.Emphasis.warning.container(colors),
                    .border = if (focus_shown) .{ .color = frame_shell.tokens.colors.get(.focused).get(.focus), .widths = .all(frame_shell.tokens.focus_ring_width) } else .{ .color = shared.Emphasis.warning.fill(colors), .widths = .all(frame_shell.tokens.state_outline_width) },
                    .corner_radius = .all(4),
                },
            });
            frame_shell.labelColored(ui, .caption, shared.Emphasis.warning.onContainer(colors), text);
            ui.close();
            return ui.clicked(ids.@"status.diagnostics");
        }

        /// "● Connected · 41 vessels tracked · grid 72%", each number in a
        /// readout, then a feed no page reads, which the model stopped
        /// publishing.
        fn portStatus(ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const data = kit.zui_widgets_data.of(widgets);
            const snapshot = frame_shell.port.snapshot;
            const connected = frame_shell.message(.status_connected, .{});
            ui.open(.{ .id = ids.@"status.connection", .semantics = .{ .role = .status, .label = connected }, .layout = .{ .child_gap = 6, .child_alignment = .{ .y = .center } } });
            ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(loop_dot_side), .height = .fixed(loop_dot_side) } }, .decoration = .{ .background = frame_shell.colors.get(.success), .corner_radius = .all(loop_dot_side / 2) } });
            data.statusText(ui, connected);
            ui.close();
            data.statusText(ui, "·");
            const vessels_label = frame_shell.message(.status_vessels_label, .{});
            const tracked: kit.Widgets.ReadoutOptions = if (frame_shell.stress.extra_vessels == 0) .{ .widest = "99", .overflow = "99+", .label = vessels_label } else .{ .widest = "9999", .overflow = "9999+", .label = vessels_label };
            widgets.readout(ui, ids.@"status.vessels", tracked, "{d}", .{snapshot.vessel_count + frame_shell.stress.extra_vessels});
            data.statusText(ui, frame_shell.message(.status_vessels_tracked, .{}));
            data.statusText(ui, "·");
            data.statusText(ui, frame_shell.message(.status_grid, .{}));
            widgets.readout(ui, ids.@"status.grid", .{ .widest = "100", .unit = "%", .overflow = "999+", .label = frame_shell.message(.status_grid_load, .{}) }, "{d}", .{snapshot.gridPercent()});
            if (frame_shell.port.telemetry_paused) {
                ui.open(.{ .id = ids.@"status.telemetry_paused", .scroll = .{ .horizontal = true, .vertical = false } });
                defer ui.close();
                data.statusText(ui, frame_shell.message(.status_telemetry_paused, .{}));
            }
        }

        /// What floats over the page: the command palette, the dialogs the
        /// account menu opens and the toasts.
        fn overlays(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const open_about_after_palette = tour.open_about_after_palette;
            tour.open_about_after_palette = false;
            const making_waves = kit.offers(.clickable_chaos) and std.ascii.eqlIgnoreCase(std.mem.trim(u8, tour.palette_query.slice(), " "), make_waves_query);
            const make_waves_commands = [_]Command{.{ .label = frame_shell.message(.palette_make_waves, .{}), .group = frame_shell.message(.clickable_chaos_title, .{}) }};
            var command_room: [command_count]Command = undefined;
            const listed: []const Command = if (making_waves) &make_waves_commands else paletteCommands(frame_shell.messages, &command_room);
            if (kit.zui_widgets_data.of(widgets).commandPalette(ui, ids.palette, &tour.palette_open, listed, .{ .query = &tour.palette_query, .placeholder = frame_shell.message(.palette_placeholder, .{}), .label = frame_shell.message(.palette_label, .{}) })) |index| {
                if (making_waves) tour.makeWaves() else tour.runCommand(index);
            }
            if (open_about_after_palette) tour.openAbout();
            tour.aboutDialog(ui, frame_shell);

            if (widgets.dialog(ui, ids.shortcuts, &tour.shortcuts_open, .{ .title = frame_shell.message(.shortcuts_title, .{}) })) |dialog| {
                shortcutRow(ui, frame_shell, "Ctrl+K", frame_shell.message(.shortcut_search, .{}));
                shortcutRow(ui, frame_shell, "Ctrl+,", frame_shell.message(.settings_title, .{}));
                shortcutRow(ui, frame_shell, "F1", frame_shell.message(.shortcut_handbook, .{}));
                shortcutRow(ui, frame_shell, frame_shell.message(.shortcut_digits_keys, .{}), frame_shell.message(.shortcut_digits, .{}));
                shortcutRow(ui, frame_shell, "Ctrl+PgUp / Ctrl+PgDn", frame_shell.message(.shortcut_neighbour_pages, .{}));
                shortcutRow(ui, frame_shell, "Ctrl+= / Ctrl+-", frame_shell.message(.shortcut_zoom, .{}));
                shortcutRow(ui, frame_shell, "Ctrl+I", frame_shell.message(.shortcut_performance_panel, .{}));
                shortcutRow(ui, frame_shell, "Ctrl+L", frame_shell.message(.live_mode, .{}));
                if (kit.Inspector != void) shortcutRow(ui, frame_shell, "F12", frame_shell.message(.shortcut_inspector, .{}));
                dialog.end(ui);
            }

            if (widgets.dialog(ui, ids.sign_out, &tour.sign_out_open, .{
                .title = frame_shell.message(.sign_out_title, .{}),
                .description = frame_shell.message(.sign_out_description, .{}),
                .initial_focus = ids.@"sign_out.stay",
            })) |dialog| {
                dialog.actions(ui);
                if (widgets.button(ui, ids.@"sign_out.stay", frame_shell.message(.sign_out_stay, .{}), .{})) tour.sign_out_open = false;
                ui.close();
                dialog.end(ui);
            }

            _ = widgets.toasts(ui, ids.toasts, &tour.toasts);
        }

        /// One row of the shortcuts dialog: the keys, then what they do.
        fn shortcutRow(ui: *Ui, frame_shell: *const Shell, keys: []const u8, action: []const u8) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12 } });
            defer ui.close();
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(shortcut_keys_width) } } });
            ui.text(keys, frame_shell.style(.body, frame_shell.colors.get(.on_surface)));
            ui.close();
            frame_shell.label(ui, .body, action);
        }

        /// The palette's commands in the language shown: the pages, then
        /// what a `ShellCommand` runs.
        fn paletteCommands(messages: *Messages, room: *[command_count]Command) []const Command {
            const pages = messages.text(.palette_group_pages, .{});
            inline for (palette_screens, 0..) |screen, index| {
                room[index] = .{ .label = messages_module.titleOf(messages, screen), .shortcut = comptime shortcut.of(screen), .group = pages };
            }
            const commands = messages.text(.palette_group_commands, .{});
            room[palette_screens.len..][0..4].* = .{
                .{ .label = messages.text(.live_mode, .{}), .shortcut = "Ctrl+L", .group = commands },
                .{ .label = messages.text(.performance_panel, .{}), .shortcut = "Ctrl+I", .group = commands },
                .{ .label = messages.text(.shortcuts_title, .{}), .group = commands },
                .{ .label = messages.text(.about_title, .{}), .group = messages.text(.palette_group_help, .{}) },
            };
            return room;
        }

        /// The readings a duty officer glances at, each in a slot of its
        /// own width, and how few frames showing them took.
        fn watch(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            if (!tour.watch_open) return;
            tour.watch_frames.count(frame_shell.seconds);
            const widgets = frame_shell.widgets;
            const snapshot = frame_shell.port.snapshot;
            const units = frame_shell.units;
            const panel = widgets.popover(ui, ids.watch, ids.status_bar, &tour.watch_open, .{ .placement = .above, .pinned = true, .label = frame_shell.message(.watch_title, .{}) }) orelse return;
            defer panel.end(ui);
            {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                widgets.labelWith(ui, frame_shell.message(.watch_title, .{}), .{ .role = .title });
                frame_shell.spacer(ui);
                _ = widgets.toggle(ui, ids.@"watch.compare", frame_shell.message(.watch_compare, .{}), &tour.watch_compare, .{ .label = frame_shell.message(.watch_compare_label, .{}) });
                if (widgets.button(ui, ids.@"watch.close", frame_shell.message(.close_button, .{}), .{ .variant = .tertiary, .size = .small })) tour.watch_open = false;
            }

            const clock = clockOf(snapshot.timeOfDay(), units);
            const clock_label = frame_shell.message(.clock_label, .{});
            watchRow(ui, frame_shell, clock_label);
            switch (units.hours) {
                .twenty_four => widgets.readout(ui, ids.@"watch.clock", .{ .widest = "88:88", .unit = clock.zone, .label = clock_label }, "{d:0>2}:{d:0>2}", .{ clock.hour, clock.minute }),
                .twelve => widgets.readout(ui, ids.@"watch.clock", .{ .widest = "88:88 PM", .unit = clock.zone, .label = clock_label }, "{d}:{d:0>2} {s}", .{ if (clock.hour % 12 == 0) 12 else clock.hour % 12, clock.minute, if (clock.hour < 12) "AM" else "PM" }),
            }
            ui.close();

            const tide_millimetres: f32 = @floatFromInt(snapshot.tide_millimetres);
            const tide_label = frame_shell.message(.tide_label, .{});
            watchRow(ui, frame_shell, tide_label);
            var widest_tide_bytes: [tide_widest_capacity]u8 = undefined;
            widgets.readout(ui, ids.@"watch.tide", .{ .widest = widestTide(ui, frame_shell, &widest_tide_bytes), .unit = if (units.depth == .metres) "m" else "ft", .label = tide_label }, "{s} {d:.1}", .{ if (snapshot.tide_rising) frame_shell.message(.tide_flood, .{}) else frame_shell.message(.tide_ebb, .{}), tide_millimetres / if (units.depth == .metres) @as(f32, 1000) else 304.8 });
            ui.close();

            const knots = @as(f32, @floatFromInt(snapshot.weather.wind_deciknots)) / 10;
            const wind_label = frame_shell.message(.wind_label, .{});
            watchRow(ui, frame_shell, wind_label);
            widgets.readout(ui, ids.@"watch.wind", .{ .widest = "NW 888", .unit = if (units.speed == .knots) "kn" else "km/h", .overflow = frame_shell.message(.wind_high, .{}), .label = wind_label }, "{s} {d:.0}", .{ compass_points[(@as(u32, snapshot.weather.direction_degrees) + 22) / 45 % compass_points.len], if (units.speed == .knots) knots else knots * 1.852 });
            ui.close();

            const arrival_label = frame_shell.message(.watch_arrival_label, .{});
            watchRow(ui, frame_shell, arrival_label);
            var widest_arrival_bytes: [Messages.capacity(.watch_arrival)]u8 = undefined;
            const widest_arrival = frame_shell.messages.textInto(.watch_arrival, .{ .hours = @as(u32, 88), .minutes = "88" }, &widest_arrival_bytes);
            if (nextArrival(snapshot)) |arriving| {
                const minutes = (arriving.estimated_eta -| snapshot.now) / std.time.s_per_min;
                var minutes_bytes: [2]u8 = undefined;
                const arrival = frame_shell.message(.watch_arrival, .{ .hours = minutes / 60, .minutes = std.fmt.bufPrint(&minutes_bytes, "{d:0>2}", .{minutes % 60}) catch "00" });
                widgets.readout(ui, ids.@"watch.arrival", .{ .widest = widest_arrival, .overflow = frame_shell.message(.watch_arrival_overflow, .{}), .label = arrival_label }, "{s}", .{arrival});
            } else widgets.readout(ui, ids.@"watch.arrival", .{ .widest = widest_arrival, .label = arrival_label }, "{s}", .{frame_shell.message(.watch_none_due, .{})});
            ui.close();
            if (nextArrival(snapshot)) |arriving| {
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                frame_shell.label(ui, .caption, frame_shell.message(.vessel_with_prefix, .{ .vessel = messages_module.textOf(arriving.name, &name_bytes) }));
            }

            watchRow(ui, frame_shell, frame_shell.message(.status_grid_load, .{}));
            widgets.readout(ui, ids.@"watch.grid", .{ .widest = "100", .unit = "%", .overflow = "999+", .label = frame_shell.message(.status_grid_load, .{}) }, "{d}", .{snapshot.gridPercent()});
            ui.close();

            frame_shell.divider(ui);
            const frames = tour.watch_frames.total();
            ui.open(.{ .id = ids.@"watch.frames", .layout = .{ .child_gap = 4 } });
            defer ui.close();
            frame_shell.label(ui, .tiny, frame_shell.message(.watch_frames, .{ .count = frames, .loop = @as(u32, 3_600) }));
        }

        /// Opens a row of the watch with its name; declare the reading, then
        /// `ui.close()`.
        fn watchRow(ui: *Ui, frame_shell: *const Shell, name: []const u8) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16, .child_alignment = .{ .y = .center } } });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            frame_shell.label(ui, .caption, name);
            ui.close();
        }

        /// The vessel at sea due first at the pilot station.
        fn nextArrival(snapshot: *const port_feed.Snapshot) ?*const port_model.Vessel {
            var soonest: ?*const port_model.Vessel = null;
            for (snapshot.vesselList()) |*vessel| {
                if (@intFromEnum(vessel.phase) > @intFromEnum(port_model.Phase.cleared)) continue;
                if (vessel.motion != .at_sea and vessel.motion != .underway) continue;
                if (vessel.estimated_eta <= snapshot.now) continue;
                if (soonest == null or vessel.estimated_eta < soonest.?.estimated_eta) soonest = vessel;
            }
            return soonest;
        }

        const WatchClock = struct { hour: u32, minute: u32, zone: []const u8 };

        fn clockOf(time_of_day: u32, units: shared.Units) WatchClock {
            const shown = switch (units.clock) {
                .port_time => time_of_day,
                .utc => time_of_day + seconds_per_day - port_time_ahead_of_utc,
            } % seconds_per_day;
            return .{ .hour = shown / std.time.s_per_hour, .minute = shown / std.time.s_per_min % 60, .zone = if (units.clock == .utc) "UTC" else "" };
        }

        fn runCommand(tour: *Self, index: usize) void {
            if (index < palette_screens.len) {
                tour.requested_screen = palette_screens[index];
                return;
            }
            switch (@as(ShellCommand, @enumFromInt(index - palette_screens.len))) {
                .live_mode => tour.live = !tour.live,
                .performance_panel => tour.performance_open = true,
                .keyboard_shortcuts => tour.shortcuts_open = true,
                .about_zui => tour.open_about_after_palette = true,
            }
        }

        /// One paragraph on zui, a picture of its frame, and the wave
        /// where Sea state 9 starts.
        fn aboutDialog(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const dialog = widgets.dialog(ui, ids.about, &tour.about_open, .{ .title = frame_shell.message(.about_title, .{}), .description = frame_shell.message(.about_paragraph, .{}), .initial_focus = ids.@"about.close" }) orelse return;
            defer dialog.end(ui);
            frameLoop(ui, frame_shell);
            if (wave(ui, frame_shell)) {
                tour.wave_clicks += 1;
                if (tour.wave_clicks >= wave_clicks_to_make_waves) tour.makeWaves();
            }
            dialog.actions(ui);
            if (widgets.button(ui, ids.@"about.close", frame_shell.message(.close_button, .{}), .{})) tour.about_open = false;
            ui.close();
        }

        /// Declare, lay out, draw and sleep, each a step of the frame.
        fn frameLoop(ui: *Ui, frame_shell: *const Shell) void {
            const colors = frame_shell.colors;
            const frame_steps = [_][]const u8{ frame_shell.message(.about_step_declare, .{}), frame_shell.message(.about_step_layout, .{}), frame_shell.message(.about_step_draw, .{}), frame_shell.message(.about_step_sleep, .{}) };
            ui.open(.{ .semantics = .{ .role = .image, .label = frame_shell.message(.about_frame_label, .{}) }, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            for (frame_steps, 0..) |step, index| {
                if (index != 0) ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(frame_step_link_width), .height = .fixed(2) } }, .decoration = .{ .background = colors.get(.outline) } });
                ui.open(.{
                    .layout = .{ .sizing = .{ .width = .grow_equal }, .padding = .symmetric(8, 6), .child_alignment = .{ .x = .center } },
                    .decoration = .{ .background = shared.Emphasis.accent.container(colors), .corner_radius = .all(6) },
                });
                frame_shell.labelColored(ui, .caption, shared.Emphasis.accent.onContainer(colors), step);
                ui.close();
            }
        }

        /// The wave beneath the picture; a click on it counts where the
        /// renderer draws Sea state 9, and does nothing elsewhere.
        fn wave(ui: *Ui, frame_shell: *const Shell) bool {
            const colors = frame_shell.colors;
            const clickable = comptime kit.offers(.clickable_chaos);
            ui.open(.{
                .id = ids.@"about.wave",
                .interactive = clickable,
                .cursor = if (clickable) .pointer else null,
                .semantics = .{ .role = .image, .label = frame_shell.message(.about_wave_label, .{}) },
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(wave_height) }, .child_gap = 2, .child_alignment = .{ .y = .end } },
            });
            defer ui.close();
            for (0..wave_bars) |bar| {
                const phase = @as(f32, @floatFromInt(bar)) / wave_bars * 2 * std.math.pi;
                const height = wave_height * (0.55 + 0.4 * @sin(phase));
                ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(height) } }, .decoration = .{ .background = colors.get(.accent), .corner_radius = .all(2) } });
            }
            return clickable and ui.clicked(ids.@"about.wave");
        }

        /// The loop's state, the last frame's time and the frames of the
        /// last second, each in a slot of its own width, so nothing beside
        /// them moves as they change. A click opens the performance panel.
        fn performanceReadout(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const colors = frame_shell.colors;
            const perf = &tour.perf;
            const loop: LoopState = .of(perf.next_frame);
            const focus_shown = ui.focused(ids.performance) and ui.focusVisible();
            ui.open(.{
                .id = ids.performance,
                .interactive = true,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = frame_shell.message(.performance_label, .{}), .state = .{ .expanded = tour.performance_open } },
                .layout = .{ .sizing = .{ .height = .grow }, .padding = .symmetric(8, 0), .child_gap = 12, .child_alignment = .{ .y = .center } },
                .decoration = .{
                    .background = if (ui.hovered(ids.performance)) colors.get(.secondary_container) else null,
                    .border = if (focus_shown) .{ .color = frame_shell.tokens.colors.get(.focused).get(.focus), .widths = .all(frame_shell.tokens.focus_ring_width) } else null,
                },
            });
            defer ui.close();
            {
                ui.open(.{ .layout = .{ .child_gap = 6, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(loop_dot_side), .height = .fixed(loop_dot_side) } }, .decoration = .{ .background = loop.color(colors), .corner_radius = .all(loop_dot_side / 2) } });
                const words = LoopState.wordsIn(frame_shell.messages);
                widgets.readout(ui, ids.@"performance.loop", .{ .widest = widestOf(ui, widgets, &words), .label = frame_shell.message(.performance_loop_label, .{}) }, "{s}", .{words[@intFromEnum(loop)]});
            }
            widgets.readout(ui, ids.@"performance.frame_time", .{ .widest = "999.99", .unit = "ms", .overflow = "999+", .label = frame_shell.message(.performance_frame_time_label, .{}) }, "{d:.2}", .{perf.latest().totalMicroseconds() / std.time.us_per_ms});
            widgets.readout(ui, ids.@"performance.frame_rate", .{ .widest = "999", .unit = "/s", .overflow = "999+", .label = frame_shell.message(.performance_frame_rate_label, .{}) }, "{d}", .{perf.frames_last_second});
        }

        /// What the loop is doing: sleeping until input, waiting for a
        /// deadline, or declaring every refresh.
        const LoopState = enum {
            idle,
            wait,
            live,

            fn wordsIn(messages: *Messages) [3][]const u8 {
                return .{ messages.text(.performance_loop_idle, .{}), messages.text(.performance_loop_wait, .{}), messages.text(.performance_loop_live, .{}) };
            }

            fn of(next_frame: zui.NextFrame) LoopState {
                return switch (next_frame) {
                    .on_event => .idle,
                    .at => .wait,
                    .immediately, .next_display_frame => .live,
                };
            }

            fn color(state: LoopState, colors: kit.Colors) zui.Color {
                return switch (state) {
                    .idle => colors.get(.success),
                    .wait => colors.get(.warning),
                    .live => colors.get(.danger),
                };
            }
        };

        /// The widest a tide readout's text can be: the wider of the tide's
        /// two words, then the widest height.
        fn widestTide(ui: *Ui, frame_shell: *const Shell, buffer: *[tide_widest_capacity]u8) []const u8 {
            const words = [_][]const u8{ frame_shell.message(.tide_flood, .{}), frame_shell.message(.tide_ebb, .{}) };
            const widest_word = widestOf(ui, frame_shell.widgets, &words);
            return std.fmt.bufPrint(buffer, "{s} 88.8", .{widest_word}) catch widest_word;
        }

        /// The one of `candidates` that is widest in a readout's type.
        fn widestOf(ui: *Ui, widgets: kit.Widgets, candidates: []const []const u8) []const u8 {
            const value_style = widgets.style(ui, .readout, .idle).text;
            var widest = candidates[0];
            var widest_width = ui.measureText(widest, value_style)[0];
            for (candidates[1..]) |candidate| {
                const width = ui.measureText(candidate, value_style)[0];
                if (width > widest_width) {
                    widest = candidate;
                    widest_width = width;
                }
            }
            return widest;
        }

        /// The strip's counters and the frame inspector together, pinned
        /// above the status bar's readout, or the status bar while the
        /// readout is hidden, so the screen beside it keeps
        /// taking input.
        fn performancePanel(tour: *Self, ui: *Ui, frame_shell: *const Shell) void {
            const widgets = frame_shell.widgets;
            const colors = frame_shell.colors;
            const perf = &tour.perf;
            const look = widgets.style(ui, .popover, .idle);
            const anchor = if (tour.settings.performance_readout == .hidden) ids.status_bar else ids.performance;
            const panel_label = frame_shell.message(.performance_label, .{});
            const panel = widgets.popover(ui, ids.@"performance.panel", anchor, &tour.performance_open, .{ .label = panel_label, .placement = .above, .pinned = true }) orelse return;
            defer panel.end(ui);
            widgets.labelWith(ui, panel_label, .{ .role = .title });
            const area = widgets.scrollArea(ui, ids.@"performance.scroll", .{
                .width = .fixed(look.size[0] - look.padding.left - look.padding.right),
                .height = .fitBetween(0, performancePanelRoom(ui)),
                .child_gap = 8,
                .label = "Performance",
                .layer = look.layer + 1,
            });
            defer area.end(ui);

            const latest = perf.latest();
            frame_shell.label(ui, .caption, "THE LAST FRAME");
            statRow(ui, frame_shell, "zui frames", .{ .widest = "99999999", .overflow = "9999999+" }, "{d}", .{perf.zui_frames});
            statRow(ui, frame_shell, "last second", .{ .widest = "999", .unit = "frames", .overflow = "999+" }, "{d}", .{perf.frames_last_second});
            statRow(ui, frame_shell, "producer wakes", .{ .widest = "9999999", .overflow = "999999+" }, "{d}", .{perf.wakes});
            statRow(ui, frame_shell, "this frame because", .{ .widest = widestOf(ui, widgets, &frame_reasons) }, "{s}", .{latest.reason.describe()});
            var next_bytes: [32]u8 = undefined;
            const next = switch (perf.next_frame) {
                .immediately => "immediately",
                .next_display_frame => "next display frame",
                .at => std.fmt.bufPrint(&next_bytes, "in {d:.2} s", .{perf.next_frame_seconds}) catch "later",
                .on_event => "on input (sleeping)",
            };
            statRow(ui, frame_shell, "next", .{ .widest = widestOf(ui, widgets, &.{ "immediately", "in 99.99 s", "on input (sleeping)" }) }, "{s}", .{next});
            const microseconds: kit.Widgets.ReadoutOptions = .{ .widest = "99999.9", .unit = "us", .overflow = "99999+" };
            statRow(ui, frame_shell, "beginFrame", microseconds, "{d:.1}", .{latest.begin_frame_us});
            statRow(ui, frame_shell, "declare", microseconds, "{d:.1}", .{latest.declare_us});
            statRow(ui, frame_shell, "layout+emit", microseconds, "{d:.1}", .{latest.end_frame_us});
            statRow(ui, frame_shell, kit.renderer_name ++ " submit", microseconds, "{d:.1}", .{perf.submit_us});
            const count: kit.Widgets.ReadoutOptions = .{ .widest = "99999", .overflow = "9999+" };
            statRow(ui, frame_shell, "elements", count, "{d}", .{latest.elements});
            statRow(ui, frame_shell, "commands", count, "{d}", .{latest.commands});
            statRow(ui, frame_shell, "texts measured", count, "{d}", .{latest.measure_calls});

            frame_shell.divider(ui);
            const summary = perf.summarize();
            frame_shell.label(ui, .caption, "LAST 120 ZUI FRAMES (begin + declare + layout)");
            frame_shell.print(ui, .body, "min {d:.0}  avg {d:.0}  p95 {d:.0}  max {d:.0} us", .{ summary.minimum, summary.average, summary.p95, summary.maximum });
            sparkline(ui, frame_shell, perf, 70);

            const total = @max(latest.totalMicroseconds(), 0.001);
            frame_shell.label(ui, .caption, "WHERE THE LAST FRAME WENT");
            {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(14) } }, .decoration = .{ .corner_radius = .all(4) } });
                defer ui.close();
                const parts = [_]struct { f32, zui.Color }{
                    .{ latest.begin_frame_us, shared.hueColor(0.55, 0.6, 0.9) },
                    .{ latest.declare_us, shared.hueColor(0.3, 0.6, 0.85) },
                    .{ latest.end_frame_us, shared.hueColor(0.08, 0.7, 0.95) },
                };
                for (parts) |part| ui.box(.{ .layout = .{ .sizing = .{ .width = .growWeighted(@max(part[0] / total, 0.0001)), .height = .grow } }, .decoration = .{ .background = part[1] } });
            }
            frame_shell.printColored(ui, .caption, colors.get(.on_surface_muted), "begin {d:.0}%  declare {d:.0}%  layout+emit {d:.0}%", .{ 100 * latest.begin_frame_us / total, 100 * latest.declare_us / total, 100 * latest.end_frame_us / total });

            frame_shell.divider(ui);
            frame_shell.label(ui, .caption, "LIMITS: WHAT THE FRAME NEEDED");
            const limit_rows = [_]struct { zui.Limit, []const u8 }{
                .{ .max_elements, "elements" },
                .{ .max_depth, "depth" },
                .{ .max_text_bytes, "text bytes" },
                .{ .max_render_commands, "commands" },
            };
            for (limit_rows) |row| {
                const needed = perf.diagnostics.needed.get(row[0]);
                const limit = limitValue(row[0]);
                const fraction = @as(f32, @floatFromInt(needed)) / @as(f32, @floatFromInt(limit));
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(110) } } });
                frame_shell.label(ui, .caption, row[1]);
                ui.close();
                frame_shell.meter(ui, fraction, if (fraction > 0.9) colors.get(.danger) else if (fraction > 0.6) colors.get(.warning) else colors.get(.success), 8);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(110) }, .child_alignment = .{ .x = .end } } });
                frame_shell.print(ui, .caption, "{d}/{d}", .{ needed, limit });
                ui.close();
                ui.close();
            }

            frame_shell.divider(ui);
            frame_shell.label(ui, .caption, "DIAGNOSTICS");
            const diagnostics = perf.diagnostics;
            if (diagnostics.ok()) {
                frame_shell.labelColored(ui, .body, colors.get(.on_success_container), "ok: nothing dropped or refused");
            } else {
                frame_shell.printColored(ui, .body, colors.get(.on_danger_container), "{d} limits exceeded, {d} duplicate ids", .{ diagnostics.exceeded.count(), diagnostics.duplicate_ids });
                if (diagnostics.refused_publishes != 0) frame_shell.printColored(ui, .body, colors.get(.on_danger_container), "{d} publishes refused, first by .{s}", .{ diagnostics.refused_publishes, diagnostics.first_refusing_source });
            }
            frame_shell.print(ui, .caption, "texts measured since start: {d}", .{perf.measure_calls_total});
            frame_shell.print(ui, .caption, "producer wakes: {d}   dropped input: {d}", .{ perf.wakes, perf.dropped_input_events });
            frame_shell.print(ui, .caption, "layer overflows: {d}   glyph atlas overflows: {d}", .{ perf.layer_overflows, perf.glyph_overflows });

            frame_shell.divider(ui);
            frame_shell.label(ui, .caption, "ENVIRONMENT, AS THE HOST REPORTS IT");
            const environment = ui.environment();
            frame_shell.print(ui, .caption, "theme .{t}  contrast .{t}  reduced motion {}", .{ environment.theme, environment.contrast, environment.reduced_motion });
            frame_shell.print(ui, .caption, "text scale {d:.2}  window focused {}  zoom {d:.1}", .{ environment.text_scale, environment.window_focused, tour.zoom });
        }

        const frame_reasons = reasons: {
            const reasons = std.enums.values(FrameReason);
            var described: [reasons.len][]const u8 = undefined;
            for (reasons, &described) |reason, *text| text.* = reason.describe();
            break :reasons described;
        };

        /// The height the panel's contents may take above the readout
        /// before they scroll.
        fn performancePanelRoom(ui: *const Ui) f32 {
            const readout_top = if (ui.rectOf(ids.performance)) |readout| readout.y else if (ui.rectOf(ids.status_bar)) |bar| bar.y else ui.viewport()[1];
            return @max(performance_panel_least_room, readout_top - performance_panel_chrome);
        }

        /// A counter's name, then its value at the row's end.
        fn statRow(ui: *Ui, frame_shell: *const Shell, comptime name: []const u8, options: kit.Widgets.ReadoutOptions, comptime format: []const u8, arguments: anytype) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            frame_shell.label(ui, .caption, name);
            ui.close();
            frame_shell.widgets.readout(ui, .of("performance.stat." ++ name), options, format, arguments);
        }

        fn limitValue(limit: zui.Limit) u32 {
            return switch (limit) {
                inline else => |tag| @intCast(@field(Ui.limits, @tagName(tag))),
            };
        }

        /// One bar per zui frame, scaled to the tallest: green under 0.5 ms, red over 4 ms.
        fn sparkline(ui: *Ui, frame_shell: *const Shell, perf: *const Perf, height: f32) void {
            const colors = frame_shell.colors;
            var tallest: f32 = 50;
            for (perf.history) |sample| tallest = @max(tallest, sample.totalMicroseconds());
            ui.open(.{
                .layout = .{ .sizing = .{ .height = .fixed(height) }, .padding = .all(3), .child_alignment = .{ .y = .end } },
                .decoration = .{ .background = colors.get(.background), .corner_radius = .all(4) },
            });
            defer ui.close();
            for (0..Perf.history_length) |age| {
                const total = perf.sampleAt(age).totalMicroseconds();
                const color = if (total < 500) colors.get(.success) else if (total < 4000) colors.get(.warning) else colors.get(.danger);
                ui.box(.{
                    .layout = .{ .sizing = .{ .width = .fixed(2), .height = .fixed(@max(1, (height - 6) * total / tallest)) } },
                    .decoration = .{ .background = color },
                });
            }
        }
    };
}

/// The rail's rows for `kit`'s screens while the harbourmaster uses
/// Berthline.
pub fn RailRows(comptime kit: type) type {
    return RailRowsFor(kit, .harbourmaster);
}

/// The rail's rows for `kit`'s screens while `role` uses Berthline: a
/// heading for each of the role's sections, then that section's screens in
/// the order Ctrl+PgDn steps through them, each showing the shortcut that
/// reaches it. The captain sees the portal and More; the harbourmaster
/// every section but the portal.
pub fn RailRowsFor(comptime kit: type, comptime role: shared.Role) type {
    const NavigationItem = kit.zui_widgets.NavigationItem;
    const sections: []const shared.Section = switch (role) {
        .harbourmaster => &.{ .operations, .cargo, .systems, .more },
        .captain => &.{ .captain, .more },
    };
    const row_count = count: {
        var count = sections.len;
        for (kit.offered_screens) |screen| {
            if (std.mem.indexOfScalar(shared.Section, sections, kit.info(screen).section) != null) count += 1;
        }
        break :count count;
    };
    const shortcut = ShortcutOf(kit);
    return struct {
        /// The screen each row shows; a heading's is the first of its section.
        pub const screens: [row_count]Screen = rows.screens;
        /// Whether each row is its section's heading.
        pub const headings: [row_count]bool = rows.headings;

        const rows = rows: {
            var listed: struct { screens: [row_count]Screen, headings: [row_count]bool, shortcuts: [row_count][]const u8 } = undefined;
            var count: usize = 0;
            for (sections) |section| {
                var headed = false;
                for (kit.offered_screens) |screen| {
                    const info = kit.info(screen);
                    if (info.section != section) continue;
                    if (!headed) {
                        listed.screens[count] = screen;
                        listed.headings[count] = true;
                        listed.shortcuts[count] = "";
                        count += 1;
                        headed = true;
                    }
                    listed.screens[count] = screen;
                    listed.headings[count] = false;
                    listed.shortcuts[count] = shortcut.of(screen);
                    count += 1;
                }
            }
            if (count != row_count) @compileError("every section of the tour must hold a screen the renderer is offered");
            break :rows listed;
        };

        /// The rows' items in the language `messages` shows: a heading for each
        /// of the role's sections, then that section's screens with the keys
        /// that reach them.
        pub fn itemsIn(messages: *Messages) [row_count]NavigationItem {
            var items: [row_count]NavigationItem = undefined;
            for (&items, screens, headings, rows.shortcuts) |*item, screen, heading, keys| {
                item.* = if (heading)
                    .{ .label = messages_module.sectionNameOf(messages, kit.info(screen).section), .heading = true }
                else
                    .{ .label = messages_module.titleOf(messages, screen), .shortcut = keys };
            }
            return items;
        }

        /// The row that shows `screen`.
        pub fn rowOf(screen: Screen) usize {
            return findRow(screen).?;
        }

        /// The row that shows `screen`, or null when this rail lists it not.
        pub fn findRow(screen: Screen) ?usize {
            for (screens, headings, 0..) |listed, heading, row| {
                if (listed == screen and !heading) return row;
            }
            return null;
        }
    };
}

/// The pages `kit` offers that the command palette lists, which leaves
/// out the easter egg.
fn listedPages(comptime kit: type) []const Screen {
    var pages: []const Screen = &.{};
    for (kit.offered_screens) |screen| {
        if (kit.info(screen).section != .easter_egg) pages = pages ++ .{screen};
    }
    return pages;
}

fn scenarioIndex(comptime scenario: *const port_model.Scenario) u8 {
    return for (port_model.scenarios.all, 0..) |listed, index| {
        if (listed == scenario) break index;
    } else @compileError("every scenario a port loads must be listed in port.scenarios.all");
}

fn hasHook(comptime ScreenState: type, comptime name: []const u8) bool {
    return @typeInfo(ScreenState) == .@"struct" and @hasDecl(ScreenState, name);
}
