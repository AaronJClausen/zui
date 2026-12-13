const std = @import("std");
const zui = @import("zui");
const portal_file = @This();
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Units = @import("../shared.zig").Units;
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;

const Date = zui_widgets_data.Date;
const Time = zui_widgets_data.Time;
const TideWindow = port_feed.TideWindow;

/// The port counts its seconds from midnight of this day.
pub const first_port_day: Date = .{ .year = 2026, .month = 12, .day = 1 };
const seconds_per_day = port.seconds_per_day;
const seconds_per_hour = std.time.s_per_hour;
const port_time_ahead_of_utc = seconds_per_hour;
const arrival_step_minutes = 15;
const captain_vessels_most = 8;
const vessel_label_capacity = 40;
/// The requests and drafts *My requests* keeps; a new one past them takes
/// the oldest one's place.
pub const requests_most = 4;
const contact_capacity = 96;
const notes_capacity = 240;
const manifest_name_capacity = 96;
const speed_samples_most = 16;
const speed_sample_seconds = 1800;
const tide_chart_points = 13;
const tide_chart_hours_before = 6;
const passage_days = 4;
const side_column_width = 360;
const voyage_column_width = 320;
const centimetres_per_second_per_knot = 51.444;
const decimetres_per_nautical_mile = 18_520;
/// Within this many minutes of her booking a ship is on schedule.
const on_schedule_minutes = 5;
const tariff_url = "https://saltmere.example/tariff";

const line_colors = [_]zui.Color{ .rgb(0x1d3f6e), .rgb(0xc8102e), .rgb(0xf2b700), .rgb(0x2e9e6a), .rgb(0xf4f4f8), .rgb(0x15151c) };
const last_ports = [_][]const u8{ "Rotterdam", "Antwerp", "Le Havre", "Bilbao", "Gothenburg", "Hamburg", "Felixstowe" };
const compass_points = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };

const hour_labels = labels: {
    var labels: [24][]const u8 = undefined;
    for (&labels, 0..) |*label, hour| label.* = std.fmt.comptimePrint("{d:0>2}", .{hour});
    break :labels labels;
};

const ids = zui.ids(.{
    "captain.request",
    "captain.vessel",
    "captain.length",
    "captain.draft",
    "captain.arrival_date",
    "captain.arrival_time",
    "captain.window_opens",
    "captain.window_closes",
    "captain.cargo",
    "captain.pilot",
    "captain.tugs",
    "captain.fresh_water",
    "captain.shore_power",
    "captain.dangerous_goods",
    "captain.dg_manifest",
    "captain.contact",
    "captain.notes",
    "captain.tariff",
    "captain.tariff_link",
    "captain.save",
    "captain.submit",
    "captain.requests",
    "captain.tide_chart",
    "captain.route",
    "captain.passage",
    "captain.planned_speed",
    "captain.progress",
    "captain.to_go",
    "captain.speed",
    "captain.wind",
    "captain.sea",
    "captain.eta",
    "captain.running",
    "captain.passage_done",
    "captain.delay_reason",
    "captain.delay_date",
    "captain.delay_time",
    "captain.report_delay",
    "captain.voyage_side",
    "captain.speed_chart",
    "captain.line_color",
});

/// The request form's scroll area, holding every field.
pub const request_form_id = ids.@"captain.request";
/// The *Vessel* dropdown of the captain's own vessels.
pub const vessel_id = ids.@"captain.vessel";
pub const arrival_date_id = ids.@"captain.arrival_date";
pub const arrival_time_id = ids.@"captain.arrival_time";
pub const cargo_id = ids.@"captain.cargo";
/// The `numberStepper` of the tugs she asks for.
pub const tugs_id = ids.@"captain.tugs";
/// The disclosure of the dangerous goods, and the drop zone it opens for
/// their manifest.
pub const dangerous_goods_id = ids.@"captain.dangerous_goods";
pub const manifest_drop_id = ids.@"captain.dg_manifest";
/// The contact's `textField`.
pub const contact_id = ids.@"captain.contact";
pub const notes_id = ids.@"captain.notes";
/// The checkbox accepting the tariff, and its link.
pub const tariff_id = ids.@"captain.tariff";
pub const tariff_link_id = ids.@"captain.tariff_link";
pub const save_id = ids.@"captain.save";
pub const submit_id = ids.@"captain.submit";
/// *My requests*, the side column; each entry is `requestEntryId(index)`.
pub const requests_id = ids.@"captain.requests";
pub const tide_chart_id = ids.@"captain.tide_chart";
/// The voyage plan's `calendar` of the passage.
pub const passage_id = ids.@"captain.passage";
pub const delay_reason_id = ids.@"captain.delay_reason";
pub const delay_date_id = ids.@"captain.delay_date";
pub const delay_time_id = ids.@"captain.delay_time";
pub const report_delay_id = ids.@"captain.report_delay";
pub const speed_chart_id = ids.@"captain.speed_chart";
/// The `colorPicker` of the operator's line color.
pub const line_color_id = ids.@"captain.line_color";

/// The strip under the title bar that shows while the portal does, and its
/// button back to the harbourmaster's pages.
pub const role_strip_id: zui.Id = .of("role_strip");
pub const role_strip_switch_id = role_strip_id.child("switch");

/// An entry of *My requests*; a draft's *Open* button is its `child("open")`.
pub fn requestEntryId(index: usize) zui.Id {
    return .indexed("captain.request_entry", index);
}

/// What she carries, as the request names it.
pub const Cargo = enum {
    containers,
    bulk,
    reefer,
    @"ro-ro",

    fn of(kind: port.Kind) Cargo {
        return switch (kind) {
            .container => .containers,
            .bulk => .bulk,
            .reefer => .reefer,
            .ro_ro => .@"ro-ro",
        };
    }
};

/// Why a master reports her ship late.
pub const DelayReason = enum { weather, engine, cargo_work, waiting_for_orders };

/// Text kept in fixed bytes, cut at a character boundary when it is longer.
fn Kept(comptime capacity: usize) type {
    return struct {
        const Self = @This();

        bytes: [capacity]u8 = undefined,
        len: usize = 0,

        fn set(kept: *Self, text: []const u8) void {
            var len = @min(text.len, capacity);
            while (len > 0 and len < text.len and text[len] & 0xc0 == 0x80) len -= 1;
            @memcpy(kept.bytes[0..len], text[0..len]);
            kept.len = len;
        }

        fn slice(kept: *const Self) []const u8 {
            return kept.bytes[0..kept.len];
        }
    };
}

/// The fields of a berth request that are not its texts.
pub const Form = struct {
    serial: u32 = 0,
    arrival_date: Date = first_port_day,
    arrival_time: Time = .{ .hour = 12, .minute = 0 },
    cargo: Cargo = .containers,
    pilot: bool = true,
    tugs: u8 = 0,
    fresh_water: bool = false,
    shore_power: bool = true,
    dangerous_goods_open: bool = false,
    manifest: Kept(manifest_name_capacity) = .{},
    tariff_accepted: bool = false,
};

/// A draft is kept for the session only; a sent request is the port's.
pub const RequestStatus = enum { draft, sent };

/// The berth and the time the harbourmaster gave a request.
pub const Confirmation = struct { berth: u8, at: u32 };

/// A request of *My requests*: a draft kept for the session, or one sent
/// to the port, whose state the model reports.
pub const Request = struct {
    status: RequestStatus,
    form: Form,
    contact: Kept(contact_capacity) = .{},
    notes: Kept(notes_capacity) = .{},
    arrival: u32,
    refusal: ?port.Refusal = null,
    confirmation: ?Confirmation = null,
};

/// What a reported delay did to her tide window.
pub const DelayOutcome = union(enum) {
    none,
    /// She still arrives before the window she had closes.
    kept: TideWindow,
    /// She arrives after it closes; `next` is the one she makes instead.
    lost: struct { window: TideWindow, next: ?TideWindow },
    /// She had no tide window before the delay either.
    no_window,
    refused: port.Refusal,
};

const SpeedSamples = struct {
    serial: u32 = 0,
    planned: [speed_samples_most]f32 = undefined,
    actual: [speed_samples_most]f32 = undefined,
    count: usize = 0,
    sampled_at: u32 = 0,

    fn add(samples: *SpeedSamples, now: u32, vessel: *const port.Vessel) void {
        if (samples.serial != vessel.serial) samples.* = .{ .serial = vessel.serial };
        if (samples.count != 0 and now < samples.sampled_at + speed_sample_seconds) return;
        if (samples.count == speed_samples_most) {
            std.mem.copyForwards(f32, samples.planned[0 .. speed_samples_most - 1], samples.planned[1..]);
            std.mem.copyForwards(f32, samples.actual[0 .. speed_samples_most - 1], samples.actual[1..]);
            samples.count -= 1;
        }
        samples.planned[samples.count] = knotsOf(vessel.planned_speed_centimetres_per_second);
        samples.actual[samples.count] = knotsOf(vessel.speed_centimetres_per_second);
        samples.count += 1;
        samples.sampled_at = now;
    }
};

/// The vessels whose masters use the portal, in the snapshot's order.
const CaptainVessels = struct {
    vessels: [captain_vessels_most]*const port.Vessel = undefined,
    count: usize = 0,
    label_bytes: [captain_vessels_most][vessel_label_capacity]u8 = undefined,
    label_slices: [captain_vessels_most][]const u8 = undefined,

    fn of(snapshot: *const port_feed.Snapshot) CaptainVessels {
        var found: CaptainVessels = .{};
        for (snapshot.vesselList()) |*vessel| {
            if (!vessel.master_files_request or vessel.phase == .departed or found.count == captain_vessels_most) continue;
            found.vessels[found.count] = vessel;
            found.count += 1;
        }
        return found;
    }

    fn indexOf(found: *const CaptainVessels, serial: u32) ?usize {
        for (found.vessels[0..found.count], 0..) |vessel, index| {
            if (vessel.serial == serial) return index;
        }
        return null;
    }

    fn labels(found: *CaptainVessels) []const []const u8 {
        for (found.vessels[0..found.count], 0..) |vessel, index| {
            found.label_slices[index] = messages_module.textOf(vessel.name, &found.label_bytes[index]);
        }
        return found.label_slices[0..found.count];
    }
};

/// The captain's vessel, as the role strip names her: the first whose
/// master uses the portal, or none.
pub fn captainVessel(snapshot: *const port_feed.Snapshot) ?*const port.Vessel {
    const found: CaptainVessels = .of(snapshot);
    return if (found.count == 0) null else found.vessels[0];
}

/// `seconds` of port time as the clock shows them under `units`.
const Clock = struct {
    hour: u32,
    minute: u32,
    suffix: []const u8,

    fn of(seconds: u32, units: Units) Clock {
        const shown = switch (units.clock) {
            .port_time => seconds,
            .utc => seconds + seconds_per_day - port_time_ahead_of_utc,
        } % seconds_per_day;
        const hour = shown / seconds_per_hour;
        const minute = shown / std.time.s_per_min % 60;
        return switch (units.hours) {
            .twenty_four => .{ .hour = hour, .minute = minute, .suffix = if (units.clock == .utc) " UTC" else "" },
            .twelve => .{ .hour = if (hour % 12 == 0) 12 else hour % 12, .minute = minute, .suffix = if (hour < 12) " AM" else " PM" },
        };
    }

    fn widest(units: Units) []const u8 {
        return if (units.hours == .twelve) "88:88 PM" else if (units.clock == .utc) "88:88 UTC" else "88:88";
    }

    fn print(clock: Clock, buffer: []u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, clock.suffix }) catch "";
    }
};

const Depth = struct {
    value: f32,
    unit: []const u8,

    fn ofMillimetres(millimetres: i64, units: Units) Depth {
        const metres = @as(f32, @floatFromInt(millimetres)) / 1000;
        return switch (units.depth) {
            .metres => .{ .value = metres, .unit = "m" },
            .feet => .{ .value = metres * 3.28084, .unit = "ft" },
        };
    }
};

fn knotsOf(centimetres_per_second: u16) f32 {
    return @as(f32, @floatFromInt(centimetres_per_second)) / centimetres_per_second_per_knot;
}

/// The port's seconds at `time` on `date`; null before the port's first day.
fn secondsAt(date: Date, time: Time) ?u32 {
    const day = date.dayNumber() - first_port_day.dayNumber();
    if (day < 0) return null;
    return std.math.cast(u32, day * seconds_per_day + @as(i64, time.minutesOfDay()) * std.time.s_per_min);
}

fn dateOf(seconds: u32) Date {
    return first_port_day.addDays(seconds / seconds_per_day);
}

fn timeOf(seconds: u32) Time {
    return .fromMinutes(@intCast(seconds % seconds_per_day / std.time.s_per_min));
}

fn daysAhead(seconds: u32, now: u32) u32 {
    return seconds / seconds_per_day -| now / seconds_per_day;
}

fn fileName(path: []const u8) []const u8 {
    const separator = std.mem.lastIndexOfAny(u8, path, "/\\") orelse return path;
    return path[separator + 1 ..];
}

fn emailLooksWhole(address: []const u8) bool {
    const at = std.mem.indexOfScalar(u8, address, '@') orelse return false;
    return at > 0 and std.mem.indexOfScalarPos(u8, address, at, '.') != null and address[address.len - 1] != '.';
}

pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const views_of = kit.zui_widgets_views.of;
    return struct {
        /// The captain portal: the same Berthline in the master's role.
        /// *Request a berth* files her request with the port, and *My
        /// requests* follows it to the harbourmaster's confirmation; the
        /// *Voyage plan* shows her passage as the model sails it, and
        /// reports a delay. Both pages share her vessel and her draft.
        pub const CaptainPortal = struct {
            /// The pages' element ids and types, for a test or a page that
            /// reaches into the portal.
            pub const parts = portal_file;

            run: u32 = 0,
            form: Form = .{},
            contact_bytes: [contact_capacity]u8 = undefined,
            contact: zui_widgets.EditableText = .{ .buffer = &.{} },
            notes_bytes: [notes_capacity]u8 = undefined,
            notes: zui_widgets.EditableText = .{ .buffer = &.{} },
            requests: [requests_most]Request = undefined,
            request_count: usize = 0,
            /// The tour's command ring was full when *Submit* was chosen.
            submit_refused: bool = false,
            tariff_opened: bool = false,
            choosing_manifest: bool = false,

            passage_for: u32 = 0,
            passage: zui_widgets_data.DateRange = .{ .start = first_port_day, .end = first_port_day },
            passage_last_chosen: Date = first_port_day,
            delay_reason: DelayReason = .weather,
            delay_date: Date = first_port_day,
            delay_time: Time = .{ .hour = 12, .minute = 0 },
            /// The delay sent and not yet answered, with the window she had.
            delay_pending: ?struct { serial: u32, window: ?TideWindow } = null,
            delay_outcome: DelayOutcome = .none,
            speeds: SpeedSamples = .{},
            /// The operator's line color, which the Harbour map draws her
            /// track in.
            line_color: zui.Color = line_colors[0],
            followed_this_frame: bool = false,

            /// Points the texts at their buffers; the portal stays put from
            /// here on.
            pub fn init(portal: *CaptainPortal) void {
                portal.contact = .init(&portal.contact_bytes, "");
                portal.notes = .init(&portal.notes_bytes, "");
            }

            /// The requests and drafts *My requests* lists, oldest first.
            pub fn requestList(portal: *const CaptainPortal) []const Request {
                return portal.requests[0..portal.request_count];
            }

            /// Follows the port on frames that showed neither page.
            pub fn afterFrame(portal: *CaptainPortal, _: *const Ui, shell: *const Shell) void {
                if (!portal.followed_this_frame) portal.follow(shell);
                portal.followed_this_frame = false;
            }

            /// *Request a berth*: her vessel, arrival, cargo, services,
            /// dangerous goods and contact, with *My requests* beside.
            pub fn declareRequest(portal: *CaptainPortal, ui: *Ui, shell: *const Shell) void {
                portal.followOnce(shell);
                var vessels: CaptainVessels = .of(shell.port.snapshot);
                const vessel = portal.chooseVessel(&vessels) orelse return noVessel(ui, shell);
                if (portal.form.serial != vessel.serial) portal.prepareForm(shell.port.snapshot, vessel);
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 16 } });
                defer ui.close();
                portal.requestForm(ui, shell, &vessels, vessel);
                portal.requestsColumn(ui, shell, vessel);
            }

            /// *Voyage plan*: her route and passage, her progress as the
            /// model sails her, a delay to report, and her speed.
            pub fn declareVoyagePlan(portal: *CaptainPortal, ui: *Ui, shell: *const Shell) void {
                portal.followOnce(shell);
                var vessels: CaptainVessels = .of(shell.port.snapshot);
                const vessel = portal.chooseVessel(&vessels) orelse return noVessel(ui, shell);
                if (portal.passage_for != vessel.serial) portal.preparePassage(shell.port.snapshot, vessel);
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 16 } });
                defer ui.close();
                portal.route(ui, shell, vessel);
                portal.progress(ui, shell, vessel);
                portal.speedAndLine(ui, shell);
            }

            fn followOnce(portal: *CaptainPortal, shell: *const Shell) void {
                if (!portal.followed_this_frame) portal.follow(shell);
                portal.followed_this_frame = true;
            }

            /// Takes in the port's events and state since the frame before:
            /// refusals, the delay's answer, confirmations and her speed.
            fn follow(portal: *CaptainPortal, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != portal.run) portal.restart(snapshot.run);
                for (shell.port.events) |event| switch (event.kind) {
                    .command_refused => portal.noteRefusal(event.vessel, @enumFromInt(event.value)),
                    .delay_reported => portal.settleDelay(snapshot, event.vessel),
                    else => {},
                };
                for (portal.requests[0..portal.request_count]) |*request| {
                    if (request.status != .sent or request.confirmation != null) continue;
                    const vessel = snapshot.vesselBySerial(request.form.serial) orelse continue;
                    const confirmed = switch (vessel.phase) {
                        .queued, .cleared, .berthing, .working => true,
                        else => false,
                    };
                    const berth = vessel.berth orelse continue;
                    if (!confirmed) continue;
                    const window = snapshot.nextTideWindow(vessel.draft_decimetres, @max(snapshot.now, vessel.estimated_eta));
                    request.confirmation = .{ .berth = berth, .at = if (window) |open| open.opens else vessel.estimated_eta };
                }
                if (captainVessel(snapshot)) |vessel| portal.speeds.add(snapshot.now, vessel);
            }

            fn restart(portal: *CaptainPortal, run: u32) void {
                portal.run = run;
                portal.form = .{};
                portal.contact.set("");
                portal.notes.set("");
                portal.request_count = 0;
                portal.submit_refused = false;
                portal.passage_for = 0;
                portal.delay_pending = null;
                portal.delay_outcome = .none;
                portal.speeds = .{};
            }

            fn noteRefusal(portal: *CaptainPortal, serial: u32, refusal: port.Refusal) void {
                if (portal.delay_pending) |pending| if (pending.serial == serial) {
                    portal.delay_pending = null;
                    portal.delay_outcome = .{ .refused = refusal };
                    return;
                };
                for (portal.requests[0..portal.request_count]) |*request| {
                    if (request.status == .sent and request.form.serial == serial and request.confirmation == null) request.refusal = refusal;
                }
            }

            fn settleDelay(portal: *CaptainPortal, snapshot: *const port_feed.Snapshot, serial: u32) void {
                const pending = portal.delay_pending orelse return;
                if (pending.serial != serial) return;
                portal.delay_pending = null;
                const vessel = snapshot.vesselBySerial(serial) orelse return;
                const window = pending.window orelse {
                    portal.delay_outcome = .no_window;
                    return;
                };
                portal.delay_outcome = if (vessel.estimated_eta < window.closes)
                    .{ .kept = window }
                else
                    .{ .lost = .{ .window = window, .next = snapshot.nextTideWindow(vessel.draft_decimetres, vessel.estimated_eta) } };
            }

            fn chooseVessel(portal: *const CaptainPortal, vessels: *const CaptainVessels) ?*const port.Vessel {
                if (vessels.count == 0) return null;
                return vessels.vessels[vessels.indexOf(portal.form.serial) orelse 0];
            }

            fn prepareForm(portal: *CaptainPortal, snapshot: *const port_feed.Snapshot, vessel: *const port.Vessel) void {
                const arrival = @max(vessel.booked_eta, snapshot.now);
                portal.form = .{
                    .serial = vessel.serial,
                    .arrival_date = dateOf(arrival),
                    .arrival_time = timeOf(arrival),
                    .cargo = .of(vessel.kind),
                    .tugs = snapshot.minimumTugsAt(vessel.length_metres, arrival),
                };
                portal.contact.set("");
                portal.notes.set("");
                portal.submit_refused = false;
            }

            fn preparePassage(portal: *CaptainPortal, snapshot: *const port_feed.Snapshot, vessel: *const port.Vessel) void {
                portal.passage_for = vessel.serial;
                const arrives = dateOf(vessel.booked_eta);
                portal.passage = .{ .start = arrives.addDays(-passage_days), .end = arrives };
                portal.passage_last_chosen = arrives;
                const later = @max(vessel.estimated_eta, snapshot.now) + seconds_per_hour;
                portal.delay_date = dateOf(later);
                portal.delay_time = timeOf(later);
                portal.delay_outcome = .none;
            }

            const Problems = struct {
                already_filed: bool,
                arrival_past: bool,
                least_tugs: u8,
                too_few_tugs: bool,
                contact_invalid: bool,
                tariff_unaccepted: bool,

                fn none(problems: Problems) bool {
                    return !(problems.already_filed or problems.arrival_past or problems.too_few_tugs or problems.contact_invalid or problems.tariff_unaccepted);
                }
            };

            fn problemsOf(portal: *const CaptainPortal, snapshot: *const port_feed.Snapshot, vessel: *const port.Vessel, arrival: ?u32) Problems {
                const least_tugs = snapshot.minimumTugsAt(vessel.length_metres, arrival orelse snapshot.now);
                return .{
                    .already_filed = vessel.phase != .announced,
                    .arrival_past = if (arrival) |at| at < snapshot.now else true,
                    .least_tugs = least_tugs,
                    .too_few_tugs = portal.form.tugs < least_tugs,
                    .contact_invalid = !emailLooksWhole(portal.contact.slice()),
                    .tariff_unaccepted = !portal.form.tariff_accepted,
                };
            }

            fn requestForm(portal: *CaptainPortal, ui: *Ui, shell: *const Shell, vessels: *CaptainVessels, vessel: *const port.Vessel) void {
                const widgets = shell.widgets;
                const data = kit.zui_widgets_data.of(widgets);
                const snapshot = shell.port.snapshot;
                const form = &portal.form;
                const area = widgets.scrollArea(ui, request_form_id, .{ .child_gap = 12, .padding = .{ .right = 12 }, .label = shell.message(.request_berth_title, .{}) });
                defer area.end(ui);
                widgets.labelWith(ui, shell.message(.captain_request_heading, .{}), .{ .role = .title });

                widgets.labeledRow(ui, shell.message(.captain_vessel, .{}));
                ui.wrapChildren();
                var chosen = vessels.indexOf(vessel.serial) orelse 0;
                if (widgets.dropdown(ui, vessel_id, &chosen, vessels.labels(), .{ .label = shell.message(.captain_vessel, .{}) })) form.serial = vessels.vessels[chosen].serial;
                shell.label(ui, .caption, shell.message(.captain_loa, .{}));
                widgets.readout(ui, ids.@"captain.length", .{ .widest = "888", .unit = "m", .label = shell.message(.captain_length_overall, .{}) }, "{d}", .{vessel.length_metres});
                shell.label(ui, .caption, shell.message(.captain_draft_caption, .{}));
                const draft: Depth = .ofMillimetres(@as(i64, vessel.draft_decimetres) * 100, shell.units);
                widgets.readout(ui, ids.@"captain.draft", .{ .widest = "88.8", .unit = draft.unit, .overflow = "deep", .label = shell.message(.captain_draft_label, .{}) }, "{d:.1}", .{draft.value});
                shell.label(ui, .caption, shell.message(.captain_from_register, .{}));
                ui.close();

                const today = dateOf(snapshot.now);
                widgets.labeledRow(ui, shell.message(.captain_arrival, .{}));
                ui.wrapChildren();
                _ = data.datePicker(ui, arrival_date_id, &form.arrival_date, .{ .today = today, .earliest = today, .label = shell.message(.captain_arrival_date, .{}) });
                _ = data.timePicker(ui, arrival_time_id, &form.arrival_time, .{ .step_minutes = arrival_step_minutes, .label = shell.message(.captain_arrival_time, .{}) });
                ui.close();
                const arrival = secondsAt(form.arrival_date, form.arrival_time);
                const problems = portal.problemsOf(snapshot, vessel, arrival);
                widgets.labeledRow(ui, shell.message(.captain_tide_window, .{}));
                ui.wrapChildren();
                tideWindowNote(ui, shell, vessel, arrival orelse snapshot.now);
                ui.close();
                if (problems.arrival_past) fieldError(ui, shell, shell.message(.captain_arrival_passed, .{}));

                widgets.labeledRow(ui, shell.message(.captain_cargo, .{}));
                _ = widgets.segmented(ui, cargo_id, &form.cargo, .{ .label = shell.message(.captain_cargo, .{}), .labels = shell.tagLabels(Cargo, "captain_cargo_kind_", "") });
                ui.close();

                widgets.labeledRow(ui, shell.message(.captain_services, .{}));
                ui.wrapChildren();
                _ = widgets.checkbox(ui, ids.@"captain.pilot", shell.message(.captain_pilot, .{}), &form.pilot, .{});
                shell.label(ui, .body, shell.message(.captain_tugs, .{}));
                _ = widgets.numberStepper(ui, tugs_id, &form.tugs, .{ .min = 0, .max = port.tug_count, .unit = shell.message(.captain_tugs_unit, .{}), .label = shell.message(.captain_tugs, .{}) });
                _ = widgets.checkbox(ui, ids.@"captain.fresh_water", shell.message(.captain_fresh_water, .{}), &form.fresh_water, .{});
                _ = widgets.checkbox(ui, ids.@"captain.shore_power", shell.message(.captain_shore_power, .{}), &form.shore_power, .{});
                ui.close();
                if (problems.too_few_tugs) {
                    var clock_bytes: [16]u8 = undefined;
                    const at = Clock.of(arrival orelse snapshot.now, shell.units).print(&clock_bytes);
                    fieldError(ui, shell, shell.message(.captain_too_few_tugs, .{ .least = problems.least_tugs, .length = vessel.length_metres, .time = at }));
                }

                _ = widgets.disclosure(ui, dangerous_goods_id, shell.message(.captain_dangerous_goods, .{}), &form.dangerous_goods_open);
                if (form.dangerous_goods_open) portal.dangerousGoods(ui, shell, data);

                _ = widgets.textField(ui, contact_id, &portal.contact, .{
                    .label = shell.message(.captain_contact, .{}),
                    .show_label = true,
                    .placeholder = "name@your-ship.example",
                    .help = shell.message(.captain_contact_help, .{}),
                    .error_message = if (problems.contact_invalid) shell.message(.captain_contact_error, .{}) else "",
                });
                _ = widgets.textField(ui, notes_id, &portal.notes, .{ .label = shell.message(.captain_notes, .{}), .show_label = true, .placeholder = shell.message(.captain_notes_placeholder, .{}) });

                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    _ = widgets.checkbox(ui, tariff_id, shell.message(.captain_tariff_accept, .{}), &form.tariff_accepted, .{});
                    if (widgets.link(ui, tariff_link_id, shell.message(.captain_read_them, .{}), tariff_url)) portal.tariff_opened = true;
                }
                if (portal.tariff_opened) widgets.labelWith(ui, shell.message(.captain_tariff_opened, .{ .url = tariff_url }), .{ .role = .caption, .tone = .accent, .wrap = .words });

                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.spacer(ui);
                    if (widgets.button(ui, save_id, shell.message(.captain_save_draft, .{}), .{ .variant = .secondary })) portal.keep(.draft, arrival orelse snapshot.now);
                    if (widgets.button(ui, submit_id, shell.message(.captain_submit, .{}), .{ .disabled = !problems.none() })) portal.submit(shell, arrival.?);
                }
                if (problems.already_filed) widgets.labelWith(ui, shell.message(.captain_already_filed, .{}), .{ .role = .caption, .tone = .muted });
                if (portal.submit_refused) fieldError(ui, shell, shell.message(.captain_queue_full, .{}));
            }

            fn tideWindowNote(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel, arrival: u32) void {
                const snapshot = shell.port.snapshot;
                const window = snapshot.nextTideWindow(vessel.draft_decimetres, arrival) orelse {
                    shell.labelColored(ui, .caption, shell.colors.get(.on_warning_container), shell.message(.captain_no_tide, .{}));
                    return;
                };
                shell.label(ui, .caption, shell.message(.captain_earliest, .{}));
                clockReadout(ui, shell, ids.@"captain.window_opens", window.opens, shell.message(.captain_window_opens, .{}));
                shell.label(ui, .caption, shell.message(.captain_window_to, .{}));
                clockReadout(ui, shell, ids.@"captain.window_closes", window.closes, shell.message(.captain_window_closes, .{}));
                if (window.opens > arrival) shell.label(ui, .caption, shell.message(.captain_waits_at_anchor, .{}));
            }

            fn dangerousGoods(portal: *CaptainPortal, ui: *Ui, shell: *const Shell, data: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = .{ .left = 24 }, .child_gap = 6 } });
                defer ui.close();
                if (data.dropZone(ui, manifest_drop_id, void, .{ .accept = &.{".pdf"}, .message = shell.message(.captain_drop_manifest, .{}) })) |drop| switch (drop) {
                    .files => |files| {
                        var paths = files.paths();
                        while (paths.next()) |path| portal.form.manifest.set(fileName(path));
                    },
                    .browse => portal.choosing_manifest = true,
                    .payload => {},
                };
                if (portal.form.manifest.len != 0) {
                    shell.label(ui, .caption, shell.message(.captain_attached, .{ .name = portal.form.manifest.slice() }));
                } else {
                    widgets.labelWith(ui, shell.message(.captain_dg_help, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                }
                if (portal.choosing_manifest) widgets.labelWith(ui, shell.message(.captain_file_chooser, .{}), .{ .role = .caption, .tone = .accent });
            }

            fn submit(portal: *CaptainPortal, shell: *const Shell, arrival: u32) void {
                portal.submit_refused = !shell.port.submit(.{ .request_berth = .{ .vessel = portal.form.serial, .eta = arrival, .tugs = portal.form.tugs } });
                if (!portal.submit_refused) portal.keep(.sent, arrival);
            }

            /// Keeps the form in *My requests*, in place of the vessel's
            /// draft, or of the oldest entry once they are full.
            fn keep(portal: *CaptainPortal, status: RequestStatus, arrival: u32) void {
                const slot = for (portal.requests[0..portal.request_count], 0..) |request, index| {
                    if (request.form.serial == portal.form.serial and request.status == .draft) break index;
                } else slot: {
                    if (portal.request_count == requests_most) {
                        std.mem.copyForwards(Request, portal.requests[0 .. requests_most - 1], portal.requests[1..]);
                        portal.request_count -= 1;
                    }
                    portal.request_count += 1;
                    break :slot portal.request_count - 1;
                };
                const kept = &portal.requests[slot];
                kept.* = .{ .status = status, .form = portal.form, .arrival = arrival };
                kept.contact.set(portal.contact.slice());
                kept.notes.set(portal.notes.slice());
            }

            fn reopen(portal: *CaptainPortal, request: *const Request) void {
                portal.form = request.form;
                portal.contact.set(request.contact.slice());
                portal.notes.set(request.notes.slice());
            }

            fn requestsColumn(portal: *CaptainPortal, ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                const area = widgets.scrollArea(ui, requests_id, .{ .width = .fixed(side_column_width), .child_gap = 10, .label = shell.message(.captain_my_requests, .{}) });
                defer area.end(ui);
                widgets.labelWith(ui, shell.message(.captain_my_requests, .{}), .{ .role = .title });
                if (portal.request_count == 0) widgets.labelWith(ui, shell.message(.captain_nothing_saved, .{}), .{ .role = .caption, .tone = .muted });
                var charted: ?*const Request = null;
                for (portal.requests[0..portal.request_count], 0..) |*request, index| {
                    if (requestEntry(ui, shell, request, index)) portal.reopen(request);
                    if (request.status == .sent and request.form.serial == vessel.serial) charted = request;
                }

                widgets.divider(ui, .{});
                widgets.labelWith(ui, shell.message(.captain_tide_on_arrival, .{}), .{ .role = .title });
                tideChart(ui, shell, vessel, portal.chartedTime(charted) orelse snapshot.now);
            }

            /// The confirmed time of `charted`, else its arrival, else the
            /// form's arrival.
            fn chartedTime(portal: *const CaptainPortal, charted: ?*const Request) ?u32 {
                const request = charted orelse return secondsAt(portal.form.arrival_date, portal.form.arrival_time);
                return if (request.confirmation) |confirmation| confirmation.at else request.arrival;
            }

            /// True when its *Open* is chosen.
            fn requestEntry(ui: *Ui, shell: *const Shell, request: *const Request, index: usize) bool {
                const widgets = shell.widgets;
                const colors = shell.colors;
                const snapshot = shell.port.snapshot;
                const id = requestEntryId(index);
                ui.open(.{
                    .id = id,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = .all(10), .child_gap = 4 },
                    .decoration = .{ .background = colors.get(.surface), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(6), .corner_shape = kit.panel_corner_shape },
                });
                defer ui.close();
                var opened = false;
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    const vessel = snapshot.vesselBySerial(request.form.serial);
                    var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    if (vessel) |named| shell.label(ui, .body, messages_module.textOf(named.name, &name_bytes)) else shell.label(ui, .body, shell.message(.captain_vessel_gone, .{}));
                    shell.spacer(ui);
                    if (request.status == .draft) opened = widgets.button(ui, id.child("open"), shell.message(.captain_open, .{}), .{ .variant = .tertiary, .size = .small });
                }
                var arrival_bytes: [zui_widgets_data.iso_date_text_capacity]u8 = undefined;
                var clock_bytes: [16]u8 = undefined;
                shell.label(ui, .caption, shell.message(.captain_request_arrival, .{ .date = dateOf(request.arrival).isoText(&arrival_bytes), .time = Clock.of(request.arrival, shell.units).print(&clock_bytes), .tugs = request.form.tugs }));
                const status = describeStatus(shell.messages, request, snapshot, shell.units);
                const confirmed = request.confirmation != null and request.status == .sent;
                shell.labelColored(ui, .body, if (confirmed) shell.colors.get(.on_success_container) else if (request.refusal != null) shell.colors.get(.on_danger_container) else shell.colors.get(.on_surface), status);
                return opened;
            }

            fn route(portal: *CaptainPortal, ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
                const widgets = shell.widgets;
                const data = kit.zui_widgets_data.of(widgets);
                const snapshot = shell.port.snapshot;
                const area = widgets.scrollArea(ui, ids.@"captain.route", .{ .width = .fixed(voyage_column_width), .child_gap = 10, .label = shell.message(.captain_route, .{}) });
                defer area.end(ui);
                widgets.labelWith(ui, shell.message(.captain_route, .{}), .{ .role = .title });
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                shell.label(ui, .body, shell.message(.captain_route_line, .{ .vessel = messages_module.textOf(vessel.name, &name_bytes), .origin = last_ports[vessel.serial % last_ports.len] }));
                _ = data.calendar(ui, passage_id, &portal.passage_last_chosen, .{ .range = &portal.passage, .today = dateOf(snapshot.now), .label = shell.message(.captain_passage, .{}) });
                var start_bytes: [zui_widgets_data.iso_date_text_capacity]u8 = undefined;
                var end_bytes: [zui_widgets_data.iso_date_text_capacity]u8 = undefined;
                const days = portal.passage.end.dayNumber() - portal.passage.start.dayNumber();
                shell.label(ui, .caption, shell.message(.captain_passage_days, .{ .start = portal.passage.start.isoText(&start_bytes), .end = portal.passage.end.isoText(&end_bytes), .days = days }));
                widgets.labeledRow(ui, shell.message(.captain_planned_speed, .{}));
                widgets.readout(ui, ids.@"captain.planned_speed", .{ .widest = "88.8", .unit = "kn", .label = shell.message(.captain_planned_speed, .{}) }, "{d:.1}", .{knotsOf(vessel.planned_speed_centimetres_per_second)});
                ui.close();
            }

            fn progress(portal: *CaptainPortal, ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                const area = widgets.scrollArea(ui, ids.@"captain.progress", .{ .child_gap = 10, .label = shell.message(.captain_progress, .{}) });
                defer area.end(ui);
                widgets.labelWith(ui, shell.message(.captain_progress, .{}), .{ .role = .title });

                widgets.labeledRow(ui, shell.message(.captain_to_pilot_station, .{}));
                widgets.readout(ui, ids.@"captain.to_go", .{ .widest = "8888", .unit = "nm", .overflow = "far", .label = shell.message(.captain_distance_label, .{}) }, "{d}", .{distanceToGo(vessel) / decimetres_per_nautical_mile});
                ui.close();
                widgets.labeledRow(ui, shell.message(.captain_speed, .{}));
                widgets.readout(ui, ids.@"captain.speed", .{ .widest = "88.8", .unit = "kn", .label = shell.message(.captain_speed, .{}) }, "{d:.1}", .{knotsOf(vessel.speed_centimetres_per_second)});
                ui.close();
                const weather = snapshot.weather;
                widgets.labeledRow(ui, shell.message(.captain_weather, .{}));
                widgets.readout(ui, ids.@"captain.wind", .{ .widest = "NW 88", .unit = "kn", .overflow = "gale", .label = shell.message(.captain_wind, .{}) }, "{s} {d}", .{ compass_points[(@as(u32, weather.direction_degrees) + 22) / 45 % compass_points.len], weather.wind_deciknots / 10 });
                shell.label(ui, .caption, shell.message(.captain_sea, .{}));
                const sea: Depth = .ofMillimetres(@as(i64, weather.waves_centimetres) * 10, shell.units);
                widgets.readout(ui, ids.@"captain.sea", .{ .widest = "88.8", .unit = sea.unit, .label = shell.message(.captain_waves, .{}) }, "{d:.1}", .{sea.value});
                ui.close();
                widgets.labeledRow(ui, shell.message(.captain_eta, .{}));
                clockReadout(ui, shell, ids.@"captain.eta", vessel.estimated_eta, shell.message(.captain_eta_label, .{}));
                shell.label(ui, .caption, dayWord(shell, vessel.estimated_eta, snapshot.now));
                const late = vessel.minutesLate();
                var behind_bytes: [Messages.capacity(.captain_minutes_behind)]u8 = undefined;
                var ahead_bytes: [Messages.capacity(.captain_minutes_ahead)]u8 = undefined;
                const running_widest = runningWidest(shell.messages, &behind_bytes, &ahead_bytes);
                if (@abs(late) < on_schedule_minutes) {
                    widgets.readout(ui, ids.@"captain.running", .{ .widest = running_widest, .label = shell.message(.captain_against_booking, .{}) }, "{s}", .{shell.message(.captain_on_schedule, .{})});
                } else {
                    widgets.readout(ui, ids.@"captain.running", .{ .widest = running_widest, .overflow = "far behind", .label = shell.message(.captain_against_booking, .{}) }, "{s}", .{if (late > 0) shell.message(.captain_minutes_behind, .{ .minutes = @abs(late) }) else shell.message(.captain_minutes_ahead, .{ .minutes = @abs(late) })});
                }
                ui.close();
                widgets.progressBar(ui, ids.@"captain.passage_done", portal.passageDone(snapshot, vessel), .{ .label = shell.message(.captain_passage_sailed, .{}) });

                widgets.divider(ui, .{});
                portal.delayReport(ui, shell, vessel);
            }

            /// How much of her passage she has sailed, in whole percent, so
            /// the bar moves only as often as that changes.
            fn passageDone(portal: *const CaptainPortal, snapshot: *const port_feed.Snapshot, vessel: *const port.Vessel) f32 {
                const departed: i64 = (portal.passage.start.dayNumber() - first_port_day.dayNumber()) * seconds_per_day;
                const passage = @as(i64, vessel.estimated_eta) - departed;
                if (passage <= 0) return 1;
                const percent = @divTrunc(std.math.clamp(@as(i64, snapshot.now) - departed, 0, passage) * 100, passage);
                return @as(f32, @floatFromInt(percent)) / 100;
            }

            fn delayReport(portal: *CaptainPortal, ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
                const widgets = shell.widgets;
                const data = kit.zui_widgets_data.of(widgets);
                const snapshot = shell.port.snapshot;
                widgets.labelWith(ui, shell.message(.captain_report_delay_title, .{}), .{ .role = .title });
                widgets.labeledRow(ui, shell.message(.captain_reason, .{}));
                _ = widgets.dropdownEnum(ui, delay_reason_id, &portal.delay_reason, .{ .label = shell.message(.captain_reason, .{}), .labels = shell.tagLabels(DelayReason, "captain_delay_reason_", "") });
                ui.close();
                const today = dateOf(snapshot.now);
                widgets.labeledRow(ui, shell.message(.captain_new_eta, .{}));
                _ = data.datePicker(ui, delay_date_id, &portal.delay_date, .{ .today = today, .earliest = today, .label = shell.message(.captain_new_eta_date, .{}) });
                _ = data.timePicker(ui, delay_time_id, &portal.delay_time, .{ .step_minutes = arrival_step_minutes, .label = shell.message(.captain_new_eta_time, .{}) });
                ui.close();
                const new_eta = secondsAt(portal.delay_date, portal.delay_time) orelse 0;
                const at_sea = vessel.motion == .at_sea;
                const later = new_eta > vessel.estimated_eta;
                if (!at_sea) {
                    widgets.labelWith(ui, shell.message(.captain_delay_in_approaches, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                } else if (!later) {
                    fieldError(ui, shell, shell.message(.captain_delay_not_later, .{}));
                }
                if (widgets.button(ui, report_delay_id, shell.message(.captain_report_delay, .{}), .{ .variant = .secondary, .disabled = !at_sea or !later or portal.delay_pending != null })) {
                    const window = snapshot.nextTideWindow(vessel.draft_decimetres, @max(snapshot.now, vessel.estimated_eta));
                    if (shell.port.submit(.{ .report_delay = .{ .vessel = vessel.serial, .seconds = new_eta - vessel.estimated_eta } })) {
                        portal.delay_pending = .{ .serial = vessel.serial, .window = window };
                        portal.delay_outcome = .none;
                    }
                }
                portal.delayOutcome(ui, shell);
            }

            fn delayOutcome(portal: *const CaptainPortal, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                var first_clock: [16]u8 = undefined;
                var second_clock: [16]u8 = undefined;
                const warning = shell.colors.get(.on_warning_container);
                switch (portal.delay_outcome) {
                    .none => if (portal.delay_pending != null) shell.label(ui, .caption, shell.message(.captain_delay_sent, .{})),
                    .kept => |window| shell.labelColored(ui, .body, shell.colors.get(.on_success_container), shell.message(.captain_delay_kept, .{ .closes = Clock.of(window.closes, shell.units).print(&first_clock) })),
                    .lost => |lost| {
                        const closed = Clock.of(lost.window.closes, shell.units).print(&first_clock);
                        const message = if (lost.next) |next|
                            shell.message(.captain_delay_lost_next, .{ .closes = closed, .next = timeWithDay(shell, next.opens, snapshot.now, Clock.of(next.opens, shell.units).print(&second_clock)) })
                        else
                            shell.message(.captain_delay_lost_none, .{ .closes = closed });
                        ui.text(message, wrapped(shell, .body, warning));
                    },
                    .no_window => shell.labelColored(ui, .body, warning, shell.message(.captain_delay_no_window, .{})),
                    .refused => |refusal| shell.labelColored(ui, .body, shell.colors.get(.on_danger_container), switch (refusal) {
                        .wrong_phase => shell.message(.captain_delay_refused_phase, .{}),
                        else => shell.message(.captain_delay_refused, .{}),
                    }),
                }
            }

            fn speedAndLine(portal: *CaptainPortal, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const data = kit.zui_widgets_data.of(widgets);
                const area = widgets.scrollArea(ui, ids.@"captain.voyage_side", .{ .width = .fixed(voyage_column_width), .child_gap = 10, .label = shell.message(.captain_speed_and_line, .{}) });
                defer area.end(ui);
                widgets.labelWith(ui, shell.message(.captain_speed_title, .{}), .{ .role = .title });
                const samples = &portal.speeds;
                if (samples.count == 0) {
                    widgets.labelWith(ui, shell.message(.captain_speed_sampled, .{}), .{ .role = .caption, .tone = .muted });
                } else {
                    const series = [_]kit.zui_widgets_views.Series{
                        .{ .name = shell.message(.captain_series_planned, .{}), .values = samples.planned[0..samples.count] },
                        .{ .name = shell.message(.captain_series_sailed, .{}), .values = samples.actual[0..samples.count] },
                    };
                    _ = views_of(widgets).chart(ui, speed_chart_id, &series, .{ .kind = .line, .label = shell.message(.captain_speed_chart, .{}), .height = .fixed(150) });
                }
                widgets.labelWith(ui, shell.message(.captain_line_color, .{}), .{ .role = .title });
                widgets.labelWith(ui, shell.message(.captain_line_color_hint, .{}), .{ .role = .caption, .tone = .muted });
                _ = data.colorPicker(ui, line_color_id, &portal.line_color, .{ .alpha = false, .swatches = &line_colors, .label = shell.message(.captain_line_color, .{}) });
            }

            fn distanceToGo(vessel: *const port.Vessel) u64 {
                if (vessel.motion == .at_sea) return vessel.distance_to_pilot_station_decimetres;
                const dx: i64 = vessel.position_decimetres[0] - port.pilot_station_decimetres[0];
                const dy: i64 = vessel.position_decimetres[1] - port.pilot_station_decimetres[1];
                return std.math.sqrt(@as(u64, @intCast(dx * dx + dy * dy)));
            }
        };

        fn noVessel(ui: *Ui, shell: *const Shell) void {
            shell.widgets.labelWith(ui, shell.message(.captain_no_vessel, .{}), .{ .role = .body, .tone = .muted });
        }

        fn fieldError(ui: *Ui, shell: *const Shell, message: []const u8) void {
            ui.text(message, wrapped(shell, .caption, shell.colors.get(.on_danger_container)));
        }

        fn wrapped(shell: *const Shell, tone: kit.Tone, color: zui.Color) kit.TextStyle {
            var style = shell.style(tone, color);
            style.wrap = .words;
            return style;
        }

        fn dayWord(shell: *const Shell, seconds: u32, now: u32) []const u8 {
            return switch (daysAhead(seconds, now)) {
                0 => "",
                1 => shell.message(.captain_day_tomorrow, .{}),
                else => shell.message(.captain_day_later, .{}),
            };
        }

        fn timeWithDay(shell: *const Shell, seconds: u32, now: u32, time: []const u8) []const u8 {
            return switch (daysAhead(seconds, now)) {
                0 => time,
                1 => shell.message(.captain_time_tomorrow, .{ .time = time }),
                else => shell.message(.captain_time_later, .{ .time = time }),
            };
        }

        /// The longest of the readout's three sayings, to reserve its width.
        fn runningWidest(messages: *const Messages, behind_bytes: *[Messages.capacity(.captain_minutes_behind)]u8, ahead_bytes: *[Messages.capacity(.captain_minutes_ahead)]u8) []const u8 {
            var widest = messages_module.plainText(messages, .captain_on_schedule);
            for ([_][]const u8{ messages.textInto(.captain_minutes_behind, .{ .minutes = 888 }, behind_bytes), messages.textInto(.captain_minutes_ahead, .{ .minutes = 888 }, ahead_bytes) }) |candidate| {
                if (candidate.len > widest.len) widest = candidate;
            }
            return widest;
        }

        fn clockReadout(ui: *Ui, shell: *const Shell, id: zui.Id, seconds: u32, label: []const u8) void {
            const clock = Clock.of(seconds, shell.units);
            shell.widgets.readout(ui, id, .{ .widest = Clock.widest(shell.units), .label = label }, "{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, clock.suffix });
        }

        /// The tide over twelve hours around `around` against the water
        /// she needs, from the same rule the harbourmaster's Schedule
        /// plans by.
        fn tideChart(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel, around: u32) void {
            const snapshot = shell.port.snapshot;
            const tide = snapshot.scenario().tide;
            const needed_millimetres = (@as(i64, snapshot.rules.requiredDepthDecimetres(vessel.draft_decimetres)) - port.channel_depth_decimetres) * 100;
            const needed = Depth.ofMillimetres(needed_millimetres, shell.units).value;
            const first = (around -| tide_chart_hours_before * seconds_per_hour) / seconds_per_hour * seconds_per_hour;
            var heights: [tide_chart_points]f32 = undefined;
            var needs: [tide_chart_points]f32 = undefined;
            var labels: [tide_chart_points][]const u8 = undefined;
            for (&heights, &needs, &labels, 0..) |*height, *need, *label, point| {
                const at: u32 = first + @as(u32, @intCast(point)) * seconds_per_hour;
                height.* = Depth.ofMillimetres(tide.heightAt(at), shell.units).value;
                need.* = needed;
                label.* = hour_labels[Clock.of(at, shell.units).hour % hour_labels.len];
            }
            const series = [_]kit.zui_widgets_views.Series{
                .{ .name = shell.message(.captain_tide_series, .{}), .values = &heights },
                .{ .name = shell.message(.captain_water_needed, .{}), .values = &needs },
            };
            _ = views_of(shell.widgets).chart(ui, tide_chart_id, &series, .{ .kind = .line, .x_labels = &labels, .label = shell.message(.captain_tide_chart, .{}), .height = .fixed(150) });
        }

        fn describeStatus(messages: *Messages, request: *const Request, snapshot: *const port_feed.Snapshot, units: Units) []const u8 {
            if (request.status == .draft) return messages.text(.captain_status_draft, .{});
            if (request.refusal) |_| return messages.text(.captain_status_refused, .{});
            var clock_bytes: [16]u8 = undefined;
            if (request.confirmation) |confirmation| {
                const vessel = snapshot.vesselBySerial(request.form.serial) orelse return messages.text(.captain_status_sailed, .{});
                const berth = @as(u32, confirmation.berth) + 1;
                return switch (vessel.phase) {
                    .working => messages.text(.captain_status_alongside, .{ .berth = berth }),
                    .departing => messages.text(.captain_status_cleared_to_sail, .{}),
                    .departed => messages.text(.captain_status_sailed, .{}),
                    else => messages.text(.captain_status_confirmed, .{ .berth = berth, .time = Clock.of(confirmation.at, units).print(&clock_bytes) }),
                };
            }
            const vessel = snapshot.vesselBySerial(request.form.serial) orelse return messages.text(.captain_status_sailed, .{});
            return switch (vessel.phase) {
                .announced => messages.text(.captain_status_sending, .{}),
                .requested => messages.text(.captain_status_pending, .{}),
                .accepted => messages.text(.captain_status_accepted, .{}),
                else => messages.text(.captain_status_with_harbourmaster, .{}),
            };
        }
    };
}
