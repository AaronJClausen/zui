const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const port_feed = @import("../port_feed.zig");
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
const report_capacity = 1024;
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

    pub fn title(kpi: Kpi) []const u8 {
        return switch (kpi) {
            .in_port => "In port",
            .waiting => "Waiting",
            .berth_use => "Berth use",
            .crane_moves => "Crane moves",
            .grid => "Grid",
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

const Shift = struct { name: []const u8, starts: u32, ends: u32 };

fn shiftOf(hour: u32) Shift {
    if (hour >= 6 and hour < 14) return .{ .name = "Morning", .starts = 6, .ends = 14 };
    if (hour >= 14 and hour < 22) return .{ .name = "Afternoon", .starts = 14, .ends = 22 };
    return .{ .name = "Night", .starts = 22, .ends = 6 };
}

fn greetingOf(hour: u32) []const u8 {
    if (hour < 5) return "Good evening";
    if (hour < 12) return "Good morning";
    if (hour < 18) return "Good afternoon";
    return "Good evening";
}

fn describeRefusal(refusal: port.Refusal) []const u8 {
    return switch (refusal) {
        .no_such_vessel => "no such vessel",
        .wrong_phase => "not in that phase",
        .berth_too_small => "berth too small",
        .berth_taken => "berth taken",
        .berth_closed => "berth closed",
        .too_few_tugs => "too few tugs",
        .not_enough_tugs_in_port => "no tugs free",
        .wind_over_limit => "wind over the limit",
        .no_such_crane => "no such crane",
        .no_such_reefer_stack => "no such reefer stack",
        .set_point_out_of_range => "set point out of range",
        .log_full => "command log full",
    };
}

fn describeSetPointChange(buffer: []u8, change: port.SetPointChange) ?[]const u8 {
    const stack_name = port.reefer_stack_names[@min(change.stack, port.reefer_stack_names.len - 1)];
    return std.fmt.bufPrint(buffer, "reefer stack {s} set to {d:.1} °C", .{ stack_name, @as(f32, @floatFromInt(change.set_point_decidegrees)) / 10 }) catch null;
}

/// What an event says in the feed; null for a ship's report not worth a
/// line of its own.
pub fn describe(buffer: []u8, kind: port.EventKind, value: i32, units: Units) ?[]const u8 {
    return switch (kind) {
        .eta_changed => null,
        .vessel_announced => "announced by AIS",
        .request_filed => "filed a berth request",
        .accepted => "accepted, inbound",
        .queued => std.fmt.bufPrint(buffer, "queued for {s}", .{port.berth_plans[@intCast(std.math.clamp(value, 0, port.berth_count - 1))].name}) catch null,
        .cleared => "cleared to approach",
        .held => "held at anchor",
        .pilot_aboard => "pilot aboard",
        .waiting_for_water => "waiting for water",
        .tugs_fast => "tugs fast",
        .tug_released => "tug released",
        .alongside => "alongside",
        .discharge_complete => "discharge complete",
        .customs_holds_changed => std.fmt.bufPrint(buffer, "customs holds now {d}", .{value}) catch null,
        .departing => "departing",
        .departed => "departed",
        .delay_reported => std.fmt.bufPrint(buffer, "reported a delay of {d} min", .{@divTrunc(value, 60)}) catch null,
        .weather_warning => std.fmt.bufPrint(buffer, "weather warning: front from {f}", .{Clock.of(@as(u32, @intCast(@max(0, value))) % seconds_per_day, units)}) catch null,
        .weather_cleared => "the front has passed",
        .reefers_deferred => "reefer stack deferred",
        .reefers_restored => "reefer stack restored",
        .cranes_throttled => "cranes throttled by the grid",
        .cranes_restored => "cranes back to full speed",
        .crane_shift_changed => if (value != 0) "crane shift paused" else "crane shift resumed",
        .reefer_priority_changed => if (value != 0) "reefers put before the cranes" else "reefers deferred again when the grid is full",
        .cranes_shed => if (value == 0) "every crane back on the grid" else std.fmt.bufPrint(buffer, "{d} cranes shed by the grid", .{value}) catch null,
        .reefer_set_point_changed => describeSetPointChange(buffer, .fromValue(value)),
        .damage_claim_raised => "damage claim raised",
        .gate_changed => if (value != 0) "the gate opened" else "the gate closed for the night",
        .breaker_tripped => "grid breaker tripped",
        .allision => "allision at the berth",
        .rules_changed => "port rules changed",
        .command_refused => std.fmt.bufPrint(buffer, "command refused: {s}", .{describeRefusal(@enumFromInt(@as(u8, @intCast(std.math.clamp(value, 0, @typeInfo(port.Refusal).@"enum".fields.len - 1)))))}) catch null,
        .vessel_refused => "turned away: no room to track her",
    };
}

fn phaseWord(vessel: *const port.Vessel) []const u8 {
    return switch (vessel.phase) {
        .cleared => "approaching",
        .berthing => "berthing",
        .working => "working",
        .departing => "departing",
        else => "reserved",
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

                const area = shell.widgets.scrollArea(ui, content_id, .{ .child_gap = section_gap, .label = "Dashboard" });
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
                    if (describe(&buffer, event.kind, event.value, shell.units) == null) continue;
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
                const shift = shiftOf(clock.hour);
                const name = tour.settings.profile.name.slice();
                const first_name = name[0 .. std.mem.indexOfScalar(u8, name, ' ') orelse name.len];
                const count = needs.count();
                ui.open(.{ .id = greeting_id, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                if (first_name.len == 0) shell.label(ui, .heading, greetingOf(clock.hour)) else shell.print(ui, .heading, "{s}, {s}", .{ greetingOf(clock.hour), first_name });
                shell.print(ui, .body, "· {s} shift {d:0>2}:00–{d:0>2}:00 ·", .{ shift.name, shift.starts, shift.ends });
                if (count == 0) {
                    shell.label(ui, .body, "nothing needs you");
                } else shell.print(ui, .body, "{d} {s} you", .{ count, if (count == 1) "thing needs" else "things need" });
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
                    shell.label(ui, .caption, kpi.title());
                    const count: kit.Widgets.ReadoutOptions = .{ .widest = "99", .overflow = "99+", .label = kpi.title() };
                    const percent: kit.Widgets.ReadoutOptions = .{ .widest = "100", .unit = "%", .overflow = "999+", .label = kpi.title() };
                    switch (kpi) {
                        .in_port => widgets.readout(ui, kpiValueId(kpi), count, "{d}", .{counts.in_port}),
                        .waiting => widgets.readout(ui, kpiValueId(kpi), count, "{d}", .{counts.waiting}),
                        .berth_use => widgets.readout(ui, kpiValueId(kpi), percent, "{d}", .{counts.berth_use_percent}),
                        .crane_moves => widgets.readout(ui, kpiValueId(kpi), .{ .widest = "9999", .unit = "/h", .overflow = "9999+", .label = "Crane moves per hour" }, "{d}", .{page.history.craneMovesPerHour(snapshot.now, counts.crane_moves_total)}),
                        .grid => widgets.readout(ui, kpiValueId(kpi), percent, "{d}", .{counts.grid_percent}),
                    }
                    const series = page.history.series(kpi);
                    views_of(widgets).sparkline(ui, kpiTrendId(kpi), if (series.len < 2) &.{} else series, .{ .label = kpi.title(), .height = trend_height });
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
                openPanel(ui, shell, needs_id, "Needs you", .grow);
                defer ui.close();
                if (needs.front) |front| {
                    var message_bytes: [128]u8 = undefined;
                    const message = std.fmt.bufPrint(&message_bytes, "A front from {f}, the wind rising to {d} kn; berthing stops above {d} kn.", .{ Clock.of(front.starts_at % seconds_per_day, shell.units), needs.front_peak / 10, snapshot.rules.berthing_wind_limit / 10 }) catch "A front is coming.";
                    const shown = widgets.banner(ui, front_banner_id, .{ .tone = .warning, .title = if (needs.front_peak >= gale_tenths_of_a_knot) "Gale warning" else "Wind warning", .message = message, .action = "Review" });
                    if (shown.acted) {
                        tour.screens.schedule.tab = .timeline;
                        shell.requestScreen(.schedule);
                    }
                }
                if (needs.requests != 0) {
                    openNeedRow(ui);
                    defer ui.close();
                    shell.print(ui, .body, "{d} berth {s} waiting", .{ needs.requests, if (needs.requests == 1) "request" else "requests" });
                    shell.spacer(ui);
                    if (widgets.button(ui, open_requests_id, "Open", .{ .variant = .secondary, .size = .small })) {
                        tour.screens.schedule.tab = .board;
                        tour.screens.schedule.focus_serial = needs.first_request;
                        shell.requestScreen(.schedule);
                    }
                }
                if (needs.late) |late| {
                    openNeedRow(ui);
                    defer ui.close();
                    shell.print(ui, .body, "MV {f} {d} min behind", .{ late.name, late.minutesLate() });
                    shell.spacer(ui);
                    if (widgets.button(ui, open_late_vessel_id, "View", .{ .variant = .secondary, .size = .small })) {
                        tour.screens.vessels.openLive(late.serial);
                        shell.requestScreen(.vessels);
                    }
                }
                if (needs.count() == 0) shell.labelColored(ui, .body, shell.colors.get(.on_surface_muted), "Nothing needs a decision right now.");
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
                    .{ .name = "Tide", .values = &page.tide_heights },
                    .{ .name = "Water a 13 m draft needs", .values = &page.tide_needed },
                };
                openPanel(ui, shell, ids.@"dashboard.tide", "Tide today", .fixed(activity_width + 60));
                defer ui.close();
                _ = views_of(shell.widgets).chart(ui, tide_chart_id, &series, .{ .kind = .line, .x_labels = &hour_labels, .label = if (units.depth == .metres) "Tide today, in metres" else "Tide today, in feet", .legend = false, .height = .fixed(96) });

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
                ui.open(.{ .id = tide_band_id, .semantics = .{ .role = .image, .label = "Tide windows for a 13 m draft, and now" }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(band_height) }, .child_gap = 1 } });
                for (0..band_cells) |cell| {
                    const starts = day_starts + @as(u32, @intCast(cell)) * band_cell_seconds;
                    const open = for (windows[0..window_count]) |window| {
                        if (window.opens < starts + band_cell_seconds and window.closes > starts) break true;
                    } else false;
                    const color = if (cell == now_cell) colors.get(.on_surface) else if (open) colors.get(.accent) else colors.get(.surface_sunken);
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow_equal, .height = .grow } }, .decoration = .{ .background = color } });
                }
                ui.close();
                var caption_bytes: [160]u8 = undefined;
                var caption: std.Io.Writer = .fixed(&caption_bytes);
                caption.writeAll(if (window_count == 0) "No window today for a 13 m draft" else "Windows for a 13 m draft:") catch {};
                for (windows[0..window_count], 0..) |window, index| {
                    caption.print("{s} {f}–{f}", .{ if (index == 0) "" else ",", Clock.of(window.opens % seconds_per_day, units), Clock.of(window.closes % seconds_per_day, units) }) catch break;
                }
                shell.labelColored(ui, .caption, colors.get(.on_surface_muted), caption.buffered());
            }

            fn berthsPanel(ui: *Ui, shell: *const Shell, tour: anytype) void {
                const snapshot = shell.port.snapshot;
                openPanel(ui, shell, berths_id, "Berths", .grow);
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
                var label_bytes: [64]u8 = undefined;
                const label = if (occupant) |vessel| std.fmt.bufPrint(&label_bytes, "{s}: MV {f}, {s}", .{ port.berth_plans[index].name, vessel.name, phaseWord(vessel) }) catch port.berth_plans[index].name else port.berth_plans[index].name;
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
                        shell.print(ui, .caption, "free · next MV {f}", .{queued.name});
                    } else if (snapshot.berths[index].closed_until > snapshot.now) {
                        shell.print(ui, .caption, "closed until {f}", .{Clock.of(snapshot.berths[index].closed_until % seconds_per_day, shell.units)});
                    } else shell.labelColored(ui, .caption, colors.get(.on_surface_muted), "free");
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
                shell.label(ui, .caption, phaseWord(vessel));
                ui.close();
                shell.widgets.readout(ui, berthRowId(index).child("discharged"), .{ .widest = "100", .unit = "%", .label = "Discharged" }, "{d:.0}", .{discharged * 100});
            }

            fn openSlot(ui: *Ui, width: f32) void {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(width) }, .child_alignment = .{ .y = .center } } });
            }

            fn activityPanel(page: *Dashboard, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                openPanel(ui, shell, activity_id, "Activity", .fixed(activity_width));
                defer ui.close();
                var time_style = shell.style(.caption, colors.get(.on_surface_muted));
                time_style.wrap = .none;
                var line_style = shell.style(.caption, colors.get(.on_surface));
                line_style.wrap = .none;
                page.activity_row_height = ui.measureText("88:88", time_style)[1] + if (draws_cells) 0 else activity_row_padding;
                const row_height = page.activity_row_height;

                ui.open(.{
                    .id = activity_list_id,
                    .semantics = .{ .role = .group, .label = "Activity, newest first" },
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
                    .scroll = .{},
                });
                defer ui.close();
                if (page.activity_count == 0) {
                    shell.labelColored(ui, .caption, colors.get(.on_surface_muted), "Nothing yet this shift.");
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
                    var said_bytes: [96]u8 = undefined;
                    var line_bytes: [128]u8 = undefined;
                    const said = describe(&said_bytes, entry.kind, entry.value, shell.units) orelse "";
                    const line = if (entry.vessel) |name| std.fmt.bufPrint(&line_bytes, "{f} {s}", .{ name, said }) catch said else said;
                    ui.text(line, line_style);
                }
                if (last != page.activity_count) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(@as(f32, @floatFromInt(page.activity_count - last)) * row_height) } } });
            }

            fn actions(page: *Dashboard, ui: *Ui, shell: *const Shell, tour: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 10, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                if (widgets.button(ui, watch_id, "Watch", .{ .variant = .secondary })) tour.openWatch();
                shell.spacer(ui);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(export_progress_width) }, .child_alignment = .{ .y = .center } } });
                switch (page.export_phase) {
                    .requested => ui.requestFrameAt(ui.now().addSeconds(export_frame_seconds)),
                    .running => switch (ui.source(.shift_report).status()) {
                        .running => |fraction| {
                            widgets.progressBar(ui, export_progress_id, fraction, .{ .label = "Exporting the shift report" });
                            ui.requestFrameAt(ui.now().addSeconds(export_frame_seconds));
                        },
                        .ready => page.announceReport(shell),
                        else => {},
                    },
                    .idle, .announced => {},
                }
                ui.close();
                if (widgets.button(ui, export_id, "Export shift report", .{ .variant = .secondary, .disabled = page.export_phase != .idle })) page.export_phase = .requested;
                if (widgets.button(ui, copy_id, "Copy summary", .{ .variant = .secondary })) page.copySummary(shell);
            }

            /// Asks the host where to save the finished report, or keeps it
            /// for *Copy* on a host without a save dialog.
            fn announceReport(page: *Dashboard, shell: *const Shell) void {
                page.export_phase = .announced;
                if (shell.host_services.showDialog(.save_report)) return;
                page.keepReportForCopy("This host offers Berthline no file dialog, so it is kept for Copy.");
            }

            fn keepReportForCopy(page: *Dashboard, why: []const u8) void {
                var message_bytes: [200]u8 = undefined;
                const message = std.fmt.bufPrint(&message_bytes, "Shift report ready, {d} lines. {s}", .{ page.report_lines, why }) catch "Shift report ready.";
                _ = page.toasts.push(.{ .message = message, .action = "Copy", .tone = .success, .tag = report_toast_tag });
            }

            fn copyReport(page: *Dashboard, shell: *const Shell) void {
                var message_bytes: [96]u8 = undefined;
                const message = if (shell.host_services.copy(.copy_report, page.report()))
                    std.fmt.bufPrint(&message_bytes, "Copied the shift report, {d} lines.", .{page.report_lines}) catch "Copied."
                else
                    "This host gives Berthline no clipboard; the report stays on the Dashboard.";
                _ = page.toasts.push(.{ .message = message });
            }

            fn copySummary(page: *Dashboard, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const counts: Counts = .of(snapshot);
                var summary_bytes: [160]u8 = undefined;
                const summary = std.fmt.bufPrint(&summary_bytes, "{d} in port, {d} waiting, berths {d}% used", .{ counts.in_port, counts.waiting, counts.berth_use_percent }) catch "";
                var copied_bytes: [200]u8 = undefined;
                const copied = std.fmt.bufPrint(&copied_bytes, "Saltmere at {f}: {s}.", .{ Clock.of(snapshot.timeOfDay(), shell.units), summary }) catch summary;
                var message_bytes: [200]u8 = undefined;
                const message = if (shell.host_services.copy(.copy_summary, copied))
                    std.fmt.bufPrint(&message_bytes, "Copied the summary: {s}.", .{summary}) catch "Copied."
                else
                    std.fmt.bufPrint(&message_bytes, "Summary: {s}. This host gives Berthline no clipboard.", .{summary}) catch "Summary kept.";
                _ = page.toasts.push(.{ .message = message });
            }

            /// The host's answer to a copy or to the report's save dialog.
            pub fn receiveHostReply(page: *Dashboard, request: host_services.Request, reply: *const host_services.Reply) void {
                if (request != .save_report) {
                    if (reply.kind == .failed) _ = page.toasts.push(.{ .tone = .danger, .message = "The host's clipboard did not take it." });
                    return;
                }
                switch (reply.kind) {
                    .files_chosen => {
                        var paths = reply.paths();
                        const path = paths.next() orelse return page.keepReportForCopy("It is kept for Copy.");
                        @memcpy(page.save_path_bytes[0..path.len], path);
                        page.save_path_len = path.len;
                        page.save_pending = true;
                    },
                    .canceled => page.keepReportForCopy("It is kept for Copy."),
                    .failed => page.keepReportForCopy("The host could not open a save dialog, so it is kept for Copy."),
                    else => {},
                }
            }

            fn saveReport(page: *Dashboard, shell: *const Shell) void {
                page.save_pending = false;
                const path = page.save_path_bytes[0..page.save_path_len];
                const name = path[if (std.mem.lastIndexOfAny(u8, path, "/\\")) |slash| slash + 1 else 0..];
                var message_bytes: [200]u8 = undefined;
                const files = shell.host_services.files orelse return page.keepReportForCopy("This host writes no files for Berthline, so it is kept for Copy.");
                files.write(path, page.report()) catch |err| {
                    const why = std.fmt.bufPrint(&message_bytes, "Saving {s} failed ({t}), so it is kept for Copy.", .{ name, err }) catch "Saving it failed, so it is kept for Copy.";
                    return page.keepReportForCopy(why);
                };
                const message = std.fmt.bufPrint(&message_bytes, "Saved the shift report, {d} lines, as {s}.", .{ page.report_lines, name }) catch "Saved the shift report.";
                _ = page.toasts.push(.{ .tone = .success, .message = message });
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
                written.print("Berthline shift report, {s}, {f}\n", .{ snapshot.scenario().name, Clock.of(snapshot.timeOfDay(), shell.units) }) catch return;
                lines += 1;
                written.print("In port {d} · waiting {d} · berths {d}% used · crane moves {d}/h · grid {d}%\n", .{ counts.in_port, counts.waiting, counts.berth_use_percent, page.history.craneMovesPerHour(snapshot.now, counts.crane_moves_total), counts.grid_percent }) catch return;
                lines += 1;
                for (snapshot.berths, port.berth_plans) |berth, plan| {
                    if (snapshot.vesselBySerial(berth.occupant)) |vessel| {
                        written.print("{s} MV {f}, {s}, {d} of {d} moves\n", .{ plan.name, vessel.name, phaseWord(vessel), vessel.discharged, vessel.moves }) catch return;
                    } else written.print("{s} free\n", .{plan.name}) catch return;
                    lines += 1;
                }
            }
        };
    };
}
