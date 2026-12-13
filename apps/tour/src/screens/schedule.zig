const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const schedule_file = @This();
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Units = @import("../shared.zig").Units;
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;

const vessel_capacity = port_feed.capacity.vessels;
const column_count = @typeInfo(Column).@"enum".fields.len;
const column_width = 152;
const column_gap = 8;
const detail_gap = 8;
const card_padding: zui.Edges = .symmetric(10, 10);
/// A cell above and below keeps a card's first line off its border where
/// layout units round to a terminal's cells.
const card_padding_in_cells: zui.Edges = .symmetric(8, 16);
const halves_gap = 10;
const gap_capacity = 8;
const commanded_capacity = 8;
const refused_drop_seconds = 1.5;
const departure_fade_seconds = 0.4;
const auto_scroll_edge = 40;
const auto_scroll_step = 10;
const port_time_ahead_of_utc = std.time.s_per_hour;
const seconds_per_day = std.time.s_per_day;
/// What the berth plan assumes of a call it books: two cranes, each moving
/// a container in a minute and a half.
const planned_cranes_per_call = 2;
const planned_seconds_per_crane_move = 90;
/// The Timeline's deep-water row shows when a vessel of this draft has water.
const deep_water_draft_decimetres = 130;
const timeline_markers_most = 8;
/// The timeline labels its unit as minutes and seconds; given the day's
/// minutes, its labels read as the clock.
const minutes_per_day = seconds_per_day / 60;
const timeline_ranges_most = 12;

/// A berth takes a vessel this much shorter than its quay, and this much
/// shallower than its depth alongside, as the port's planner allows.
const quay_margin_metres = 20;
const berth_depth_margin_decimetres = 5;

/// The board's columns, left to right: the three the harbourmaster plans,
/// then the four the ships report.
pub const Column = enum(u8) {
    requested,
    inbound,
    approach_queue,
    pilot,
    berthing,
    working_cargo,
    departing,

    pub const planned = [_]Column{ .requested, .inbound, .approach_queue };
    pub const reported = [_]Column{ .pilot, .berthing, .working_cargo, .departing };

    /// The column a vessel in `phase` shows in: none before its master
    /// files a request, nor once it has sailed.
    pub fn of(phase: port.Phase) ?Column {
        return switch (phase) {
            .announced, .departed => null,
            .requested => .requested,
            .accepted => .inbound,
            .queued => .approach_queue,
            .cleared => .pilot,
            .berthing => .berthing,
            .working => .working_cargo,
            .departing => .departing,
        };
    }

    pub fn title(column: Column, messages: *const Messages) []const u8 {
        return switch (column) {
            inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "schedule_column_" ++ @tagName(named))),
        };
    }

    /// The harbourmaster moves these cards; the ships move the others.
    pub fn isPlanned(column: Column) bool {
        return column.index() <= Column.approach_queue.index();
    }

    fn index(column: Column) usize {
        return @intFromEnum(column);
    }
};

const ids = zui.ids(.{
    "schedule.board",
    "schedule.tabs",
    "schedule.timeline",
    "schedule.planning",
    "schedule.front",
    "schedule.front.at",
    "schedule.front.wind",
    "schedule.clear",
    "schedule.clear.berth",
    "schedule.clear.window",
    "schedule.clear.window_closes",
    "schedule.clear.tugs",
    "schedule.clear.pilots",
    "schedule.clear.cancel",
    "schedule.clear.queue",
    "schedule.clear.confirm",
    "schedule.refusal",
    "schedule.menu",
    "schedule.ghost",
    "schedule.toasts",
});

/// The Board: both halves and their columns.
pub const board_id = ids.@"schedule.board";
/// The tabs that choose between the Board and the Timeline.
pub const tabs_id = ids.@"schedule.tabs";
/// The Timeline: a row for deep water, then one per berth.
pub const timeline_id = ids.@"schedule.timeline";
/// The *Clear to approach* dialog; its panel is `clear_dialog_id.child("panel")`.
pub const clear_dialog_id = ids.@"schedule.clear";
/// The dialog's `dropdown` of the berths long and deep enough.
pub const clear_berth_id = ids.@"schedule.clear.berth";
/// The dialog's `numberStepper` of tugs, from the rules' least.
pub const clear_tugs_id = ids.@"schedule.clear.tugs";
/// The dialog's buttons: cancel withdraws, queue gives the vessel its
/// berth and its place, confirm clears it to approach.
pub const clear_cancel_id = ids.@"schedule.clear.cancel";
pub const clear_queue_id = ids.@"schedule.clear.queue";
pub const clear_confirm_id = ids.@"schedule.clear.confirm";
/// The banner that says why the port refused one of this page's commands.
pub const refusal_banner_id = ids.@"schedule.refusal";
/// A card's `contextMenu`.
pub const card_menu_id = ids.@"schedule.menu";
/// The page's toasts: *Undo* after a clearance, and messages sent.
pub const toasts_id = ids.@"schedule.toasts";

/// A column of the Board, as wide as every other, whatever it holds.
pub fn columnId(column: Column) zui.Id {
    return .indexed("schedule.column", column.index());
}

/// A column's list of cards, which scrolls on its own and takes drops.
pub fn columnListId(column: Column) zui.Id {
    return columnId(column).child("list");
}

/// Why a drop on `column` is refused, while the refusal shows.
pub fn refusedDropId(column: Column) zui.Id {
    return columnId(column).child("refused");
}

/// A vessel's card, whichever column it is in.
pub fn cardId(serial: u32) zui.Id {
    return .indexed("schedule.card", serial);
}

/// A berth that takes the vessel, and the window, the tugs and the pilots
/// clearing it to approach needs.
pub const ApproachPlan = struct {
    fitting_berths: [port.berth_count]u8 = undefined,
    fitting_count: u8 = 0,
    window: port_feed.TideWindow,
    least_tugs: u8,
    free_tugs: u8,

    pub fn berths(plan: *const ApproachPlan) []const u8 {
        return plan.fitting_berths[0..plan.fitting_count];
    }
};

/// Why a vessel cannot be planned in: the first rule it fails.
pub const ApproachConflict = union(enum) {
    too_long: struct { longest_taken_metres: u16 },
    too_deep: struct { deepest_taken_decimetres: u16 },
    no_tide_window: struct { needed_decimetres: u32 },
    wind_over_limit: struct { at: u32, forecast: u16, limit: u16 },
    too_few_tugs: struct { free: u8, needed: u8 },
};

pub const ApproachCheck = union(enum) {
    clear: ApproachPlan,
    refused: ApproachConflict,
};

pub fn berthFits(vessel: port.Vessel, berth: u8) bool {
    const plan = port.berth_plans[berth];
    return vessel.length_metres + quay_margin_metres <= plan.length_metres and vessel.draft_decimetres + berth_depth_margin_decimetres <= plan.depth_decimetres;
}

/// The conflict check a drop into the Approach queue runs: the berths'
/// length and depth against the vessel's, its draft against the tide, the
/// forecast wind at its window against the berthing limit, and the tugs
/// free against those the rules ask in that wind.
pub fn checkApproach(snapshot: *const port_feed.Snapshot, vessel: port.Vessel) ApproachCheck {
    var fitting: [port.berth_count]u8 = undefined;
    var fitting_count: u8 = 0;
    var long_enough = false;
    var longest: u16 = 0;
    var deepest: u16 = 0;
    for (port.berth_plans, 0..) |plan, berth| {
        longest = @max(longest, plan.length_metres - quay_margin_metres);
        deepest = @max(deepest, plan.depth_decimetres - berth_depth_margin_decimetres);
        if (vessel.length_metres + quay_margin_metres <= plan.length_metres) long_enough = true;
        if (!berthFits(vessel, @intCast(berth))) continue;
        fitting[fitting_count] = @intCast(berth);
        fitting_count += 1;
    }
    if (!long_enough) return .{ .refused = .{ .too_long = .{ .longest_taken_metres = longest } } };
    if (fitting_count == 0) return .{ .refused = .{ .too_deep = .{ .deepest_taken_decimetres = deepest } } };
    const window = snapshot.nextTideWindow(vessel.draft_decimetres, @max(snapshot.now, vessel.estimated_eta)) orelse
        return .{ .refused = .{ .no_tide_window = .{ .needed_decimetres = snapshot.rules.requiredDepthDecimetres(vessel.draft_decimetres) } } };
    const forecast = snapshot.forecastWindAt(window.opens);
    if (forecast > snapshot.rules.berthing_wind_limit_deciknots) return .{ .refused = .{ .wind_over_limit = .{ .at = window.opens, .forecast = forecast, .limit = snapshot.rules.berthing_wind_limit_deciknots } } };
    const needed = @max(snapshot.minimumTugsAt(vessel.length_metres, window.opens), snapshot.minimumTugsNow(vessel.length_metres));
    const free = port.tug_count -| snapshot.tugs_in_use;
    if (needed > free) return .{ .refused = .{ .too_few_tugs = .{ .free = free, .needed = needed } } };
    var plan: ApproachPlan = .{ .window = window, .least_tugs = needed, .free_tugs = free, .fitting_count = fitting_count };
    @memcpy(plan.fitting_berths[0..fitting_count], fitting[0..fitting_count]);
    return .{ .clear = plan };
}

/// The conflict as a harbourmaster would say it, in the catalog's own buffer.
pub fn describeConflict(messages: *Messages, conflict: ApproachConflict, units: Units) []const u8 {
    switch (conflict) {
        .too_long => |too_long| return messages.text(.schedule_conflict_too_long, .{ .length = too_long.longest_taken_metres }),
        .too_deep => |too_deep| {
            const depth = Depth.of(too_deep.deepest_taken_decimetres, units);
            return messages.text(.schedule_conflict_too_deep, .{ .depth = depth.value, .unit = depth.unit });
        },
        .no_tide_window => |no_window| {
            const depth = Depth.of(no_window.needed_decimetres, units);
            return messages.text(.schedule_conflict_no_tide_window, .{ .depth = depth.value, .unit = depth.unit });
        },
        .wind_over_limit => |wind| {
            var time_bytes: [16]u8 = undefined;
            return messages.text(.schedule_conflict_wind_over_limit, .{ .time = messages_module.textOf(Clock.of(wind.at, units), &time_bytes), .forecast = wind.forecast / 10, .limit = wind.limit / 10 });
        },
        .too_few_tugs => |tugs| return messages.text(.schedule_conflict_too_few_tugs, .{ .free = tugs.free, .needed = tugs.needed }),
    }
}

/// What a refusal of the model means for the vessel, as the banner says it.
pub fn describeRefusal(messages: *const Messages, refusal: port.Refusal) []const u8 {
    return switch (refusal) {
        inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "schedule_refusal_" ++ @tagName(named))),
    };
}

const Depth = struct {
    value: f32,
    unit: []const u8,

    fn of(decimetres: u32, units: Units) Depth {
        const metres = @as(f32, @floatFromInt(decimetres)) / 10;
        return switch (units.depth) {
            .metres => .{ .value = metres, .unit = "m" },
            .feet => .{ .value = metres * 3.28084, .unit = "ft" },
        };
    }
};

const Clock = struct {
    hour: u32,
    minute: u32,
    suffix: []const u8,

    pub fn format(clock: Clock, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, clock.suffix });
    }

    fn of(seconds: u32, units: Units) Clock {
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
};

const CardDrag = struct { serial: u32 };

const Tab = enum { board, timeline };

/// Each column's vessels this frame, in the order the column shows them,
/// as indices into the snapshot's vessels.
const Board = struct {
    lists: [column_count][vessel_capacity]u16 = undefined,
    counts: [column_count]u16 = @splat(0),

    fn list(board: *const Board, column: Column) []const u16 {
        return board.lists[column.index()][0..board.counts[column.index()]];
    }

    fn fill(board: *Board, vessels: []const port.Vessel) void {
        board.counts = @splat(0);
        for (vessels, 0..) |vessel, vessel_index| {
            const column = Column.of(vessel.phase) orelse continue;
            const listed = &board.lists[column.index()];
            const count = &board.counts[column.index()];
            var at: usize = count.*;
            while (at > 0 and orderKey(column, vessel) < orderKey(column, vessels[listed[at - 1]])) : (at -= 1) listed[at] = listed[at - 1];
            listed[at] = @intCast(vessel_index);
            count.* += 1;
        }
    }

    fn orderKey(column: Column, vessel: port.Vessel) u64 {
        const first: u64 = switch (column) {
            .approach_queue => vessel.queue_position,
            .working_cargo => vessel.berth orelse port.berth_count,
            else => vessel.estimated_eta,
        };
        return first << 32 | vessel.serial;
    }

    fn find(board: *const Board, vessels: []const port.Vessel, serial: u32) ?Place {
        for (std.enums.values(Column)) |column| {
            for (board.list(column), 0..) |vessel_index, position| {
                if (vessels[vessel_index].serial == serial) return .{ .column = column, .position = position };
            }
        }
        return null;
    }
};

const Place = struct { column: Column, position: usize };

/// The serials each column showed last frame, to see a card leave it.
const Shown = struct {
    serials: [column_count][vessel_capacity]u32 = undefined,
    counts: [column_count]u16 = @splat(0),

    fn list(shown: *const Shown, column: Column) []const u32 {
        return shown.serials[column.index()][0..shown.counts[column.index()]];
    }
};

/// The room a card left in its column, closing on a spring.
const Gap = struct {
    column: Column,
    serial: u32,
    /// The card it stood before, or 0 at the column's end.
    before: u32,
    height: f32,
    started: bool = false,
};

/// Where a card arrived, and whether it is still opening its room there.
const CardMotion = struct {
    column_after_one: u8,
    entering: bool,
    started: bool,
};

const Clearing = struct {
    serial: u32 = 0,
    berth_choice: usize = 0,
    tugs: u8 = 0,
};

const reason_capacity = capacity: {
    var most: usize = 0;
    for (.{ .schedule_conflict_too_long, .schedule_conflict_too_deep, .schedule_conflict_no_tide_window, .schedule_conflict_wind_over_limit, .schedule_conflict_too_few_tugs }) |key| most = @max(most, Messages.capacity(key));
    break :capacity most;
};
const refusal_capacity = @max(Messages.capacity(.schedule_refused_named), Messages.capacity(.schedule_refused_unnamed));
const berth_label_capacity = Messages.capacity(.schedule_berth_label);

const RefusedDrop = struct {
    column: Column = .approach_queue,
    until: zui.Instant = .zero,
    reason_bytes: [reason_capacity]u8 = undefined,
    reason_len: u16 = 0,

    fn remember(refused: *RefusedDrop, said: []const u8) void {
        const length = @min(said.len, refused.reason_bytes.len);
        @memcpy(refused.reason_bytes[0..length], said[0..length]);
        refused.reason_len = @intCast(length);
    }

    fn reason(refused: *const RefusedDrop) []const u8 {
        return refused.reason_bytes[0..refused.reason_len];
    }
};

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const zui_widgets = kit.zui_widgets;
    const views_of = kit.zui_widgets_views.of;
    const draws_cells = switch (comptime zui_glyphs.placementOf(kit.Renderer)) {
        .cells => true,
        else => false,
    };
    return struct {
        /// Berthline's berth plan. The harbourmaster plans the first three
        /// columns, by dragging cards or by keyboard, under the port's
        /// conflict check; the ships move their own cards through the
        /// other four, from the phases the model reports.
        pub const Schedule = struct {
            /// The page's columns, element ids and conflict check, for a
            /// test or a page that reaches into the Schedule.
            pub const parts = schedule_file;

            tab: Tab = .board,
            board: Board = .{},
            shown: Shown = .{},
            gaps: [gap_capacity]Gap = undefined,
            gap_count: usize = 0,
            run: u32 = 0,
            dialog_open: bool = false,
            clearing: Clearing = .{},
            refused: RefusedDrop = .{},
            refusal_bytes: [refusal_capacity]u8 = undefined,
            refusal_len: u16 = 0,
            /// The vessels this page sent commands for, newest last, whose
            /// refusals the banner reports.
            commanded: [commanded_capacity]u32 = @splat(0),
            commanded_next: usize = 0,
            menu_open: bool = false,
            menu_serial: u32 = 0,
            /// The queue position a drag over the Approach queue would take.
            drop_position: usize = 0,
            /// A card the keyboard moved focus to, scrolled into view.
            focus_serial: ?u32 = null,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,

            pub fn init(page: *Schedule) void {
                page.toasts = .init(&page.toast_storage);
            }

            pub fn declare(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                page.board.fill(snapshot.vesselList());
                page.noteRefusals(shell);
                page.openGapsWhereCardsLeft(ui, shell);
                if (page.tab == .board) {
                    page.handleCardKeys(ui, shell);
                    page.takeDrops(ui, shell);
                }

                page.header(ui, shell);
                if (page.refusal_len != 0) {
                    const shown = shell.widgets.banner(ui, refusal_banner_id, .{ .tone = .danger, .title = shell.message(.schedule_refused_title, .{}), .message = page.refusal_bytes[0..page.refusal_len], .dismissible = true });
                    if (shown.dismissed) page.refusal_len = 0;
                }
                switch (page.tab) {
                    .board => page.declareBoard(ui, shell),
                    .timeline => declareTimeline(ui, shell),
                }
                page.cardMenu(ui, shell);
                page.clearDialog(ui, shell);
                if (shell.widgets.toasts(ui, toasts_id, &page.toasts)) |serial| page.undoClearance(shell, serial);
            }

            fn restart(page: *Schedule, run: u32) void {
                page.run = run;
                page.shown = .{};
                page.gap_count = 0;
                page.dialog_open = false;
                page.menu_open = false;
                page.refusal_len = 0;
                page.refused.until = .zero;
                page.commanded = @splat(0);
            }

            fn header(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                _ = shell.widgets.tabs(ui, tabs_id, &page.tab, .{ .label = shell.message(.schedule_views, .{}), .labels = shell.tagLabels(Tab, "schedule_tab_", "") });
                shell.labelColored(ui, .caption, shell.colors.get(.on_surface_muted), if (snapshot.rules.automatic_planning) shell.message(.schedule_automatic_planning, .{}) else shell.message(.schedule_manual_planning, .{}));
                shell.spacer(ui);
                frontWarning(ui, shell);
            }

            /// The next front the forecast holds, while it is still to come
            /// or blowing.
            fn frontWarning(ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const front = for (snapshot.scenario().fronts) |candidate| {
                    if (candidate.starts_at + candidate.rises_seconds + candidate.holds_seconds + candidate.eases_seconds > snapshot.now) break candidate;
                } else return;
                const tone: kit.Emphasis = .warning;
                ui.open(.{
                    .id = ids.@"schedule.front",
                    .layout = .{ .padding = .symmetric(8, 3), .child_gap = 6, .child_alignment = .{ .y = .center } },
                    .decoration = .{ .background = tone.container(shell.colors), .corner_radius = .all(6) },
                });
                defer ui.close();
                const ink = tone.onContainer(shell.colors);
                shell.labelColored(ui, .caption, ink, shell.message(.schedule_front_from, .{}));
                clockReadout(ui, shell, ids.@"schedule.front.at", front.starts_at, shell.message(.schedule_front_arrives, .{}));
                shell.labelColored(ui, .caption, ink, shell.message(.schedule_front_wind_to, .{}));
                const peak = snapshot.forecastWindAt(front.starts_at + front.rises_seconds);
                shell.widgets.readout(ui, ids.@"schedule.front.wind", .{ .widest = "888", .unit = "kn", .label = shell.message(.schedule_forecast_wind, .{}) }, "{d}", .{peak / 10});
            }

            fn declareBoard(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                var dragged: ?DragSeen = null;
                ui.open(.{ .id = board_id, .layout = .{ .sizing = .grow_both, .child_gap = halves_gap } });
                {
                    for ([_][]const Column{ &Column.planned, &Column.reported }, 0..) |half, half_index| {
                        if (half_index == 1) ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(1), .height = .grow } }, .decoration = .{ .background = shell.colors.get(.outline) } });
                        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .height = .grow }, .child_gap = 6 } });
                        defer ui.close();
                        shell.labelColored(ui, .caption, shell.colors.get(.on_surface_muted), if (half_index == 0) shell.message(.schedule_you_plan, .{}) else shell.message(.schedule_ships_report, .{}));
                        ui.open(.{ .layout = .{ .sizing = .{ .height = .grow }, .child_gap = column_gap } });
                        defer ui.close();
                        for (half) |column| {
                            if (page.declareColumn(ui, shell, column)) |drag| dragged = drag;
                        }
                    }
                }
                ui.close();
                if (dragged) |drag| dragGhost(ui, shell, drag);
            }

            const DragSeen = struct { vessel: *const port.Vessel, position: [2]f32 };

            const Verdict = enum { none, accepts, refused };

            /// Whether `column` takes the vessel `serial` dragged over it, and
            /// if the conflict check refuses it, why.
            fn verdictOf(shell: *const Shell, serial: u32, column: Column) struct { Verdict, []const u8 } {
                const vessel = shell.port.snapshot.vesselBySerial(serial) orelse return .{ .none, "" };
                return switch (column) {
                    .inbound => .{ if (vessel.phase == .requested) .accepts else .none, "" },
                    .approach_queue => switch (vessel.phase) {
                        .queued => .{ .accepts, "" },
                        .requested, .accepted => switch (checkApproach(shell.port.snapshot, vessel.*)) {
                            .clear => .{ .accepts, "" },
                            .refused => |conflict| .{ .refused, describeConflict(shell.messages, conflict, shell.units) },
                        },
                        else => .{ .none, "" },
                    },
                    else => .{ .none, "" },
                };
            }

            fn declareColumn(page: *Schedule, ui: *Ui, shell: *const Shell, column: Column) ?DragSeen {
                const colors = shell.colors;
                const list_id = columnListId(column);
                const listed = page.board.list(column);
                const incoming = if (column.isPlanned()) ui.draggedOver(list_id, CardDrag) else null;
                const verdict, const hover_reason = if (incoming) |drag| verdictOf(shell, drag.serial, column) else .{ Verdict.none, "" };
                if (verdict != .none) page.trackDrop(ui, shell, column, incoming.?.serial);
                const refusal_shown = page.refused.reason_len != 0 and page.refused.column == column and ui.now().isBefore(page.refused.until);
                if (refusal_shown) ui.requestFrameAt(page.refused.until);
                const refused = verdict == .refused or refusal_shown;
                const reason = if (verdict == .refused) hover_reason else if (refusal_shown) page.refused.reason() else "";

                ui.open(.{
                    .id = columnId(column),
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(column_width), .height = .grow }, .padding = .all(8), .child_gap = 8 },
                    .decoration = .{
                        .background = if (refused) colors.get(.danger_container) else colors.get(.surface_sunken),
                        .border = .{ .color = if (refused) colors.get(.danger) else if (verdict == .accepts) colors.get(.accent) else colors.get(.outline_muted), .widths = .all(if (verdict != .none or refused) 2 else 1) },
                        .corner_radius = .all(8),
                    },
                });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    var heading = shell.style(.body, if (refused) colors.get(.on_danger_container) else colors.get(.on_surface));
                    heading.font = shell.fonts.bold;
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    ui.text(column.title(shell.messages), heading);
                    ui.close();
                    const badge_room = ui.measureText("88", shell.style(.caption, colors.get(.on_surface)))[0] + 12;
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .fitBetween(badge_room, std.math.inf(f32)) }, .child_alignment = .{ .x = .end } } });
                    shell.widgets.badgeCount(ui, columnId(column).child("count"), @intCast(listed.len), .{ .tone = if (column.isPlanned()) .accent else .neutral, .label = column.title(shell.messages) });
                    ui.close();
                }
                if (reason.len != 0) {
                    ui.open(.{ .id = refusedDropId(column), .semantics = .{ .role = .status, .label = reason }, .layout = .{ .sizing = .{ .width = .grow } } });
                    shell.labelColored(ui, .caption, colors.get(.on_danger_container), reason);
                    ui.close();
                }

                ui.open(.{
                    .id = list_id,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = column_gap },
                    .scroll = .{},
                    .semantics = .{ .role = .list_box, .label = column.title(shell.messages) },
                });
                defer ui.close();
                var dragged: ?DragSeen = null;
                var shown_position: usize = 0;
                const indicated = column == .approach_queue and verdict == .accepts;
                for (listed) |vessel_index| {
                    const vessel = &shell.port.snapshot.vesselList()[vessel_index];
                    page.declareGapsBefore(ui, column, vessel.serial);
                    const is_dragged = if (incoming) |drag| drag.serial == vessel.serial else false;
                    if (indicated and !is_dragged and shown_position == page.drop_position) dropIndicator(ui, shell);
                    if (!is_dragged) shown_position += 1;
                    if (page.declareCard(ui, shell, column, vessel)) |position| dragged = .{ .vessel = vessel, .position = position };
                }
                page.declareGapsBefore(ui, column, 0);
                if (indicated and shown_position <= page.drop_position) dropIndicator(ui, shell);
                if (listed.len == 0) shell.labelColored(ui, .caption, colors.get(.on_surface_muted), if (column.isPlanned()) shell.message(.schedule_none_yet, .{}) else shell.message(.schedule_no_ship_reports, .{}));
                return dragged;
            }

            /// Where a drag would land among the queue's cards, from their
            /// places last frame, and scrolls the list while the pointer
            /// rests near its top or bottom.
            fn trackDrop(page: *Schedule, ui: *Ui, shell: *const Shell, column: Column, dragged_serial: u32) void {
                const pointer = ui.primaryPointer() orelse return;
                if (column == .approach_queue) {
                    var position: usize = 0;
                    for (page.board.list(column)) |vessel_index| {
                        const serial = shell.port.snapshot.vesselList()[vessel_index].serial;
                        if (serial == dragged_serial) continue;
                        const rect = ui.rectOf(cardId(serial)) orelse continue;
                        if (pointer.position[1] > rect.y + rect.height / 2) position += 1;
                    }
                    page.drop_position = position;
                }
                const list_id = columnListId(column);
                const visible = ui.rectOf(list_id) orelse return;
                const local_y = pointer.position[1] - visible.y;
                var offset = ui.scrollOffset(list_id);
                if (local_y < auto_scroll_edge and offset[1] > 0) {
                    offset[1] = @max(0, offset[1] - auto_scroll_step);
                } else if (local_y > visible.height - auto_scroll_edge) {
                    offset[1] += auto_scroll_step;
                } else return;
                ui.setScrollOffset(list_id, offset);
                ui.requestFrame();
            }

            /// Before any column is declared, so a card a drop moved is
            /// declared once, where it went.
            fn takeDrops(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                for (Column.planned) |column| {
                    const drop = ui.dropped(columnListId(column), CardDrag) orelse continue;
                    const vessel = shell.port.snapshot.vesselBySerial(drop.serial) orelse continue;
                    switch (column) {
                        .requested => {},
                        .inbound => if (vessel.phase == .requested) page.send(shell, .{ .accept = .{ .vessel = vessel.serial } }),
                        .approach_queue => if (vessel.phase == .queued) {
                            if (page.drop_position != vessel.queue_position) page.send(shell, .{ .reorder = .{ .vessel = vessel.serial, .position = @intCast(@min(page.drop_position, std.math.maxInt(u8))) } });
                        } else page.planIn(ui, shell, vessel),
                        else => unreachable,
                    }
                }
            }

            /// Runs the conflict check, and opens the dialog for a vessel
            /// that passes it or shows why one does not.
            fn planIn(page: *Schedule, ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
                switch (vessel.phase) {
                    .requested, .accepted, .queued => {},
                    else => return,
                }
                const plan = switch (checkApproach(shell.port.snapshot, vessel.*)) {
                    .clear => |plan| plan,
                    .refused => |conflict| {
                        page.refused.column = .approach_queue;
                        page.refused.until = ui.now().addSeconds(refused_drop_seconds);
                        page.refused.remember(describeConflict(shell.messages, conflict, shell.units));
                        ui.requestFrameAt(page.refused.until);
                        return;
                    },
                };
                page.clearing = .{ .serial = vessel.serial, .tugs = plan.least_tugs };
                for (plan.berths(), 0..) |berth, choice| {
                    if (vessel.berth == berth or (vessel.berth == null and shell.port.snapshot.berths[berth].occupant == 0)) {
                        page.clearing.berth_choice = choice;
                        break;
                    }
                }
                page.refused.reason_len = 0;
                page.dialog_open = true;
            }

            fn send(page: *Schedule, shell: *const Shell, command: port.Command) void {
                const serial = switch (command) {
                    inline .accept, .queue, .reorder, .clear_to_approach, .hold => |named| named.vessel,
                    else => 0,
                };
                if (!shell.port.submit(command)) {
                    _ = page.toasts.push(.{ .message = shell.message(.schedule_queue_full, .{}), .tone = .danger });
                    return;
                }
                if (std.mem.indexOfScalar(u32, &page.commanded, serial) != null) return;
                page.commanded[page.commanded_next] = serial;
                page.commanded_next = (page.commanded_next + 1) % commanded_capacity;
            }

            fn noteRefusals(page: *Schedule, shell: *const Shell) void {
                for (shell.port.events) |event| {
                    if (event.kind != .command_refused or event.vessel == 0) continue;
                    if (std.mem.indexOfScalar(u32, &page.commanded, event.vessel) == null) continue;
                    const refusal: port.Refusal = @enumFromInt(event.value);
                    const vessel = shell.port.snapshot.vesselBySerial(event.vessel);
                    const reason = describeRefusal(shell.messages, refusal);
                    var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    const written = if (vessel) |named|
                        shell.message(.schedule_refused_named, .{ .vessel = messages_module.textOf(named.name, &name_bytes), .reason = reason })
                    else
                        shell.message(.schedule_refused_unnamed, .{ .reason = reason });
                    const length = @min(written.len, page.refusal_bytes.len);
                    @memcpy(page.refusal_bytes[0..length], written[0..length]);
                    page.refusal_len = @intCast(length);
                }
            }

            /// Makes room close on a spring where a card left a column,
            /// and remembers each column's cards for the next frame.
            fn openGapsWhereCardsLeft(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                const vessel_list = shell.port.snapshot.vesselList();
                if (page.tab == .board and !shell.reduced_motion) {
                    for (std.enums.values(Column)) |column| {
                        const before = page.shown.list(column);
                        for (before, 0..) |serial, position| {
                            if (contains(page.board.list(column), vessel_list, serial)) continue;
                            const rect = ui.rectOf(cardId(serial)) orelse continue;
                            if (page.gap_count == gap_capacity) break;
                            var following: u32 = 0;
                            for (before[position + 1 ..]) |next| {
                                if (contains(page.board.list(column), vessel_list, next)) {
                                    following = next;
                                    break;
                                }
                            }
                            page.gaps[page.gap_count] = .{ .column = column, .serial = serial, .before = following, .height = rect.height };
                            page.gap_count += 1;
                        }
                    }
                } else page.gap_count = 0;
                for (std.enums.values(Column)) |column| {
                    const listed = page.board.list(column);
                    for (listed, 0..) |vessel_index, position| page.shown.serials[column.index()][position] = vessel_list[vessel_index].serial;
                    page.shown.counts[column.index()] = @intCast(listed.len);
                }
            }

            fn contains(listed: []const u16, vessel_list: []const port.Vessel, serial: u32) bool {
                for (listed) |vessel_index| if (vessel_list[vessel_index].serial == serial) return true;
                return false;
            }

            /// The gaps in `column` that stood before the card `serial`, or
            /// with 0, those left at its end.
            fn declareGapsBefore(page: *Schedule, ui: *Ui, column: Column, serial: u32) void {
                var index: usize = 0;
                while (index < page.gap_count) {
                    const gap = &page.gaps[index];
                    const here = gap.column == column and (gap.before == serial or (serial == 0 and !page.cardListed(column, gap.before)));
                    if (!here) {
                        index += 1;
                        continue;
                    }
                    const height = kit.zui_motion.spring(ui, .indexed("schedule.gap", gap.serial), f32, if (gap.started) 0 else gap.height, .{ .angular_frequency = 18, .rest_distance = 0.5 });
                    if (gap.started and height <= 0.5) {
                        page.gaps[index] = page.gaps[page.gap_count - 1];
                        page.gap_count -= 1;
                        continue;
                    }
                    gap.started = true;
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(height) } } });
                    index += 1;
                }
            }

            fn cardListed(page: *const Schedule, column: Column, serial: u32) bool {
                if (serial == 0) return false;
                for (page.shown.list(column)) |listed| if (listed == serial) return true;
                return false;
            }

            /// Returns where a pointer drags the card, if one does.
            fn declareCard(page: *Schedule, ui: *Ui, shell: *const Shell, column: Column, vessel: *const port.Vessel) ?[2]f32 {
                const colors = shell.colors;
                const id = cardId(vessel.serial);
                if (page.focus_serial == vessel.serial) {
                    page.focus_serial = null;
                    if (!ui.focused(id)) ui.requestFocus(id);
                    if (ui.rectOf(id)) |rect| revealInList(ui, column, rect);
                }
                if (ui.contextRequested(id)) page.menu_serial = vessel.serial;
                if (!ui.focused(id)) if (ui.adjusted(id)) |steps| {
                    if (steps > 0 and column.isPlanned()) page.advance(ui, shell, vessel);
                };
                const drag = if (column.isPlanned()) ui.dragging(id) else null;
                if (drag != null) ui.startDrag(id, CardDrag{ .serial = vessel.serial });

                const room = roomFor(ui, shell, column, id);
                ui.open(.{ .id = id.child("room"), .layout = .{ .sizing = .{ .width = .grow, .height = if (room) |height| .fixed(height) else .fit } }, .clip = if (room != null) .vertical else .none });
                defer ui.close();

                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                const label = shell.message(.schedule_card_label, .{ .vessel = messages_module.textOf(vessel.name, &name_bytes), .column = column.title(shell.messages) });
                const focused = ui.focused(id);
                ui.open(.{
                    .id = id,
                    .focusable = true,
                    .cursor = if (!column.isPlanned()) null else if (drag != null) .grabbing else .grab,
                    .gestures = .{ .drag = column.isPlanned(), .long_press = true },
                    .semantics = .{ .role = .button, .label = label, .actions = if (column.isPlanned()) .initMany(&.{ .show_menu, .focus, .adjust }) else .initMany(&.{ .show_menu, .focus }) },
                    .exit = if (column == .departing) .{ .seconds = departure_fade_seconds, .fade = .ease_out } else null,
                    .clip = .both,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = if (draws_cells) card_padding_in_cells else card_padding },
                    .decoration = .{
                        .background = if (drag != null) colors.get(.surface_sunken) else if (ui.hovered(id)) colors.get(.surface_raised) else colors.get(.surface),
                        .border = .{ .color = if (focused) colors.get(.focus) else colors.get(.outline_muted), .widths = .all(if (focused) 2 else 1) },
                        .corner_radius = .all(6),
                    },
                });
                defer ui.close();
                cardName(ui, shell, column, vessel);
                switch (column) {
                    .requested, .inbound => plannedDetails(ui, shell, vessel),
                    .approach_queue => queuedDetails(ui, shell, vessel),
                    .pilot => pilotDetails(ui, shell, vessel),
                    .berthing => berthingDetails(ui, shell, vessel),
                    .working_cargo => cargoDetails(ui, shell, vessel),
                    .departing => departingDetails(ui, shell, vessel),
                }
                return if (drag) |moving| moving.position else null;
            }

            /// The height a card that just arrived in `column` opens to on
            /// a spring, or null once it has its room.
            fn roomFor(ui: *Ui, shell: *const Shell, column: Column, id: zui.Id) ?f32 {
                const motion = ui.state(id.child("motion"), CardMotion);
                const arrived = motion.column_after_one != 0 and motion.column_after_one != column.index() + 1;
                motion.column_after_one = @intCast(column.index() + 1);
                if (arrived and !shell.reduced_motion) motion.* = .{ .column_after_one = motion.column_after_one, .entering = true, .started = false };
                if (!motion.entering) return null;
                const natural = if (ui.rectOf(id)) |rect| rect.height else return null;
                const height = kit.zui_motion.spring(ui, id.indexedChild("enter", column.index()), f32, if (motion.started) natural else 0, .{ .angular_frequency = 18, .rest_distance = 0.5 });
                if (motion.started and height >= natural - 0.5) {
                    motion.entering = false;
                    return null;
                }
                motion.started = true;
                return height;
            }

            /// Ctrl+Right moves a planned card on; Ctrl+Up and Down move a
            /// queued one through the queue; Enter opens *Clear to
            /// approach*; the arrows alone move between cards.
            fn handleCardKeys(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                const vessel_list = shell.port.snapshot.vesselList();
                const place = for (vessel_list) |*vessel| {
                    if (ui.focused(cardId(vessel.serial))) break page.board.find(vessel_list, vessel.serial) orelse return;
                } else return;
                const vessel = &vessel_list[page.board.list(place.column)[place.position]];
                for (ui.keyEvents()) |key_event| {
                    const control = key_event.modifiers.control;
                    switch (key_event.key) {
                        .up => if (control) page.moveInQueue(shell, vessel, -1) else page.focusAt(ui, shell, place.column, place.position -| 1),
                        .down => if (control) page.moveInQueue(shell, vessel, 1) else page.focusAt(ui, shell, place.column, place.position + 1),
                        .right => if (control) {
                            if (place.column.isPlanned()) page.advance(ui, shell, vessel);
                        } else page.focusBeside(ui, shell, place, 1),
                        .left => if (!control) page.focusBeside(ui, shell, place, -1),
                        .enter, .numpad_enter => if (place.column.isPlanned()) page.planIn(ui, shell, vessel),
                        else => continue,
                    }
                    return;
                }
            }

            /// A requested vessel is accepted; an accepted or queued one
            /// goes through the conflict check toward the dialog.
            fn advance(page: *Schedule, ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
                switch (vessel.phase) {
                    .requested => page.send(shell, .{ .accept = .{ .vessel = vessel.serial } }),
                    .accepted, .queued => page.planIn(ui, shell, vessel),
                    else => {},
                }
            }

            fn moveInQueue(page: *Schedule, shell: *const Shell, vessel: *const port.Vessel, steps: i8) void {
                if (vessel.phase != .queued) return;
                if (steps < 0 and vessel.queue_position == 0) return;
                const position: u8 = if (steps < 0) vessel.queue_position - 1 else vessel.queue_position +| 1;
                if (position >= page.board.list(.approach_queue).len) return;
                page.send(shell, .{ .reorder = .{ .vessel = vessel.serial, .position = position } });
            }

            fn focusAt(page: *Schedule, ui: *Ui, shell: *const Shell, column: Column, position: usize) void {
                const listed = page.board.list(column);
                if (listed.len == 0) return;
                const serial = shell.port.snapshot.vesselList()[listed[@min(position, listed.len - 1)]].serial;
                page.focus_serial = serial;
                ui.requestFocus(cardId(serial));
            }

            /// The nearest column beside `place` that holds a card.
            fn focusBeside(page: *Schedule, ui: *Ui, shell: *const Shell, place: Place, direction: i8) void {
                var column_index: isize = @intCast(place.column.index());
                while (true) {
                    column_index += direction;
                    if (column_index < 0 or column_index >= column_count) return;
                    const column: Column = @enumFromInt(column_index);
                    if (page.board.list(column).len == 0) continue;
                    return page.focusAt(ui, shell, column, place.position);
                }
            }

            fn undoClearance(page: *Schedule, shell: *const Shell, serial: u32) void {
                const vessel = shell.port.snapshot.vesselBySerial(serial) orelse return;
                if (vessel.phase == .cleared and !vessel.pilot_aboard) {
                    page.send(shell, .{ .hold = .{ .vessel = serial } });
                } else {
                    var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    const message = shell.message(.schedule_too_late_to_undo, .{ .vessel = messages_module.textOf(vessel.name, &name_bytes) });
                    _ = page.toasts.push(.{ .message = message, .tone = .danger });
                }
            }

            fn cardMenu(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                if (page.menu_serial == 0) return;
                const vessel = shell.port.snapshot.vesselBySerial(page.menu_serial) orelse {
                    page.menu_open = false;
                    page.menu_serial = 0;
                    return;
                };
                var label_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                const label = messages_module.textOf(vessel.name, &label_bytes);
                const opened = shell.widgets.contextMenu(ui, card_menu_id, cardId(vessel.serial), &page.menu_open, .{ .label = label }) orelse return;
                defer opened.end(ui);
                const plannable = switch (vessel.phase) {
                    .requested, .accepted, .queued => true,
                    else => false,
                };
                if (opened.item(ui, shell.message(.schedule_menu_clear_to_approach, .{}), .{ .disabled = !plannable })) page.planIn(ui, shell, vessel);
                if (opened.item(ui, shell.message(.schedule_menu_hold, .{}), .{ .disabled = vessel.phase != .cleared or vessel.pilot_aboard })) page.send(shell, .{ .hold = .{ .vessel = vessel.serial } });
                if (opened.item(ui, shell.message(.schedule_menu_open_in_harbour, .{}), .{})) shell.requestScreen(.harbour_map);
                opened.separator(ui);
                if (opened.item(ui, shell.message(.schedule_menu_message_master, .{}), .{})) {
                    const message = shell.message(.schedule_message_sent, .{ .vessel = label });
                    _ = page.toasts.push(.{ .message = message, .tone = .success });
                }
            }

            fn clearDialog(page: *Schedule, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                const vessel = snapshot.vesselBySerial(page.clearing.serial);
                const plannable = if (vessel) |named| switch (named.phase) {
                    .requested, .accepted, .queued => true,
                    else => false,
                } else false;
                if (!plannable) page.dialog_open = false;
                const plan: ?ApproachPlan = if (vessel) |named| switch (checkApproach(snapshot, named.*)) {
                    .clear => |plan| plan,
                    .refused => null,
                } else null;
                if (plan == null) page.dialog_open = false;

                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                const title = if (vessel) |named| shell.message(.schedule_clear_title, .{ .vessel = messages_module.textOf(named.name, &name_bytes) }) else shell.message(.schedule_clear_to_approach, .{});
                const opened = widgets.dialog(ui, clear_dialog_id, &page.dialog_open, .{ .title = title, .description = shell.message(.schedule_clear_description, .{}), .initial_focus = clear_confirm_id }) orelse return;
                defer opened.end(ui);
                const named = vessel orelse return;
                const approach = plan orelse return;

                var label_bytes: [port.berth_count][berth_label_capacity]u8 = undefined;
                var labels: [port.berth_count][]const u8 = undefined;
                for (approach.berths(), 0..) |berth, choice| {
                    const berth_plan = port.berth_plans[berth];
                    labels[choice] = shell.messages.textInto(.schedule_berth_label, .{ .berth = berth_plan.name, .length = berth_plan.length_metres, .depth = @as(f32, @floatFromInt(berth_plan.depth_decimetres)) / 10 }, &label_bytes[choice]);
                }
                page.clearing.berth_choice = @min(page.clearing.berth_choice, approach.fitting_count - 1);
                widgets.labeledRow(ui, shell.message(.schedule_berth, .{}));
                _ = widgets.dropdown(ui, clear_berth_id, &page.clearing.berth_choice, labels[0..approach.fitting_count], .{ .label = shell.message(.schedule_berth, .{}) });
                ui.close();
                const berth = approach.fitting_berths[page.clearing.berth_choice];

                widgets.labeledRow(ui, shell.message(.schedule_tide_window, .{}));
                clockReadout(ui, shell, ids.@"schedule.clear.window", approach.window.opens, shell.message(.schedule_window_opens, .{}));
                shell.label(ui, .caption, shell.message(.schedule_window_to, .{}));
                clockReadout(ui, shell, ids.@"schedule.clear.window_closes", approach.window.closes, shell.message(.schedule_window_closes, .{}));
                ui.close();

                widgets.labeledRow(ui, shell.message(.schedule_tugs, .{}));
                page.clearing.tugs = std.math.clamp(page.clearing.tugs, approach.least_tugs, @max(approach.least_tugs, approach.free_tugs));
                _ = widgets.numberStepper(ui, clear_tugs_id, &page.clearing.tugs, .{ .min = @floatFromInt(approach.least_tugs), .max = @floatFromInt(@max(approach.least_tugs, approach.free_tugs)), .unit = shell.message(.schedule_tugs_unit, .{}), .label = shell.message(.schedule_tugs, .{}) });
                ui.close();

                widgets.labeledRow(ui, shell.message(.schedule_pilot, .{}));
                widgets.readout(ui, ids.@"schedule.clear.pilots", .{ .widest = "8", .unit = shell.message(.schedule_pilots_of_free, .{ .count = port.pilot_count }), .label = shell.message(.schedule_pilots_free, .{}) }, "{d}", .{port.pilot_count -| snapshot.pilots_in_use});
                ui.close();

                const occupant = snapshot.berths[berth].occupant;
                if (occupant != 0 and occupant != named.serial) {
                    shell.labelColored(ui, .caption, shell.colors.get(.on_warning_container), shell.message(.schedule_berth_still_taken, .{}));
                } else if (snapshot.weather.wind_deciknots > snapshot.rules.berthing_wind_limit_deciknots) {
                    shell.labelColored(ui, .caption, shell.colors.get(.on_warning_container), shell.message(.schedule_berthing_suspended, .{}));
                }

                opened.actions(ui);
                if (widgets.button(ui, clear_cancel_id, shell.message(.schedule_cancel, .{}), .{ .variant = .tertiary })) page.dialog_open = false;
                if (widgets.button(ui, clear_queue_id, shell.message(.schedule_queue, .{}), .{ .variant = .secondary })) {
                    page.sendPlan(shell, named, berth);
                    page.dialog_open = false;
                }
                if (widgets.button(ui, clear_confirm_id, shell.message(.schedule_clear_to_approach, .{}), .{ .variant = .primary })) {
                    page.sendPlan(shell, named, berth);
                    page.send(shell, .{ .clear_to_approach = .{ .vessel = named.serial, .tugs = page.clearing.tugs } });
                    page.dialog_open = false;
                    const message = shell.message(.schedule_cleared_to_approach, .{ .vessel = messages_module.textOf(named.name, &name_bytes), .berth = port.berth_plans[berth].name });
                    _ = page.toasts.push(.{ .message = message, .action = shell.message(.schedule_undo, .{}), .tone = .success, .tag = named.serial });
                }
                ui.close();
            }

            /// Accepts a vessel still requested, and queues it for `berth`.
            fn sendPlan(page: *Schedule, shell: *const Shell, vessel: *const port.Vessel, berth: u8) void {
                if (vessel.phase == .requested) page.send(shell, .{ .accept = .{ .vessel = vessel.serial } });
                if (vessel.phase != .queued or vessel.berth != berth) page.send(shell, .{ .queue = .{ .vessel = vessel.serial, .berth = berth } });
            }

            /// A row of deep water for the day, then a row per berth: its
            /// bookings as ranges, high waters and fronts as markers, and
            /// the playhead at now.
            fn declareTimeline(ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const views = views_of(shell.widgets);
                const day_starts = snapshot.now - snapshot.timeOfDay();
                var markers: [timeline_markers_most]f64 = undefined;
                var marker_count: usize = 0;
                var high_water = snapshot.scenario().tide.nextHighWater(day_starts);
                while (high_water < day_starts + seconds_per_day and marker_count < markers.len) : (high_water = snapshot.scenario().tide.nextHighWater(high_water + 1)) {
                    markers[marker_count] = minuteOfDay(high_water, day_starts);
                    marker_count += 1;
                }
                for (snapshot.scenario().fronts) |front| {
                    if (marker_count == markers.len or front.starts_at < day_starts or front.starts_at >= day_starts + seconds_per_day) continue;
                    markers[marker_count] = minuteOfDay(front.starts_at, day_starts);
                    marker_count += 1;
                }

                ui.open(.{ .id = timeline_id, .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 10 }, .scroll = .{} });
                defer ui.close();
                shell.labelColored(ui, .caption, shell.colors.get(.on_surface_muted), shell.message(.schedule_timeline_caption, .{}));

                var ranges: [timeline_ranges_most]kit.zui_widgets_views.TimeRange = undefined;
                var range_count: usize = 0;
                var at = day_starts;
                while (range_count < ranges.len) {
                    const window = snapshot.nextTideWindow(deep_water_draft_decimetres, at) orelse break;
                    if (window.opens >= day_starts + seconds_per_day) break;
                    ranges[range_count] = .{ .start = minuteOfDay(window.opens, day_starts), .end = minuteOfDay(window.closes, day_starts) };
                    range_count += 1;
                    at = window.closes + 1;
                }
                timelineRow(ui, shell, views, shell.message(.schedule_deep_water, .{}), 0, ranges[0..range_count], markers[0..marker_count]);

                for (port.berth_plans, 0..) |plan, berth| {
                    range_count = 0;
                    for (snapshot.vesselList()) |vessel| {
                        if (vessel.berth != @as(u8, @intCast(berth)) or range_count == ranges.len) continue;
                        const booked = bookingOf(snapshot, vessel) orelse continue;
                        if (booked.end <= day_starts or booked.start >= day_starts + seconds_per_day) continue;
                        ranges[range_count] = .{ .start = minuteOfDay(booked.start, day_starts), .end = minuteOfDay(booked.end, day_starts) };
                        range_count += 1;
                    }
                    timelineRow(ui, shell, views, plan.name, berth + 1, ranges[0..range_count], markers[0..marker_count]);
                }
            }

            const Booking = struct { start: u32, end: u32 };

            /// When a vessel holds its berth, as the plan expects it: from its
            /// ETA, or its discharge so far, until its cargo is worked.
            fn bookingOf(snapshot: *const kit.port_feed.Snapshot, vessel: port.Vessel) ?Booking {
                var cranes: u32 = 0;
                for (snapshot.crane_berths) |crane_berth| cranes += @intFromBool(vessel.berth == crane_berth);
                const working_cranes = @max(1, if (vessel.phase == .working) cranes else planned_cranes_per_call);
                const left = (vessel.moves -| vessel.discharged) * planned_seconds_per_crane_move / working_cranes;
                return switch (vessel.phase) {
                    .queued, .cleared, .berthing => .{ .start = vessel.estimated_eta, .end = vessel.estimated_eta + left },
                    .working => .{ .start = snapshot.now -| vessel.discharged * planned_seconds_per_crane_move / working_cranes, .end = snapshot.now + left },
                    else => null,
                };
            }

            fn timelineRow(ui: *Ui, shell: *const Shell, views: anytype, name: []const u8, row: usize, ranges: []const kit.zui_widgets_views.TimeRange, markers: []const f64) void {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(96) } } });
                shell.label(ui, .body, name);
                ui.close();
                var playhead = minuteOfDay(shell.port.snapshot.now, shell.port.snapshot.now - shell.port.snapshot.timeOfDay());
                const label = shell.message(.schedule_timeline_row_label, .{ .row = name });
                _ = views.timeline(ui, timeline_id.indexedChild("row", row), &playhead, .{ .duration = minutes_per_day, .ranges = ranges, .markers = markers, .step = 15, .label = label });
            }

            /// `at` as minutes into the day that starts at `day_starts`, held
            /// to that day.
            fn minuteOfDay(at: u32, day_starts: u32) f64 {
                return @as(f64, @floatFromInt(@min(at -| day_starts, seconds_per_day))) / 60;
            }
        };

        fn cardName(ui: *Ui, shell: *const Shell, column: Column, vessel: *const port.Vessel) void {
            const name_style = shell.style(.body, shell.colors.get(.on_surface));
            const two_lines = ui.measureText("Ag", name_style)[1] * 2;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fitBetween(0, two_lines) }, .child_gap = detail_gap }, .clip = .vertical });
            defer ui.close();
            if (column == .approach_queue) shell.widgets.readout(ui, cardId(vessel.serial).child("place"), .{ .widest = "88", .label = shell.message(.schedule_place_in_queue, .{}) }, "{d}", .{vessel.queue_position + 1});
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            var name_bytes: [48]u8 = undefined;
            ui.text(std.fmt.bufPrint(&name_bytes, "{f}", .{vessel.name}) catch "", name_style);
            ui.close();
        }

        fn detailRow(ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = detail_gap, .child_alignment = .{ .y = detail_alignment } } });
        }

        /// Readouts stand taller than captions; centred, they round to
        /// different rows of cells.
        const detail_alignment: zui.Alignment = if (draws_cells) .start else .center;

        fn caption(ui: *Ui, shell: *const Shell, content: []const u8) void {
            shell.labelColored(ui, .caption, shell.colors.get(.on_surface_muted), content);
        }

        fn plannedDetails(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
            const id = cardId(vessel.serial);
            const widgets = shell.widgets;
            detailRow(ui);
            caption(ui, shell, shell.message(.schedule_eta, .{}));
            clockReadout(ui, shell, id.child("eta"), vessel.estimated_eta, shell.message(.schedule_estimated_arrival, .{}));
            const days_ahead = (vessel.estimated_eta / seconds_per_day) -| (shell.port.snapshot.now / seconds_per_day);
            var day_bytes: [8]u8 = undefined;
            const day = if (days_ahead == 0) "" else std.fmt.bufPrint(&day_bytes, "+{d}d", .{days_ahead}) catch "";
            widgets.readout(ui, id.child("eta_day"), .{ .widest = "+8d", .overflow = "+9d", .label = shell.message(.schedule_days_ahead, .{}) }, "{s}", .{day});
            ui.close();
            detailRow(ui);
            widgets.readout(ui, id.child("length"), .{ .widest = "888", .unit = "m", .label = shell.message(.schedule_length_label, .{}) }, "{d}", .{vessel.length_metres});
            caption(ui, shell, shell.message(.schedule_long, .{}));
            ui.close();
            detailRow(ui);
            const draft = Depth.of(vessel.draft_decimetres, shell.units);
            widgets.readout(ui, id.child("draft"), .{ .widest = "88.8", .unit = draft.unit, .overflow = "deep", .label = shell.message(.schedule_draft_label, .{}) }, "{d:.1}", .{draft.value});
            caption(ui, shell, shell.message(.schedule_draft, .{}));
            ui.close();
            const late = vessel.minutesLate();
            if (late != 0) {
                detailRow(ui);
                widgets.readout(ui, id.child("late"), .{ .widest = "+888", .unit = "min", .overflow = "late", .label = shell.message(.schedule_minutes_behind_booking, .{}) }, "{s}{d}", .{ if (late > 0) "+" else "-", @abs(late) });
                caption(ui, shell, if (late > 0) shell.message(.schedule_late, .{}) else shell.message(.schedule_early, .{}));
                ui.close();
            }
        }

        fn queuedDetails(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
            const id = cardId(vessel.serial);
            const snapshot = shell.port.snapshot;
            detailRow(ui);
            if (vessel.berth) |berth| caption(ui, shell, port.berth_plans[berth].name);
            caption(ui, shell, shell.message(.schedule_eta, .{}));
            clockReadout(ui, shell, id.child("eta"), vessel.estimated_eta, shell.message(.schedule_estimated_arrival, .{}));
            ui.close();
            detailRow(ui);
            if (snapshot.nextTideWindow(vessel.draft_decimetres, @max(snapshot.now, vessel.estimated_eta))) |window| {
                caption(ui, shell, shell.message(.schedule_water, .{}));
                clockReadout(ui, shell, id.child("window"), window.opens, shell.message(.schedule_tide_window_opens, .{}));
            } else shell.labelColored(ui, .caption, shell.colors.get(.on_warning_container), shell.message(.schedule_no_tide_window, .{}));
            ui.close();
        }

        fn pilotDetails(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
            const id = cardId(vessel.serial);
            detailRow(ui);
            caption(ui, shell, switch (vessel.motion) {
                .at_sea, .underway => if (vessel.pilot_aboard) shell.message(.schedule_pilot_aboard_in_channel, .{}) else shell.message(.schedule_steaming_for_pilot, .{}),
                .anchored => shell.message(.schedule_at_anchor, .{}),
                .waiting_for_pilot => shell.message(.schedule_waiting_for_pilot, .{}),
                .waiting_for_water => shell.message(.schedule_pilot_aboard_waiting_for_water, .{}),
                .alongside => shell.message(.schedule_alongside, .{}),
            });
            ui.close();
            detailRow(ui);
            caption(ui, shell, shell.message(.schedule_eta, .{}));
            clockReadout(ui, shell, id.child("eta"), vessel.estimated_eta, shell.message(.schedule_estimated_arrival, .{}));
            if (vessel.berth) |berth| caption(ui, shell, port.berth_plans[berth].name);
            ui.close();
        }

        fn berthingDetails(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
            const id = cardId(vessel.serial);
            detailRow(ui);
            caption(ui, shell, shell.message(.schedule_tugs_fast, .{}));
            shell.widgets.readout(ui, id.child("tugs"), .{ .widest = "8", .label = shell.message(.schedule_tugs_fast_label, .{}) }, "{d}", .{vessel.tugs_fast});
            ui.close();
            detailRow(ui);
            shell.widgets.readout(ui, id.child("to_quay"), .{ .widest = "888", .unit = "m", .label = shell.message(.schedule_to_the_quay_label, .{}) }, "{d}", .{vessel.berthing_distance_millimetres / 1000});
            caption(ui, shell, shell.message(.schedule_to_the_quay, .{}));
            ui.close();
        }

        fn cargoDetails(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
            const id = cardId(vessel.serial);
            const snapshot = shell.port.snapshot;
            var cranes: u32 = 0;
            for (snapshot.crane_berths) |crane_berth| cranes += @intFromBool(vessel.berth == crane_berth);
            detailRow(ui);
            if (vessel.berth) |berth| caption(ui, shell, port.berth_plans[berth].name);
            shell.widgets.readout(ui, id.child("cranes"), .{ .widest = "8", .label = shell.message(.schedule_cranes_working, .{}) }, "{d}", .{cranes});
            caption(ui, shell, if (cranes == 1) shell.message(.schedule_crane, .{}) else shell.message(.schedule_cranes, .{}));
            ui.close();
            const fraction = @as(f32, @floatFromInt(vessel.discharged)) / @as(f32, @floatFromInt(@max(1, vessel.moves)));
            detailRow(ui);
            shell.widgets.readout(ui, id.child("discharged"), .{ .widest = "100", .unit = "%", .label = shell.message(.schedule_discharged, .{}) }, "{d}", .{vessel.discharged * 100 / @max(1, vessel.moves)});
            ui.open(.{ .id = id.child("progress"), .semantics = .{ .role = .progress_bar, .label = shell.message(.schedule_discharged, .{}), .value = .{ .range = .{ .value = fraction } } }, .layout = .{ .sizing = .{ .width = .grow }, .child_alignment = .{ .y = .center } } });
            shell.meter(ui, fraction, shell.colors.get(.accent), 4);
            ui.close();
            ui.close();
            if (vessel.customs_holds != 0) {
                detailRow(ui);
                shell.widgets.readout(ui, id.child("holds"), .{ .widest = "888", .overflow = "999+", .label = shell.message(.schedule_on_customs_hold_label, .{}) }, "{d}", .{vessel.customs_holds});
                shell.labelColored(ui, .caption, shell.colors.get(.on_warning_container), shell.message(.schedule_on_customs_hold, .{}));
                ui.close();
            }
        }

        fn departingDetails(ui: *Ui, shell: *const Shell, vessel: *const port.Vessel) void {
            detailRow(ui);
            caption(ui, shell, if (vessel.pilot_aboard) shell.message(.schedule_outbound_pilot_aboard, .{}) else shell.message(.schedule_outbound_pilot_away, .{}));
            ui.close();
        }

        fn clockReadout(ui: *Ui, shell: *const Shell, id: zui.Id, seconds: u32, label: []const u8) void {
            const clock = Clock.of(seconds, shell.units);
            const widest = if (shell.units.hours == .twelve) "88:88 PM" else if (shell.units.clock == .utc) "88:88 UTC" else "88:88";
            shell.widgets.readout(ui, id, .{ .widest = widest, .label = label }, "{f}", .{clock});
        }

        fn dropIndicator(ui: *Ui, shell: *const Shell) void {
            ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(3) } }, .decoration = .{ .background = shell.colors.get(.accent), .corner_radius = .all(1.5) } });
        }

        fn dragGhost(ui: *Ui, shell: *const Shell, drag: Schedule.DragSeen) void {
            const colors = shell.colors;
            ui.open(.{
                .id = ids.@"schedule.ghost",
                .floating = .{ .attach_to = .root, .offset = .{ drag.position[0] + 12, drag.position[1] + 8 }, .z = 400, .capture = false },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(column_width) }, .padding = .all(8) },
                .decoration = .{ .background = colors.get(.surface_raised), .border = .{ .color = colors.get(.accent), .widths = .all(1) }, .corner_radius = .all(6) },
                .effects = &.{ .shadow = .{ .color = .rgba(0x00000050), .offset = .{ 0, 8 }, .blur = 20 } },
            });
            defer ui.close();
            var name_bytes: [48]u8 = undefined;
            shell.label(ui, .body, std.fmt.bufPrint(&name_bytes, "{f}", .{drag.vessel.name}) catch "");
        }

        fn revealInList(ui: *Ui, column: Column, card: zui.Rect) void {
            const list_id = columnListId(column);
            const visible = ui.rectOf(list_id) orelse return;
            var offset = ui.scrollOffset(list_id);
            if (card.y < visible.y) offset[1] -= visible.y - card.y;
            if (card.y + card.height > visible.y + visible.height) offset[1] += card.y + card.height - visible.y - visible.height;
            ui.setScrollOffset(list_id, .{ offset[0], @max(0, offset[1]) });
        }
    };
}
