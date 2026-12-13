const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const port_feed = @import("../port_feed.zig");
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;
const port = port_feed.port;
const Units = @import("../shared.zig").Units;
const host_services = @import("../host_services.zig");
const dashboard_file = @This();

const seconds_per_day = std.time.s_per_day;
const port_time_ahead_of_utc = std.time.s_per_hour;
/// The KPI tiles' sparklines keep a value every ten port minutes, for the
/// last six hours.
const sample_seconds = 600;
const history_length = 36;
const samples_per_hour = std.time.s_per_hour / sample_seconds;
const kpi_card_width = 208;
const section_gap = 12;
const middle_row_height = 236;
const bottom_row_height = 236;
const activity_width = 380;
const activity_capacity = 64;
const berth_row_height = 28;
const berth_row_height_in_cells = 32;
const activity_row_padding = 6;
const berth_name_width = 36;
const vessel_name_width = 150;
const phase_width = 96;
const trend_height = 28;
/// The tide chart draws the windows of a vessel this deep.
const deep_draft_decimetres = 130;
const tide_points = 25;
const band_cells = 48;
const band_cell_seconds = seconds_per_day / band_cells;
const band_height = 12;
const most_windows_shown = 4;
const late_minutes_worth_a_word = 30;
/// Fronts this near are worth a warning.
const front_warning_seconds = 12 * std.time.s_per_hour;
const gale_tenths_of_a_knot = 340;
const export_seconds = 1.5;
const export_frame_seconds = 1.0 / 30.0;
const export_progress_width = 160;
const report_capacity = 2048;
const report_toast_tag = 1;

const ids = zui.ids(.{
    "dashboard",
    "dashboard.greeting",
    "dashboard.kpis",
    "dashboard.needs",
    "dashboard.needs.front",
    "dashboard.needs.requests",
    "dashboard.needs.late",
    "dashboard.tide",
    "dashboard.tide.chart",
    "dashboard.tide.band",
    "dashboard.berths",
    "dashboard.activity",
    "dashboard.activity.list",
    "dashboard.export",
    "dashboard.export.progress",
    "dashboard.copy",
    "dashboard.watch",
    "dashboard.toasts",
});

/// The button that opens the watch above the status bar.
pub const watch_id = ids.@"dashboard.watch";
/// The page's scrolling content.
pub const content_id = ids.dashboard;
pub const greeting_id = ids.@"dashboard.greeting";
/// The *Needs you* panel, and the actions of its three items: the wind
/// warning's banner, the berth requests waiting and the vessel furthest
/// behind.
pub const needs_id = ids.@"dashboard.needs";
pub const front_banner_id = ids.@"dashboard.needs.front";
pub const open_requests_id = ids.@"dashboard.needs.requests";
pub const open_late_vessel_id = ids.@"dashboard.needs.late";
/// The tide today chart, and the band of a deep draft's windows beneath it.
pub const tide_chart_id = ids.@"dashboard.tide.chart";
pub const tide_band_id = ids.@"dashboard.tide.band";
pub const berths_id = ids.@"dashboard.berths";
pub const activity_id = ids.@"dashboard.activity";
/// The activity feed's scrolling list, newest first.
pub const activity_list_id = ids.@"dashboard.activity.list";
pub const export_id = ids.@"dashboard.export";
pub const export_progress_id = ids.@"dashboard.export.progress";
pub const copy_id = ids.@"dashboard.copy";
pub const toasts_id = ids.@"dashboard.toasts";

/// A KPI tile.
pub fn kpiId(kpi: Kpi) zui.Id {
    return .indexed("dashboard.kpi", @intFromEnum(kpi));
}

/// The readout of a KPI tile's value.
pub fn kpiValueId(kpi: Kpi) zui.Id {
    return kpiId(kpi).child("value");
}

/// The sparkline of a KPI tile's last hours.
pub fn kpiTrendId(kpi: Kpi) zui.Id {
    return kpiId(kpi).child("trend");
}

/// A berth's row, which opens her occupant on the Harbour map.
pub fn berthRowId(berth: usize) zui.Id {
    return .indexed("dashboard.berth", berth);
}

/// The shift report the Dashboard exports, its progress the fraction done.
pub const ShiftReportTask = zui_async.Task(void, .{ .Progress = f32 });

pub const Kpi = enum {
    in_port,
    waiting,
    berth_use,
    crane_moves,
    grid,

    pub fn title(kpi: Kpi, messages: *Messages) []const u8 {
        return switch (kpi) {
            .in_port => messages.text(.dashboard_kpi_in_port, .{}),
            .waiting => messages.text(.dashboard_kpi_waiting, .{}),
            .berth_use => messages.text(.dashboard_kpi_berth_use, .{}),
            .crane_moves => messages.text(.dashboard_kpi_crane_moves, .{}),
            .grid => messages.text(.dashboard_kpi_grid, .{}),
        };
    }
};

const kpi_count = @typeInfo(Kpi).@"enum".fields.len;

/// What the tiles count of a snapshot: vessels alongside, vessels waiting
/// at anchor, at the pilot station or for water, the berths taken and the
/// grid's load against its soft cap.
pub const Counts = struct {
    in_port: u32 = 0,
    waiting: u32 = 0,
    berth_use_percent: u32 = 0,
    grid_percent: u32 = 0,
    crane_moves_total: u32 = 0,

    pub fn of(snapshot: *const port_feed.Snapshot) Counts {
        var counts: Counts = .{ .grid_percent = snapshot.gridPercent() };
        for (snapshot.vesselList()) |vessel| {
            switch (vessel.phase) {
                .berthing, .working, .departing => counts.in_port += 1,
                else => {},
            }
            switch (vessel.motion) {
                .anchored, .waiting_for_pilot, .waiting_for_water => counts.waiting += 1,
                else => {},
            }
        }
        var taken: u32 = 0;
        for (snapshot.berths) |berth| taken += @intFromBool(berth.occupant != 0);
        counts.berth_use_percent = taken * 100 / @as(u32, port.berth_count);
        for (snapshot.crane_moves) |moves| counts.crane_moves_total += moves;
        return counts;
    }
};

/// The tiles' last hours, a value each `sample_seconds` of port time,
/// oldest first.
const History = struct {
    values: [kpi_count][history_length]f32 = undefined,
    sampled_at: [history_length]u32 = undefined,
    crane_totals: [history_length]u32 = undefined,
    count: usize = 0,
    last_slot: ?u32 = null,

    fn series(history: *const History, kpi: Kpi) []const f32 {
        return history.values[@intFromEnum(kpi)][0..history.count];
    }

    /// Crane moves in the last hour, from the sample nearest an hour ago.
    fn craneMovesPerHour(history: *const History, now: u32, total: u32) u32 {
        if (history.count == 0) return 0;
        const from = history.count -| samples_per_hour;
        const elapsed = now -| history.sampled_at[from];
        if (elapsed == 0) return 0;
        return @intCast(@as(u64, total -| history.crane_totals[from]) * std.time.s_per_hour / elapsed);
    }

    fn sample(history: *History, snapshot: *const port_feed.Snapshot) void {
        const slot = snapshot.now / sample_seconds;
        if (history.last_slot == slot) return;
        history.last_slot = slot;
        const counts: Counts = .of(snapshot);
        const crane_rate = history.craneMovesPerHour(snapshot.now, counts.crane_moves_total);
        if (history.count == history_length) {
            for (&history.values) |*kept| std.mem.copyForwards(f32, kept[0 .. history_length - 1], kept[1..]);
            std.mem.copyForwards(u32, history.sampled_at[0 .. history_length - 1], history.sampled_at[1..]);
            std.mem.copyForwards(u32, history.crane_totals[0 .. history_length - 1], history.crane_totals[1..]);
            history.count -= 1;
        }
        const at = history.count;
        const values = [kpi_count]u32{ counts.in_port, counts.waiting, counts.berth_use_percent, crane_rate, counts.grid_percent };
        for (&history.values, values) |*kept, value| kept[at] = @floatFromInt(value);
        history.sampled_at[at] = snapshot.now;
        history.crane_totals[at] = counts.crane_moves_total;
        history.count += 1;
    }
};

/// What needs a decision now: a front in the forecast, berth requests
/// waiting, and the vessel furthest behind her booking.
pub const Needs = struct {
    front: ?port.Front = null,
    front_peak: u16 = 0,
    requests: u32 = 0,
    first_request: u32 = 0,
    late: ?*const port.Vessel = null,

    pub fn of(snapshot: *const port_feed.Snapshot) Needs {
        var needs: Needs = .{};
        for (snapshot.scenario().fronts) |front| {
            if (front.endsAt() <= snapshot.now or front.starts_at > snapshot.now + front_warning_seconds) continue;
            needs.front = front;
            needs.front_peak = snapshot.forecastWindAt(front.starts_at + front.rises_seconds);
            break;
        }
        for (snapshot.vesselList()) |*vessel| {
            if (vessel.phase == .requested) {
                if (needs.requests == 0) needs.first_request = vessel.serial;
                needs.requests += 1;
            }
            switch (vessel.phase) {
                .working, .departing, .departed => continue,
                else => {},
            }
            const late = vessel.minutesLate();
            if (late < late_minutes_worth_a_word) continue;
            if (needs.late == null or late > needs.late.?.minutesLate()) needs.late = vessel;
        }
        return needs;
    }

    pub fn count(needs: Needs) u32 {
        return @as(u32, @intFromBool(needs.front != null)) + @intFromBool(needs.requests != 0) + @intFromBool(needs.late != null);
    }
};

/// An event as the feed keeps it, with the name its vessel had then.
pub const Activity = struct {
    at: u32,
    kind: port.EventKind,
    value: i32,
    vessel: ?port.VesselName,
};

const ExportPhase = enum { idle, requested, running, announced };

/// A time of day as the port's readouts show it, under `Units`.
pub const Clock = struct {
    hour: u32,
    minute: u32,
    suffix: []const u8,

    pub fn of(seconds: u32, units: Units) Clock {
        const shown = switch (units.clock) {
            .port_time => seconds,
            .utc => seconds + seconds_per_day - port_time_ahead_of_utc,
        } % seconds_per_day;
        const hour = shown / std.time.s_per_hour;
        const minute = shown / std.time.s_per_min % 60;
        return switch (units.hours) {
            .twenty_four => .{ .hour = hour, .minute = minute, .suffix = if (units.clock == .utc) " UTC" else "" },
            .twelve => .{ .hour = if (hour % 12 == 0) 12 else hour % 12, .minute = minute, .suffix = if (hour < 12) " AM" else " PM" },
        };
    }

    pub fn format(clock: Clock, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, clock.suffix });
    }
};

const Greeting = enum { morning, afternoon, evening };

fn greetingOf(hour: u32) Greeting {
    if (hour < 5) return .evening;
    if (hour < 12) return .morning;
    if (hour < 18) return .afternoon;
    return .evening;
}

fn shiftMessage(messages: *Messages, hour: u32) []const u8 {
    if (hour >= 6 and hour < 14) return messages.text(.dashboard_shift_morning, .{});
    if (hour >= 14 and hour < 22) return messages.text(.dashboard_shift_afternoon, .{});
    return messages.text(.dashboard_shift_night, .{});
}

fn describeRefusal(messages: *Messages, refusal: port.Refusal) []const u8 {
    return switch (refusal) {
        .no_such_vessel => messages.text(.dashboard_refusal_no_such_vessel, .{}),
        .wrong_phase => messages.text(.dashboard_refusal_wrong_phase, .{}),
        .berth_too_small => messages.text(.dashboard_refusal_berth_too_small, .{}),
        .berth_taken => messages.text(.dashboard_refusal_berth_taken, .{}),
        .berth_closed => messages.text(.dashboard_refusal_berth_closed, .{}),
        .too_few_tugs => messages.text(.dashboard_refusal_too_few_tugs, .{}),
        .not_enough_tugs_in_port => messages.text(.dashboard_refusal_no_tugs_free, .{}),
        .wind_over_limit => messages.text(.dashboard_refusal_wind_over_limit, .{}),
        .no_such_crane => messages.text(.dashboard_refusal_no_such_crane, .{}),
        .no_such_reefer_stack => messages.text(.dashboard_refusal_no_such_reefer_stack, .{}),
        .set_point_out_of_range => messages.text(.dashboard_refusal_set_point_out_of_range, .{}),
        .log_full => messages.text(.dashboard_refusal_log_full, .{}),
    };
}

fn describeSetPointChange(messages: *Messages, change: port.SetPointChange) []const u8 {
    const stack_name = port.reefer_stack_names[@min(change.stack, port.reefer_stack_names.len - 1)];
    return messages.text(.dashboard_event_reefer_set_point, .{ .stack = stack_name, .set_point = @as(f32, @floatFromInt(change.set_point_decidegrees)) / 10 });
}

/// What an event says in the feed, `buffer` holding the clock a warning
/// quotes; null for a ship's report not worth a line of its own.
pub fn describe(messages: *Messages, buffer: []u8, kind: port.EventKind, value: i32, units: Units) ?[]const u8 {
    return switch (kind) {
        .eta_changed => null,
        .vessel_announced => messages.text(.dashboard_event_announced, .{}),
        .request_filed => messages.text(.dashboard_event_request_filed, .{}),
        .accepted => messages.text(.dashboard_event_accepted, .{}),
        .queued => messages.text(.dashboard_event_queued, .{ .berth = port.berth_plans[@intCast(std.math.clamp(value, 0, port.berth_count - 1))].name }),
        .cleared => messages.text(.dashboard_event_cleared, .{}),
        .held => messages.text(.dashboard_event_held, .{}),
        .pilot_aboard => messages.text(.dashboard_event_pilot_aboard, .{}),
        .waiting_for_water => messages.text(.dashboard_event_waiting_for_water, .{}),
        .tugs_fast => messages.text(.dashboard_event_tugs_fast, .{}),
        .tug_released => messages.text(.dashboard_event_tug_released, .{}),
        .alongside => messages.text(.dashboard_event_alongside, .{}),
        .discharge_complete => messages.text(.dashboard_event_discharge_complete, .{}),
        .customs_holds_changed => messages.text(.dashboard_event_customs_holds, .{ .count = value }),
        .departing => messages.text(.dashboard_event_departing, .{}),
        .departed => messages.text(.dashboard_event_departed, .{}),
        .delay_reported => messages.text(.dashboard_event_delay_reported, .{ .minutes = @divTrunc(value, 60) }),
        .weather_warning => messages.text(.dashboard_event_weather_warning, .{ .time = messages_module.textOf(Clock.of(@as(u32, @intCast(@max(0, value))) % seconds_per_day, units), buffer) }),
        .weather_cleared => messages.text(.dashboard_event_weather_cleared, .{}),
        .reefers_deferred => messages.text(.dashboard_event_reefers_deferred, .{}),
        .reefers_restored => messages.text(.dashboard_event_reefers_restored, .{}),
        .cranes_throttled => messages.text(.dashboard_event_cranes_throttled, .{}),
        .cranes_restored => messages.text(.dashboard_event_cranes_restored, .{}),
        .crane_shift_changed => if (value != 0) messages.text(.dashboard_event_crane_shift_paused, .{}) else messages.text(.dashboard_event_crane_shift_resumed, .{}),
        .reefer_priority_changed => if (value != 0) messages.text(.dashboard_event_reefers_first, .{}) else messages.text(.dashboard_event_reefers_deferred_again, .{}),
        .cranes_shed => if (value == 0) messages.text(.dashboard_event_cranes_back_on_grid, .{}) else messages.text(.dashboard_event_cranes_shed, .{ .count = value }),
        .reefer_set_point_changed => describeSetPointChange(messages, .fromValue(value)),
        .damage_claim_raised => messages.text(.dashboard_event_damage_claim, .{}),
        .gate_changed => if (value != 0) messages.text(.dashboard_event_gate_opened, .{}) else messages.text(.dashboard_event_gate_closed, .{}),
        .breaker_tripped => messages.text(.dashboard_event_breaker_tripped, .{}),
        .allision => messages.text(.dashboard_event_allision, .{}),
        .rules_changed => messages.text(.dashboard_event_rules_changed, .{}),
        .command_refused => messages.text(.dashboard_event_command_refused, .{ .reason = describeRefusal(messages, @enumFromInt(@as(u8, @intCast(std.math.clamp(value, 0, @typeInfo(port.Refusal).@"enum".fields.len - 1))))) }),
        .vessel_refused => messages.text(.dashboard_event_vessel_refused, .{}),
    };
}

fn phaseWord(messages: *Messages, vessel: *const port.Vessel) []const u8 {
    return switch (vessel.phase) {
        .cleared => messages.text(.dashboard_phase_approaching, .{}),
        .berthing => messages.text(.dashboard_phase_berthing, .{}),
        .working => messages.text(.dashboard_phase_working, .{}),
        .departing => messages.text(.dashboard_phase_departing, .{}),
        else => messages.text(.dashboard_phase_reserved, .{}),
    };
}

const hour_labels = labels: {
    var labels: [tide_points][]const u8 = undefined;
    for (&labels, 0..) |*label, hour| label.* = if (hour % 6 == 0) std.fmt.comptimePrint("{d:0>2}:00", .{hour % 24}) else "";
    break :labels labels;
};

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const views_of = kit.zui_widgets_views.of;
    const draws_cells = switch (comptime zui_glyphs.placementOf(kit.Renderer)) {
        .cells => true,
        else => false,
    };
    return struct {
        /// The shift's first page: a greeting, five KPI tiles with their
        /// last hours, what needs a decision, the tide today with a deep
        /// draft's windows, the berths, the port's activity as it happens,
        /// and the shift report.
        pub const Dashboard = struct {
            /// The page's ids and what it counts, for a test that reaches
            /// into the Dashboard.
            pub const parts = dashboard_file;

            run: u32 = 0,
            history: History = .{},
            activity: [activity_capacity]Activity = undefined,
            activity_newest: usize = 0,
            activity_count: usize = 0,
            /// Events past `activity_capacity` the feed let go of.
            activity_dropped: u32 = 0,
            activity_row_height: f32 = 0,
            /// The page took this frame's events while declaring.
            events_taken: bool = false,
            tide_heights: [tide_points]f32 = undefined,
            tide_needed: [tide_points]f32 = undefined,
            export_phase: ExportPhase = .idle,
            export_run: ?ShiftReportTask.Run = null,
            export_started_at: zui.Instant = .zero,
            report_bytes: [report_capacity]u8 = undefined,
            report_len: usize = 0,
            report_lines: u32 = 0,
            /// Where the host's save dialog put the report, written after the frame.
            save_path_bytes: [host_services.path_capacity]u8 = undefined,
            save_path_len: usize = 0,
            save_pending: bool = false,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,

            pub fn init(page: *Dashboard) void {
                page.toasts = .init(&page.toast_storage);
            }

            /// `tour` is the tour, whose profile the greeting names and
            /// whose pages the actions open.
            pub fn declare(page: *Dashboard, ui: *Ui, shell: *const Shell, tour: anytype) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                const added = page.takeEvents(shell);
                page.events_taken = true;
                if (added != 0) page.keepActivityInPlace(ui, added);
                page.history.sample(snapshot);
                const needs: Needs = .of(snapshot);

                const area = shell.widgets.scrollArea(ui, content_id, .{ .child_gap = section_gap, .label = shell.message(.dashboard_title, .{}) });
                greeting(ui, shell, tour, needs);
                page.kpiRow(ui, shell);
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(middle_row_height) }, .child_gap = section_gap } });
                    defer ui.close();
                    needsPanel(ui, shell, tour, needs);
                    page.tidePanel(ui, shell);
                }
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(bottom_row_height) }, .child_gap = section_gap } });
                    defer ui.close();
                    berthsPanel(ui, shell, tour);
                    page.activityPanel(ui, shell);
                }
                page.actions(ui, shell, tour);
                area.end(ui);
                if (shell.widgets.toasts(ui, toasts_id, &page.toasts)) |tag| {
                    if (tag == report_toast_tag) page.copyReport(shell);
                }
            }

            /// Keeps the feed and the tiles' history while another page is
            /// shown, and works the shift report's export.
            pub fn afterFrame(page: *Dashboard, ui: *const Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                if (!page.events_taken) _ = page.takeEvents(shell);
                page.events_taken = false;
                page.history.sample(snapshot);
                page.stepExport(ui, shell);
                if (page.save_pending) page.saveReport(shell);
            }

            /// The events kept, newest first.
            pub fn activityAt(page: *const Dashboard, age: usize) ?Activity {
                if (age >= page.activity_count) return null;
                return page.activity[(page.activity_newest + activity_capacity - age) % activity_capacity];
            }

            fn restart(page: *Dashboard, run: u32) void {
                page.run = run;
                page.history = .{};
                page.activity_count = 0;
                page.activity_dropped = 0;
            }

            fn takeEvents(page: *Dashboard, shell: *const Shell) usize {
                var buffer: [96]u8 = undefined;
                var added: usize = 0;
                for (shell.port.events) |event| {
                    if (describe(shell.messages, &buffer, event.kind, event.value, shell.units) == null) continue;
                    const vessel: ?port.VesselName = if (event.vessel == 0) null else if (shell.port.snapshot.vesselBySerial(event.vessel)) |known| known.name else null;
                    page.activity_newest = (page.activity_newest + 1) % activity_capacity;
                    page.activity[page.activity_newest] = .{ .at = event.at, .kind = event.kind, .value = event.value, .vessel = vessel };
                    if (page.activity_count == activity_capacity) page.activity_dropped += 1 else page.activity_count += 1;
                    added += 1;
                }
                return added;
            }

            /// A reader scrolled down the feed keeps the lines they read
            /// where they were as new ones come in above.
            fn keepActivityInPlace(page: *const Dashboard, ui: *Ui, added: usize) void {
                const offset = ui.scrollOffset(activity_list_id);
                if (offset[1] <= 0 or page.activity_row_height == 0) return;
                ui.setScrollOffset(activity_list_id, .{ offset[0], offset[1] + @as(f32, @floatFromInt(added)) * page.activity_row_height });
            }

            fn greeting(ui: *Ui, shell: *const Shell, tour: anytype, needs: Needs) void {
                const clock = Clock.of(shell.port.snapshot.timeOfDay(), .{});
                const name = tour.settings.profile.name.slice();
                const first_name = name[0 .. std.mem.indexOfScalar(u8, name, ' ') orelse name.len];
                const count = needs.count();
                ui.open(.{ .id = greeting_id, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                const greeted = switch (greetingOf(clock.hour)) {
                    .morning => if (first_name.len == 0) shell.message(.dashboard_good_morning, .{}) else shell.message(.dashboard_good_morning_named, .{ .name = first_name }),
                    .afternoon => if (first_name.len == 0) shell.message(.dashboard_good_afternoon, .{}) else shell.message(.dashboard_good_afternoon_named, .{ .name = first_name }),
                    .evening => if (first_name.len == 0) shell.message(.dashboard_good_evening, .{}) else shell.message(.dashboard_good_evening_named, .{ .name = first_name }),
                };
                shell.label(ui, .heading, greeted);
                shell.label(ui, .body, shiftMessage(shell.messages, clock.hour));
                if (count == 0) {
                    shell.label(ui, .body, shell.message(.dashboard_nothing_needs_you, .{}));
                } else shell.label(ui, .body, shell.message(.dashboard_things_need_you, .{ .count = count }));
            }

            fn kpiRow(page: *const Dashboard, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const counts: Counts = .of(snapshot);
                const widgets = shell.widgets;
                ui.open(.{ .id = ids.@"dashboard.kpis", .layout = .{ .sizing = .{ .width = .grow }, .child_gap = section_gap } });
                defer ui.close();
                for (std.enums.values(Kpi)) |kpi| {
                    _ = widgets.card(ui, kpiId(kpi), .{ .width = .fixed(kpi_card_width) });
                    defer ui.close();
                    const kpi_title = kpi.title(shell.messages);
                    shell.label(ui, .caption, kpi_title);
                    const count: kit.Widgets.ReadoutOptions = .{ .widest = "99", .overflow = "99+", .label = kpi_title };
                    const percent: kit.Widgets.ReadoutOptions = .{ .widest = "100", .unit = "%", .overflow = "999+", .label = kpi_title };
                    switch (kpi) {
                        .in_port => widgets.readout(ui, kpiValueId(kpi), count, "{d}", .{counts.in_port}),
                        .waiting => widgets.readout(ui, kpiValueId(kpi), count, "{d}", .{counts.waiting}),
                        .berth_use => widgets.readout(ui, kpiValueId(kpi), percent, "{d}", .{counts.berth_use_percent}),
                        .crane_moves => widgets.readout(ui, kpiValueId(kpi), .{ .widest = "9999", .unit = "/h", .overflow = "9999+", .label = shell.message(.dashboard_crane_moves_per_hour, .{}) }, "{d}", .{page.history.craneMovesPerHour(snapshot.now, counts.crane_moves_total)}),
                        .grid => widgets.readout(ui, kpiValueId(kpi), percent, "{d}", .{counts.grid_percent}),
                    }
                    const series = page.history.series(kpi);
                    views_of(widgets).sparkline(ui, kpiTrendId(kpi), if (series.len < 2) &.{} else series, .{ .label = kpi_title, .height = trend_height });
                    page.trendTooltip(ui, shell, kpi, series);
                }
            }

            /// The value at the hour under the pointer.
            fn trendTooltip(page: *const Dashboard, ui: *Ui, shell: *const Shell, kpi: Kpi, series: []const f32) void {
                if (series.len < 2) return;
                const trend_id = kpiTrendId(kpi);
                const rect = ui.rectOf(trend_id) orelse return;
                const pointer = ui.primaryPointer() orelse return;
                const along = std.math.clamp((pointer.position[0] - rect.x) / @max(rect.width, 1), 0, 1);
                const index: usize = @intFromFloat(@round(along * @as(f32, @floatFromInt(series.len - 1))));
                var buffer: [48]u8 = undefined;
                const tip = std.fmt.bufPrint(&buffer, "{f}: {d:.0}", .{ Clock.of(page.history.sampled_at[index] % seconds_per_day, shell.units), series[index] }) catch return;
                shell.widgets.tooltip(ui, trend_id, tip, .{});
            }

            fn openPanel(ui: *Ui, shell: *const Shell, id: zui.Id, title: []const u8, width: zui.Sizing) void {
                ui.open(.{
                    .id = id,
                    .clip = .both,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = width, .height = .grow }, .padding = .all(14), .child_gap = 8 },
                    .decoration = .{ .background = shell.colors.get(.surface), .border = .{ .color = shell.colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = kit.panel_corner_shape },
                });
                shell.label(ui, .heading, title);
            }

            fn needsPanel(ui: *Ui, shell: *const Shell, tour: anytype, needs: Needs) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                openPanel(ui, shell, needs_id, shell.message(.dashboard_needs_you, .{}), .grow);
                defer ui.close();
                if (needs.front) |front| {
                    var time_bytes: [16]u8 = undefined;
                    const message = shell.message(.dashboard_front_message, .{ .time = messages_module.textOf(Clock.of(front.starts_at % seconds_per_day, shell.units), &time_bytes), .peak = needs.front_peak / 10, .limit = snapshot.rules.berthing_wind_limit_deciknots / 10 });
                    const shown = widgets.banner(ui, front_banner_id, .{ .tone = .warning, .title = if (needs.front_peak >= gale_tenths_of_a_knot) shell.message(.dashboard_gale_warning, .{}) else shell.message(.dashboard_wind_warning, .{}), .message = message, .action = shell.message(.dashboard_review, .{}) });
                    if (shown.acted) {
                        tour.screens.schedule.tab = .timeline;
                        shell.requestScreen(.schedule);
                    }
                }
                if (needs.requests != 0) {
                    openNeedRow(ui);
                    defer ui.close();
                    shell.label(ui, .body, shell.message(.dashboard_requests_waiting, .{ .count = needs.requests }));
                    shell.spacer(ui);
                    if (widgets.button(ui, open_requests_id, shell.message(.dashboard_open, .{}), .{ .variant = .secondary, .size = .small })) {
                        tour.screens.schedule.tab = .board;
                        tour.screens.schedule.focus_serial = needs.first_request;
                        shell.requestScreen(.schedule);
                    }
                }
                if (needs.late) |late| {
                    openNeedRow(ui);
                    defer ui.close();
                    var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    shell.label(ui, .body, shell.message(.dashboard_vessel_behind, .{ .vessel = messages_module.textOf(late.name, &name_bytes), .minutes = late.minutesLate() }));
                    shell.spacer(ui);
                    if (widgets.button(ui, open_late_vessel_id, shell.message(.dashboard_view, .{}), .{ .variant = .secondary, .size = .small })) {
                        tour.screens.vessels.openLive(late.serial);
                        shell.requestScreen(.vessels);
                    }
                }
                if (needs.count() == 0) shell.labelColored(ui, .body, shell.colors.get(.on_surface_muted), shell.message(.dashboard_nothing_to_decide, .{}));
            }

            fn openNeedRow(ui: *Ui) void {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
            }

            fn tidePanel(page: *Dashboard, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const units = shell.units;
                const colors = shell.colors;
                const day_starts = snapshot.now - snapshot.timeOfDay();
                const to_unit: f32 = if (units.depth == .metres) 1 else 3.28084;
                const needed_metres = (@as(f32, @floatFromInt(snapshot.rules.requiredDepthDecimetres(deep_draft_decimetres))) - port.channel_depth_decimetres) / 10;
                for (&page.tide_heights, &page.tide_needed, 0..) |*height, *needed, hour| {
                    height.* = @as(f32, @floatFromInt(snapshot.scenario().tide.heightAt(day_starts + @as(u32, @intCast(hour)) * std.time.s_per_hour))) / 1000 * to_unit;
                    needed.* = @max(0, needed_metres) * to_unit;
                }
                const series = [_]kit.zui_widgets_views.Series{
                    .{ .name = shell.message(.tide_label, .{}), .values = &page.tide_heights },
                    .{ .name = shell.message(.dashboard_water_needed, .{}), .values = &page.tide_needed },
                };
                openPanel(ui, shell, ids.@"dashboard.tide", shell.message(.dashboard_tide_today, .{}), .fixed(activity_width + 60));
                defer ui.close();
                _ = views_of(shell.widgets).chart(ui, tide_chart_id, &series, .{ .kind = .line, .x_labels = &hour_labels, .label = if (units.depth == .metres) shell.message(.dashboard_tide_in_metres, .{}) else shell.message(.dashboard_tide_in_feet, .{}), .legend = false, .height = .fixed(96) });

                var windows: [most_windows_shown]port_feed.TideWindow = undefined;
                var window_count: usize = 0;
                var from = day_starts;
                while (window_count < most_windows_shown) {
                    const window = snapshot.nextTideWindow(deep_draft_decimetres, from) orelse break;
                    if (window.opens >= day_starts + seconds_per_day) break;
                    windows[window_count] = window;
                    window_count += 1;
                    from = window.closes;
                }
                const now_cell = snapshot.timeOfDay() / band_cell_seconds;
                ui.open(.{ .id = tide_band_id, .semantics = .{ .role = .image, .label = shell.message(.dashboard_tide_band_label, .{}) }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(band_height) }, .child_gap = 1 } });
                for (0..band_cells) |cell| {
                    const starts = day_starts + @as(u32, @intCast(cell)) * band_cell_seconds;
                    const open = for (windows[0..window_count]) |window| {
                        if (window.opens < starts + band_cell_seconds and window.closes > starts) break true;
                    } else false;
                    const color = if (cell == now_cell) colors.get(.on_surface) else if (open) colors.get(.accent) else colors.get(.surface_sunken);
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow_equal, .height = .grow } }, .decoration = .{ .background = color } });
                }
                ui.close();
                var windows_bytes: [128]u8 = undefined;
                var listed: std.Io.Writer = .fixed(&windows_bytes);
                for (windows[0..window_count], 0..) |window, index| {
                    listed.print("{s}{f}–{f}", .{ if (index == 0) "" else ", ", Clock.of(window.opens % seconds_per_day, units), Clock.of(window.closes % seconds_per_day, units) }) catch break;
                }
                const caption = if (window_count == 0) shell.message(.dashboard_no_tide_window, .{}) else shell.message(.dashboard_tide_windows, .{ .windows = listed.buffered() });
                shell.labelColored(ui, .caption, colors.get(.on_surface_muted), caption);
            }

            fn berthsPanel(ui: *Ui, shell: *const Shell, tour: anytype) void {
                const snapshot = shell.port.snapshot;
                openPanel(ui, shell, berths_id, shell.message(.dashboard_berths, .{}), .grow);
                defer ui.close();
                for (snapshot.berths, 0..) |berth, index| {
                    const occupant = if (berth.occupant == 0) null else snapshot.vesselBySerial(berth.occupant);
                    berthRow(ui, shell, index, occupant);
                    if (occupant) |vessel| if (ui.clicked(berthRowId(index))) {
                        tour.screens.harbour_map.showVessel(vessel.serial);
                        shell.requestScreen(.harbour_map);
                    };
                }
            }

            fn berthRow(ui: *Ui, shell: *const Shell, index: usize, occupant: ?*const port.Vessel) void {
                const colors = shell.colors;
                const snapshot = shell.port.snapshot;
                const row_id = berthRowId(index);
                const focus_shown = occupant != null and ui.focused(row_id) and ui.focusVisible();
                var vessel_label_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                const label = if (occupant) |vessel| shell.message(.dashboard_berth_row_label, .{ .berth = port.berth_plans[index].name, .vessel = messages_module.textOf(vessel.name, &vessel_label_bytes), .phase = phaseWord(shell.messages, vessel) }) else port.berth_plans[index].name;
                ui.open(.{
                    .id = row_id,
                    .interactive = occupant != null,
                    .focusable = occupant != null,
                    .cursor = if (occupant != null) .pointer else null,
                    .semantics = .{ .role = if (occupant != null) .button else .label, .label = label },
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(if (draws_cells) berth_row_height_in_cells else berth_row_height) }, .padding = .symmetric(6, 0), .child_gap = 10, .child_alignment = .{ .y = .center } },
                    .decoration = .{
                        .background = if (occupant != null and ui.hovered(row_id)) colors.get(.secondary_container) else null,
                        .border = if (focus_shown) .{ .color = shell.tokens.colors.get(.focused).get(.focus), .widths = .all(2) } else null,
                        .corner_radius = .all(4),
                    },
                });
                defer ui.close();
                openSlot(ui, berth_name_width);
                shell.label(ui, .body, port.berth_plans[index].name);
                ui.close();
                const vessel = occupant orelse {
                    const next = for (snapshot.vesselList()) |*candidate| {
                        if (candidate.phase == .queued and candidate.berth == @as(u8, @intCast(index))) break candidate;
                    } else null;
                    if (next) |queued| {
                        var queued_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                        shell.label(ui, .caption, shell.message(.dashboard_berth_free_next, .{ .vessel = messages_module.textOf(queued.name, &queued_bytes) }));
                    } else if (snapshot.berths[index].closed_until > snapshot.now) {
                        var time_bytes: [16]u8 = undefined;
                        shell.label(ui, .caption, shell.message(.dashboard_berth_closed_until, .{ .time = messages_module.textOf(Clock.of(snapshot.berths[index].closed_until % seconds_per_day, shell.units), &time_bytes) }));
                    } else shell.labelColored(ui, .caption, colors.get(.on_surface_muted), shell.message(.dashboard_berth_free, .{}));
                    return;
                };
                openSlot(ui, vessel_name_width);
                var name_style = shell.style(.body, colors.get(.on_surface));
                name_style.wrap = .none;
                var name_bytes: [32]u8 = undefined;
                ui.text(std.fmt.bufPrint(&name_bytes, "{f}", .{vessel.name}) catch "", name_style);
                ui.close();
                const discharged: f32 = if (vessel.moves == 0) 0 else @as(f32, @floatFromInt(vessel.discharged)) / @as(f32, @floatFromInt(vessel.moves));
                shell.meter(ui, discharged, colors.get(.accent), 8);
                openSlot(ui, phase_width);
                shell.label(ui, .caption, phaseWord(shell.messages, vessel));
                ui.close();
                shell.widgets.readout(ui, berthRowId(index).child("discharged"), .{ .widest = "100", .unit = "%", .label = shell.message(.dashboard_discharged, .{}) }, "{d:.0}", .{discharged * 100});
            }

            fn openSlot(ui: *Ui, width: f32) void {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(width) }, .child_alignment = .{ .y = .center } } });
            }

            fn activityPanel(page: *Dashboard, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                openPanel(ui, shell, activity_id, shell.message(.dashboard_activity, .{}), .fixed(activity_width));
                defer ui.close();
                var time_style = shell.style(.caption, colors.get(.on_surface_muted));
                time_style.wrap = .none;
                var line_style = shell.style(.caption, colors.get(.on_surface));
                line_style.wrap = .none;
                page.activity_row_height = ui.measureText("88:88", time_style)[1] + if (draws_cells) 0 else activity_row_padding;
                const row_height = page.activity_row_height;

                ui.open(.{
                    .id = activity_list_id,
                    .semantics = .{ .role = .group, .label = shell.message(.dashboard_activity_newest_first, .{}) },
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
                    .scroll = .{},
                });
                defer ui.close();
                if (page.activity_count == 0) {
                    shell.labelColored(ui, .caption, colors.get(.on_surface_muted), shell.message(.dashboard_activity_none, .{}));
                    return;
                }
                const offset = ui.scrollOffset(activity_list_id)[1];
                const view_height = if (ui.rectOf(activity_list_id)) |placed| placed.height else bottom_row_height;
                const first: usize = @min(page.activity_count, @as(usize, @intFromFloat(@max(0, offset) / row_height)));
                const last: usize = @min(page.activity_count, first + @as(usize, @intFromFloat(@ceil(view_height / row_height))) + 1);
                if (first != 0) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(@as(f32, @floatFromInt(first)) * row_height) } } });
                for (first..last) |age| {
                    const entry = page.activityAt(age).?;
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    var time_bytes: [16]u8 = undefined;
                    ui.text(std.fmt.bufPrint(&time_bytes, "{f}", .{Clock.of(entry.at % seconds_per_day, shell.units)}) catch "", time_style);
                    var said_bytes: [16]u8 = undefined;
                    var line_bytes: [128]u8 = undefined;
                    const said = describe(shell.messages, &said_bytes, entry.kind, entry.value, shell.units) orelse "";
                    const line = if (entry.vessel) |name| std.fmt.bufPrint(&line_bytes, "{f} {s}", .{ name, said }) catch said else said;
                    ui.text(line, line_style);
                }
                if (last != page.activity_count) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(@as(f32, @floatFromInt(page.activity_count - last)) * row_height) } } });
            }

            fn actions(page: *Dashboard, ui: *Ui, shell: *const Shell, tour: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 10, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                if (widgets.button(ui, watch_id, shell.message(.watch_title, .{}), .{ .variant = .secondary })) tour.openWatch();
                shell.spacer(ui);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(export_progress_width) }, .child_alignment = .{ .y = .center } } });
                switch (page.export_phase) {
                    .requested => ui.requestFrameAt(ui.now().addSeconds(export_frame_seconds)),
                    .running => switch (ui.source(.shift_report).status()) {
                        .running => |fraction| {
                            widgets.progressBar(ui, export_progress_id, fraction, .{ .label = shell.message(.dashboard_exporting, .{}) });
                            ui.requestFrameAt(ui.now().addSeconds(export_frame_seconds));
                        },
                        .ready => page.announceReport(shell),
                        else => {},
                    },
                    .idle, .announced => {},
                }
                ui.close();
                if (widgets.button(ui, export_id, shell.message(.dashboard_export, .{}), .{ .variant = .secondary, .disabled = page.export_phase != .idle })) page.export_phase = .requested;
                if (widgets.button(ui, copy_id, shell.message(.dashboard_copy_summary, .{}), .{ .variant = .secondary })) page.copySummary(shell);
            }

            /// Asks the host where to save the finished report, or keeps it
            /// for *Copy* on a host without a save dialog.
            fn announceReport(page: *Dashboard, shell: *const Shell) void {
                page.export_phase = .announced;
                if (shell.host_services.showDialog(.save_report)) return;
                page.keepReportForCopy(shell.messages, shell.messages.text(.dashboard_report_no_dialog, .{}));
            }

            fn keepReportForCopy(page: *Dashboard, messages: *Messages, why: []const u8) void {
                const message = messages.text(.dashboard_report_ready, .{ .lines = page.report_lines, .why = why });
                _ = page.toasts.push(.{ .message = message, .action = messages.text(.dashboard_copy, .{}), .tone = .success, .tag = report_toast_tag });
            }

            fn copyReport(page: *Dashboard, shell: *const Shell) void {
                const message = if (shell.host_services.copy(.copy_report, page.report()))
                    shell.message(.dashboard_report_copied, .{ .lines = page.report_lines })
                else
                    shell.message(.dashboard_report_no_clipboard, .{});
                _ = page.toasts.push(.{ .message = message });
            }

            fn copySummary(page: *Dashboard, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const counts: Counts = .of(snapshot);
                const summary = shell.message(.dashboard_summary, .{ .in_port = counts.in_port, .waiting = counts.waiting, .berths = counts.berth_use_percent });
                var time_bytes: [16]u8 = undefined;
                const copied = shell.message(.dashboard_summary_copied, .{ .time = messages_module.textOf(Clock.of(snapshot.timeOfDay(), shell.units), &time_bytes), .summary = summary });
                const message = if (shell.host_services.copy(.copy_summary, copied))
                    shell.message(.dashboard_summary_toast_copied, .{ .summary = summary })
                else
                    shell.message(.dashboard_summary_toast_no_clipboard, .{ .summary = summary });
                _ = page.toasts.push(.{ .message = message });
            }

            /// The host's answer to a copy or to the report's save dialog.
            pub fn receiveHostReply(page: *Dashboard, messages: *Messages, request: host_services.Request, reply: *const host_services.Reply) void {
                if (request != .save_report) {
                    if (reply.kind == .failed) _ = page.toasts.push(.{ .tone = .danger, .message = messages.text(.dashboard_clipboard_failed, .{}) });
                    return;
                }
                switch (reply.kind) {
                    .files_chosen => {
                        var paths = reply.paths();
                        const path = paths.next() orelse return page.keepReportForCopy(messages, messages.text(.dashboard_report_kept, .{}));
                        @memcpy(page.save_path_bytes[0..path.len], path);
                        page.save_path_len = path.len;
                        page.save_pending = true;
                    },
                    .canceled => page.keepReportForCopy(messages, messages.text(.dashboard_report_kept, .{})),
                    .failed => page.keepReportForCopy(messages, messages.text(.dashboard_report_dialog_failed, .{})),
                    else => {},
                }
            }

            fn saveReport(page: *Dashboard, shell: *const Shell) void {
                page.save_pending = false;
                const path = page.save_path_bytes[0..page.save_path_len];
                const name = path[if (std.mem.lastIndexOfAny(u8, path, "/\\")) |slash| slash + 1 else 0..];
                const files = shell.host_services.files orelse return page.keepReportForCopy(shell.messages, shell.messages.text(.dashboard_report_no_files, .{}));
                files.write(path, page.report()) catch |err| {
                    return page.keepReportForCopy(shell.messages, shell.messages.text(.dashboard_report_save_failed, .{ .name = name, .reason = @errorName(err) }));
                };
                _ = page.toasts.push(.{ .tone = .success, .message = shell.message(.dashboard_report_saved, .{ .lines = page.report_lines, .name = name }) });
            }

            fn stepExport(page: *Dashboard, ui: *const Ui, shell: *const Shell) void {
                const task = &shell.sources.shift_report;
                switch (page.export_phase) {
                    .requested => if (task.begin(shell.waker)) |run| {
                        page.export_run = run;
                        page.export_started_at = ui.now();
                        page.export_phase = .running;
                    } else |_| {},
                    .running => if (page.export_run) |run| {
                        const elapsed: f32 = @floatCast(ui.now().secondsSince(page.export_started_at));
                        if (elapsed >= export_seconds) {
                            page.writeReport(shell);
                            page.export_run = null;
                            run.finish({});
                        } else run.progress(elapsed / export_seconds);
                    },
                    .announced => if (task.clear() != null) {
                        page.export_phase = .idle;
                    },
                    .idle => {},
                }
            }

            /// The report's text, as *Copy* and the export give it.
            pub fn report(page: *const Dashboard) []const u8 {
                return page.report_bytes[0..page.report_len];
            }

            fn writeReport(page: *Dashboard, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const counts: Counts = .of(snapshot);
                var written: std.Io.Writer = .fixed(&page.report_bytes);
                var lines: u32 = 0;
                defer {
                    page.report_len = written.buffered().len;
                    page.report_lines = lines;
                }
                var time_bytes: [16]u8 = undefined;
                written.print("{s}\n", .{shell.message(.dashboard_report_title, .{ .scenario = snapshot.scenario().name, .time = messages_module.textOf(Clock.of(snapshot.timeOfDay(), shell.units), &time_bytes) })}) catch return;
                lines += 1;
                written.print("{s}\n", .{shell.message(.dashboard_report_counts, .{ .in_port = counts.in_port, .waiting = counts.waiting, .berths = counts.berth_use_percent, .crane_moves = page.history.craneMovesPerHour(snapshot.now, counts.crane_moves_total), .grid = counts.grid_percent })}) catch return;
                lines += 1;
                for (snapshot.berths, port.berth_plans) |berth, plan| {
                    if (snapshot.vesselBySerial(berth.occupant)) |vessel| {
                        var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                        written.print("{s}\n", .{shell.message(.dashboard_report_berth_vessel, .{ .berth = plan.name, .vessel = messages_module.textOf(vessel.name, &name_bytes), .phase = phaseWord(shell.messages, vessel), .discharged = vessel.discharged, .moves = vessel.moves })}) catch return;
                    } else written.print("{s}\n", .{shell.message(.dashboard_report_berth_free, .{ .berth = plan.name })}) catch return;
                    lines += 1;
                }
            }
        };
    };
}
