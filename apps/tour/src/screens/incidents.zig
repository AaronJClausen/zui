const std = @import("std");
const zui = @import("zui");
const messages_module = @import("../messages.zig");
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const scenarios = port.scenarios;
const incidents_file = @This();

/// What a replay steps: as many vessels as the tour's model keeps, so a
/// replay is the same run, and rings only as deep as the page reads them.
pub const replay_capacity: port.Capacity = .{ .vessels = port_feed.capacity.vessels, .events = 256, .telemetry = 64, .command_log = 64 };
pub const ReplayModel = port.Port(replay_capacity);

/// The run the page keeps a recording of: the night of the allision at
/// berth 4, from the scenario's start.
pub const recorded_scenario = &scenarios.night_gale;
pub const recorded_vessel = scenarios.night_gale_kestrel_ore_serial;
pub const recording_ticks = 240;
pub const recording_seconds = recording_ticks * port.tick_seconds;
/// The tugs a branch may keep fast: none can be added to those the
/// recording cleared her with.
pub const most_tugs_kept = 2;
/// A branch with more tugs berths slower than the recording, so it runs
/// on for as long as this.
pub const branch_most_ticks = 3 * 3600 / port.tick_seconds;
const replay_seconds_per_second = 60;
const most_markers = 8;
const most_live_incidents = port_feed.capacity.incidents;
const channel_metres = @as(u32, @intCast(port.pilot_station_decimetres[1] - port.turning_basin_decimetres[1])) / 10;
const berthing_metres = 400;
const list_width = 300;
const approach_height = 72;
const quay_width = 6;
const hull_width = 56;
const hull_height = 18;
const tug_side = 10;

const ids = zui.ids(.{
    "incidents.list",
    "incidents.detail",
    "incidents.approach",
    "incidents.time",
    "incidents.timeline",
    "incidents.previous",
    "incidents.play",
    "incidents.next",
    "incidents.proof",
    "incidents.what_if",
    "incidents.tugs",
    "incidents.run",
    "incidents.outcome",
});

pub const approach_id = ids.@"incidents.approach";
/// The scrubber, a `timeline`; its track, which takes the keys, is
/// `timeline_id.child("track")`.
pub const timeline_id = ids.@"incidents.timeline";
pub const previous_id = ids.@"incidents.previous";
pub const play_id = ids.@"incidents.play";
pub const next_id = ids.@"incidents.next";
/// The line saying whether the replay matches the recording.
pub const proof_id = ids.@"incidents.proof";
/// The *What if*'s stepper of the tugs kept fast, and its button.
pub const tugs_id = ids.@"incidents.tugs";
pub const run_id = ids.@"incidents.run";
pub const outcome_id = ids.@"incidents.outcome";

/// The button that jumps the replay to a marker.
pub fn markerId(index: usize) zui.Id {
    return .indexed("incidents.marker", index);
}

/// The incident list's row: 0 is the recorded one, then the live run's.
pub fn incidentRowId(index: usize) zui.Id {
    return .indexed("incidents.row", index);
}

/// The moment the recording reaches after `tick` steps, in the port's time.
pub fn instantOf(tick: u32) u32 {
    return recorded_scenario.starts_at + tick * port.tick_seconds;
}

pub const MarkerKind = enum {
    cleared,
    tugs_fast,
    tug_released,
    contact,
    alongside,
};

/// What happened at `at` in the port's time, first seen in the state at `tick`.
pub const Marker = struct { tick: u32, at: u32, kind: MarkerKind };

/// One tick of the recorded approach: the model's checksum, and what the
/// replay draws of her.
pub const Recorded = struct {
    checksum: u64 = 0,
    metres_to_quay: u32 = 0,
    closing_millimetres_per_second: u32 = 0,
    tugs_fast: u8 = 0,
    gust: u16 = 0,

    fn of(model: *ReplayModel) Recorded {
        const vessel = model.vesselBySerial(recorded_vessel).?;
        return .{
            .checksum = model.checksum(),
            .metres_to_quay = metresToQuay(vessel.*),
            .closing_millimetres_per_second = if (vessel.phase == .berthing or vessel.phase == .working) vessel.closing_speed_millimetres_per_second else 0,
            .tugs_fast = vessel.tugs_fast,
            .gust = model.weather.gusting_wind_deciknots,
        };
    }
};

fn metresToQuay(vessel: port.Vessel) u32 {
    return switch (vessel.phase) {
        .berthing => vessel.berthing_distance_millimetres / 1000,
        .working, .departing, .departed => 0,
        else => @as(u32, @intCast(@abs(vessel.position_decimetres[1] - port.turning_basin_decimetres[1]))) / 10 + berthing_metres,
    };
}

/// The run as it happened, tick by tick, with its markers and the incident
/// it ended in.
pub const Recording = struct {
    ticks: [recording_ticks + 1]Recorded = undefined,
    markers: [most_markers]Marker = undefined,
    marker_seconds: [most_markers]f64 = undefined,
    marker_count: usize = 0,
    incident: ?port.Incident = null,

    /// Runs the scenario on `model` from its start for the recording's length.
    pub fn record(recording: *Recording, model: *ReplayModel) void {
        recording.* = .{};
        model.init(recorded_scenario);
        var cursor: u64 = 0;
        for (0..recording_ticks + 1) |tick| {
            recording.ticks[tick] = .of(model);
            if (tick == recording_ticks) break;
            model.step();
            var events = model.events.read(&cursor);
            while (events.next()) |event| {
                if (event.vessel == recorded_vessel) recording.mark(event, @intCast(tick + 1));
            }
        }
        for (model.incidentList()) |incident| {
            if (incident.vessel == recorded_vessel) recording.incident = incident;
        }
    }

    fn mark(recording: *Recording, event: port.Event, tick: u32) void {
        const kind: MarkerKind = switch (event.kind) {
            .cleared => .cleared,
            .tugs_fast => .tugs_fast,
            .tug_released => .tug_released,
            .allision => .contact,
            .alongside => if (recording.markerOf(.contact) != null) return else .alongside,
            else => return,
        };
        if (recording.marker_count == most_markers) return;
        recording.markers[recording.marker_count] = .{ .tick = tick, .at = event.at, .kind = kind };
        recording.marker_seconds[recording.marker_count] = @floatFromInt(tick * port.tick_seconds);
        recording.marker_count += 1;
    }

    pub fn markerList(recording: *const Recording) []const Marker {
        return recording.markers[0..recording.marker_count];
    }

    pub fn markerOf(recording: *const Recording, kind: MarkerKind) ?Marker {
        for (recording.markerList()) |marker| {
            if (marker.kind == kind) return marker;
        }
        return null;
    }
};

/// What a branch of the recording came to: whether she touched the quay,
/// when she lay alongside, and how fast she closed it.
pub const Outcome = struct {
    from_tick: u32,
    tugs_kept: u8,
    /// The port's time she lay alongside, or null if she had not after
    /// `branch_most_ticks`.
    alongside_at: ?u32 = null,
    impact_millimetres_per_second: u32 = 0,
    contact: bool = false,
    /// The branch's model at `from_tick`, before it changed anything.
    checksum_at_branch: u64 = 0,
};

/// A time of day in the port, to the second.
const Moment = struct {
    seconds: u32,

    pub fn format(moment: Moment, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const of_day = moment.seconds % port.seconds_per_day;
        try writer.print("{d:0>2}:{d:0>2}:{d:0>2}", .{ of_day / 3600, of_day / 60 % 60, of_day % 60 });
    }
};

fn metresPerSecond(millimetres_per_second: u32) f32 {
    return @as(f32, @floatFromInt(millimetres_per_second)) / 1000;
}

fn knots(tenths: u16) f32 {
    return @as(f32, @floatFromInt(tenths)) / 10;
}

/// A moment as the messages' `text` placeholders take it.
const moment_bytes = 8;

fn momentText(seconds: u32, buffer: *[moment_bytes]u8) []const u8 {
    return messages_module.textOf(Moment{ .seconds = seconds }, buffer);
}

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const views_of = kit.zui_widgets_views.of;
    return struct {
        /// *Night gale*'s allision, replayed from its scenario: a scrubber
        /// with the approach's markers, a checksum at every instant that
        /// proves the replay is the recording, and a *What if* that runs a
        /// copy from the scrubber's instant with other tugs. The live run's
        /// incidents are listed beside it.
        pub const Incidents = struct {
            /// The page's ids and its recording, for a test that reaches
            /// into Incidents.
            pub const parts = incidents_file;

            recorded: bool = false,
            recording: Recording = .{},
            replay: ReplayModel = undefined,
            /// Seconds into the recording the scrubber stands at.
            playhead: f64 = 0,
            playing: bool = false,
            branch: ReplayModel = undefined,
            branch_scenario: port.Scenario = undefined,
            branch_script: [recorded_scenario.script.len]port.ScriptedCommand = undefined,
            tugs_kept: u8 = most_tugs_kept,
            outcome: ?Outcome = null,
            /// 0 for the recorded incident, then the live run's from 1.
            selected: usize = 0,
            /// The live run's incidents, from its events.
            live: [most_live_incidents]port.Incident = undefined,
            live_count: usize = 0,
            live_run: u32 = 0,
            events_taken: bool = false,

            pub fn declare(self: *Incidents, ui: *Ui, shell: *const Shell) void {
                if (!self.recorded) self.startRecording();
                self.takeIncidents(shell);
                self.events_taken = true;
                self.play(ui);

                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                self.incidentList(ui, shell);
                if (self.selected == 0) self.recordedIncident(ui, shell) else self.liveIncident(ui, shell);
            }

            /// Keeps the live run's incidents while another page is shown.
            pub fn afterFrame(self: *Incidents, _: *const Ui, shell: *const Shell) void {
                if (!self.events_taken) self.takeIncidents(shell);
                self.events_taken = false;
            }

            /// The live run's incidents, oldest first.
            pub fn liveIncidents(self: *const Incidents) []const port.Incident {
                return self.live[0..self.live_count];
            }

            fn takeIncidents(self: *Incidents, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != self.live_run) {
                    self.live_run = snapshot.run;
                    self.live_count = 0;
                    self.selected = 0;
                }
                for (shell.port.events) |event| {
                    if (self.live_count == most_live_incidents) return;
                    const incident: port.Incident = switch (event.kind) {
                        .allision => .{
                            .at = event.at,
                            .kind = .allision,
                            .vessel = event.vessel,
                            .berth = if (snapshot.vesselBySerial(event.vessel)) |struck| struck.berth orelse 0 else 0,
                            .impact_millimetres_per_second = @intCast(@max(0, event.value)),
                            .wind_deciknots = snapshot.weather.gusting_wind_deciknots,
                        },
                        .breaker_tripped => .{ .at = event.at, .kind = .breaker_trip, .wind_deciknots = snapshot.weather.gusting_wind_deciknots },
                        else => continue,
                    };
                    self.live[self.live_count] = incident;
                    self.live_count += 1;
                }
            }

            fn startRecording(self: *Incidents) void {
                self.recording.record(&self.replay);
                self.recorded = true;
                self.seek(0);
            }

            /// The tick the scrubber stands at.
            pub fn playheadTick(self: *const Incidents) u32 {
                return @min(recording_ticks, @as(u32, @intFromFloat(@round(self.playhead / port.tick_seconds))));
            }

            /// Steps the replay to `tick`: on from where it is, or again from
            /// the scenario's start when the tick is behind it.
            pub fn seek(self: *Incidents, tick: u32) void {
                const target: u32 = @min(tick, recording_ticks);
                if (target < self.replay.tick) self.replay.init(recorded_scenario);
                while (self.replay.tick < target) self.replay.step();
            }

            /// Whether the replay at its tick is the model the recording held there.
            pub fn replayMatches(self: *const Incidents) bool {
                return self.replay.checksum() == self.recording.ticks[self.replay.tick].checksum;
            }

            fn moveTo(self: *Incidents, tick: u32) void {
                const shown: u32 = @min(tick, recording_ticks);
                self.playhead = @floatFromInt(shown * port.tick_seconds);
                self.seek(self.playheadTick());
            }

            fn play(self: *Incidents, ui: *Ui) void {
                if (!self.playing) return;
                self.playhead = @min(self.playhead + @as(f64, ui.dt()) * replay_seconds_per_second, recording_seconds);
                self.seek(self.playheadTick());
                if (self.playhead >= recording_seconds) {
                    self.playing = false;
                    return;
                }
                const into_tick = @mod(self.playhead, port.tick_seconds);
                ui.requestFrameAt(ui.now().addSeconds((port.tick_seconds - into_tick) / replay_seconds_per_second));
            }

            fn incidentList(self: *Incidents, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                shell.openScrollingCard(ui, ids.@"incidents.list", shell.message(.incidents_title, .{}), .{ .width = .fixed(list_width), .height = .grow });
                defer ui.close();
                shell.label(ui, .caption, shell.message(.incidents_recorded_heading, .{}));
                if (self.recording.incident) |incident| {
                    if (widgets.button(ui, incidentRowId(0), incidentLabel(shell, incident), .{ .variant = if (self.selected == 0) .primary else .secondary, .width = .grow })) self.selected = 0;
                    shell.label(ui, .caption, shell.message(.incidents_scenario_recorded, .{ .scenario = recorded_scenario.name }));
                }
                shell.divider(ui);
                shell.label(ui, .caption, shell.message(.incidents_live_heading, .{}));
                const live = self.liveIncidents();
                if (live.len == 0) shell.label(ui, .body, shell.message(.incidents_none_yet, .{}));
                for (live, 1..) |incident, row| {
                    if (widgets.button(ui, incidentRowId(row), incidentLabel(shell, incident), .{ .variant = if (self.selected == row) .primary else .secondary, .width = .grow })) self.selected = row;
                }
                if (self.selected > live.len) self.selected = 0;
            }

            fn incidentLabel(shell: *const Shell, incident: port.Incident) []const u8 {
                var moment_buffer: [moment_bytes]u8 = undefined;
                const moment = momentText(incident.at, &moment_buffer);
                return switch (incident.kind) {
                    .allision => shell.message(.incidents_allision_label, .{ .berth = @as(u32, incident.berth) + 1, .moment = moment }),
                    .breaker_trip => shell.message(.incidents_breaker_label, .{ .moment = moment }),
                };
            }

            fn liveIncident(self: *const Incidents, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                const incident = self.live[self.selected - 1];
                shell.openScrollingCard(ui, ids.@"incidents.detail", "", .{ .width = .grow, .height = .grow });
                defer ui.close();
                var moment_buffer: [moment_bytes]u8 = undefined;
                const moment = momentText(incident.at, &moment_buffer);
                switch (incident.kind) {
                    .allision => {
                        if (snapshot.vesselBySerial(incident.vessel)) |struck| {
                            var name_buffer: [messages_module.vessel_name_bytes]u8 = undefined;
                            shell.label(ui, .heading, shell.message(.incidents_allision_vessel_heading, .{ .berth = @as(u32, incident.berth) + 1, .moment = moment, .vessel = messages_module.textOf(struck.name, &name_buffer) }));
                        } else shell.label(ui, .heading, shell.message(.incidents_allision_label, .{ .berth = @as(u32, incident.berth) + 1, .moment = moment }));
                        shell.label(ui, .body, shell.message(.incidents_allision_closing, .{ .speed = metresPerSecond(incident.impact_millimetres_per_second), .gust = knots(incident.wind_deciknots) }));
                    },
                    .breaker_trip => {
                        shell.label(ui, .heading, shell.message(.incidents_breaker_label, .{ .moment = moment }));
                        shell.label(ui, .body, shell.message(.incidents_breaker_cause, .{}));
                    },
                }
                shell.label(ui, .caption, shell.message(.incidents_live_note, .{}));
            }

            fn recordedIncident(self: *Incidents, ui: *Ui, shell: *const Shell) void {
                shell.openScrollingCard(ui, ids.@"incidents.detail", "", .{ .width = .grow, .height = .grow });
                defer ui.close();
                if (self.recording.incident) |incident| {
                    var moment_buffer: [moment_bytes]u8 = undefined;
                    var name_buffer: [messages_module.vessel_name_bytes]u8 = undefined;
                    const kind = switch (incident.kind) {
                        .allision => shell.message(.incidents_kind_allision, .{}),
                        .breaker_trip => shell.message(.incidents_kind_breaker_trip, .{}),
                    };
                    shell.label(ui, .heading, shell.message(.incidents_recorded_incident, .{ .kind = kind, .berth = @as(u32, incident.berth) + 1, .moment = momentText(incident.at, &moment_buffer), .vessel = messages_module.textOf(recorded_scenario.fleet[0].name, &name_buffer) }));
                    shell.label(ui, .caption, shell.message(.incidents_recorded_struck, .{ .speed = metresPerSecond(incident.impact_millimetres_per_second), .gust = knots(incident.wind_deciknots) }));
                }
                self.approach(ui, shell);
                self.scrubber(ui, shell);
                self.proof(ui, shell);
                self.whatIf(ui, shell);
            }

            /// Her approach as the replay stands: the channel on the left,
            /// the last 400 m to the quay on the right.
            fn approach(self: *const Incidents, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                const recorded = self.recording.ticks[self.replay.tick];
                ui.open(.{
                    .id = approach_id,
                    .semantics = .{ .role = .image, .label = shell.message(.incidents_approach_label, .{}) },
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(approach_height) } },
                    .decoration = .{ .background = colors.get(.surface_sunken), .corner_radius = .all(6) },
                });
                const width = if (ui.rectOf(approach_id)) |rect| rect.width else 600;
                const room = width - quay_width - hull_width;
                const channel_share = 0.6 * room;
                const metres: f32 = @floatFromInt(recorded.metres_to_quay);
                const stern = @max(0, if (recorded.metres_to_quay > berthing_metres)
                    channel_share * (1 - (metres - berthing_metres) / channel_metres)
                else
                    channel_share + (room - channel_share) * (1 - metres / berthing_metres));
                const top = (approach_height - hull_height) / 2;
                const struck = self.replay.tick >= self.contactTick();
                placeBox(ui, .{ .x = width - quay_width, .y = 0, .width = quay_width, .height = approach_height }, .{ .background = colors.get(.outline) });
                placeBox(ui, .{ .x = channel_share + hull_width, .y = 4, .width = 1, .height = approach_height - 8 }, .{ .background = colors.get(.outline_muted) });
                placeBox(ui, .{ .x = stern, .y = top, .width = hull_width, .height = hull_height }, .{ .background = if (struck) colors.get(.danger) else colors.get(.accent), .corner_radius = .all(4) });
                for (0..recorded.tugs_fast) |tug| {
                    placeBox(ui, .{ .x = stern + 8 + @as(f32, @floatFromInt(tug)) * (tug_side + 6), .y = top + hull_height + 4, .width = tug_side, .height = tug_side }, .{ .background = colors.get(.warning), .corner_radius = .all(tug_side / 2) });
                }
                ui.close();
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16 } });
                defer ui.close();
                shell.label(ui, .caption, shell.message(.incidents_metres_to_quay, .{ .metres = recorded.metres_to_quay }));
                shell.label(ui, .caption, shell.message(.incidents_closing, .{ .speed = metresPerSecond(recorded.closing_millimetres_per_second) }));
                shell.label(ui, .caption, shell.message(.incidents_tugs_fast, .{ .count = recorded.tugs_fast }));
                shell.label(ui, .caption, shell.message(.incidents_gust, .{ .gust = knots(recorded.gust) }));
            }

            fn contactTick(self: *const Incidents) u32 {
                const contact = self.recording.markerOf(.contact) orelse return recording_ticks + 1;
                return contact.tick;
            }

            fn placeBox(ui: *Ui, at: zui.Rect, decoration: Ui.Decoration) void {
                ui.box(.{
                    .floating = .{ .offset = .{ at.x, at.y }, .capture = false, .clip = .target },
                    .layout = .{ .sizing = .{ .width = .fixed(@max(at.width, 0)), .height = .fixed(@max(at.height, 0)) } },
                    .decoration = decoration,
                });
            }

            /// The time, the transport and the timeline with its markers,
            /// and a button per marker that jumps to it.
            fn scrubber(self: *Incidents, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const tick = self.playheadTick();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    widgets.readout(ui, ids.@"incidents.time", .{ .widest = "88:88:88", .label = shell.message(.incidents_replay_time_label, .{}) }, "{f}", .{Moment{ .seconds = instantOf(tick) }});
                    const before = self.markerBefore(tick);
                    const after = self.markerAfter(tick);
                    if (widgets.button(ui, previous_id, shell.message(.incidents_previous, .{}), .{ .variant = .secondary, .size = .small, .disabled = before == null })) self.moveTo(before.?.tick);
                    if (widgets.button(ui, play_id, if (self.playing) shell.message(.incidents_pause, .{}) else shell.message(.incidents_play, .{}), .{ .variant = .secondary, .size = .small })) {
                        self.playing = !self.playing;
                        if (self.playing and self.playhead >= recording_seconds) self.moveTo(0);
                        ui.requestFrame();
                    }
                    if (widgets.button(ui, next_id, shell.message(.incidents_next, .{}), .{ .variant = .secondary, .size = .small, .disabled = after == null })) self.moveTo(after.?.tick);
                    var playhead = self.playhead;
                    if (views_of(widgets).timeline(ui, timeline_id, &playhead, .{ .duration = recording_seconds, .markers = self.recording.marker_seconds[0..self.recording.marker_count], .step = port.tick_seconds, .label = shell.message(.incidents_replay_label, .{}) })) {
                        self.playhead = playhead;
                        self.playing = false;
                        self.seek(self.playheadTick());
                    }
                }
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                ui.wrapChildren();
                for (self.recording.markerList(), 0..) |marker, index| {
                    var moment_buffer: [moment_bytes]u8 = undefined;
                    const label = shell.message(.incidents_marker_label, .{ .moment = momentText(marker.at, &moment_buffer), .kind = markerName(shell, marker.kind) });
                    if (widgets.button(ui, markerId(index), label, .{ .variant = .tertiary, .size = .small })) self.moveTo(marker.tick);
                }
            }

            fn markerName(shell: *const Shell, kind: MarkerKind) []const u8 {
                return switch (kind) {
                    .cleared => shell.message(.incidents_marker_cleared, .{}),
                    .tugs_fast => shell.message(.incidents_marker_tugs_fast, .{}),
                    .tug_released => shell.message(.incidents_marker_tug_released, .{}),
                    .contact => shell.message(.incidents_marker_contact, .{}),
                    .alongside => shell.message(.incidents_marker_alongside, .{}),
                };
            }

            fn markerBefore(self: *const Incidents, tick: u32) ?Marker {
                var found: ?Marker = null;
                for (self.recording.markerList()) |marker| {
                    if (marker.tick < tick) found = marker;
                }
                return found;
            }

            fn markerAfter(self: *const Incidents, tick: u32) ?Marker {
                for (self.recording.markerList()) |marker| {
                    if (marker.tick > tick) return marker;
                }
                return null;
            }

            fn proof(self: *const Incidents, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                const matches = self.replayMatches();
                ui.open(.{ .id = proof_id, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                shell.labelColored(ui, .body, if (matches) colors.get(.on_success_container) else colors.get(.on_danger_container), if (matches) shell.message(.incidents_replay_matches, .{}) else shell.message(.incidents_replay_differs, .{}));
                var checksum_bytes: [16]u8 = undefined;
                var now_bytes: [moment_bytes]u8 = undefined;
                var start_bytes: [moment_bytes]u8 = undefined;
                const checksum = std.fmt.bufPrint(&checksum_bytes, "{x:0>16}", .{self.replay.checksum()}) catch &checksum_bytes;
                shell.label(ui, .caption, shell.message(.incidents_checksum, .{ .checksum = checksum, .now = momentText(self.replay.now, &now_bytes), .start = momentText(recorded_scenario.starts_at, &start_bytes) }));
            }

            /// A copy of the run from the scrubber's instant, with the
            /// recorded commands from then on replaced by the tugs kept fast.
            fn whatIf(self: *Incidents, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const colors = shell.colors;
                const group = widgets.groupBox(ui, ids.@"incidents.what_if", shell.message(.incidents_what_if_title, .{}), .{ .description = shell.message(.incidents_what_if_description, .{}) });
                defer group.end(ui);
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(12, 4), .child_gap = 12, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    var from_bytes: [moment_bytes]u8 = undefined;
                    shell.label(ui, .body, shell.message(.incidents_what_if_from, .{ .moment = momentText(instantOf(self.playheadTick()), &from_bytes) }));
                    _ = widgets.numberStepper(ui, tugs_id, &self.tugs_kept, .{ .min = 1, .max = most_tugs_kept, .unit = shell.message(.incidents_tugs_unit, .{}), .label = shell.message(.incidents_tugs_kept_label, .{}) });
                    if (widgets.button(ui, run_id, shell.message(.incidents_run, .{}), .{ .size = .small })) {
                        self.runBranch(self.playheadTick(), self.tugs_kept);
                        ui.requestFrame();
                    }
                }
                ui.open(.{ .id = outcome_id, .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(12, 4) } });
                defer ui.close();
                const outcome = self.outcome orelse return shell.label(ui, .caption, shell.message(.incidents_no_outcome, .{}));
                var from_bytes: [moment_bytes]u8 = undefined;
                var arrived_bytes: [moment_bytes]u8 = undefined;
                const from = momentText(instantOf(outcome.from_tick), &from_bytes);
                if (outcome.alongside_at) |alongside_at| {
                    const arrived = momentText(alongside_at, &arrived_bytes);
                    const speed = metresPerSecond(outcome.impact_millimetres_per_second);
                    if (outcome.contact) {
                        shell.labelColored(ui, .body, colors.get(.on_danger_container), shell.message(.incidents_outcome_contact, .{ .from = from, .tugs = outcome.tugs_kept, .arrived = arrived, .speed = speed }));
                    } else {
                        shell.labelColored(ui, .body, colors.get(.on_success_container), shell.message(.incidents_outcome_alongside, .{ .from = from, .tugs = outcome.tugs_kept, .arrived = arrived, .speed = speed }));
                    }
                } else {
                    shell.label(ui, .body, shell.message(.incidents_outcome_unfinished, .{ .from = from, .tugs = outcome.tugs_kept, .until = momentText(instantOf(branch_most_ticks), &arrived_bytes) }));
                }
            }

            /// Runs the scenario to `from_tick` with the commands recorded
            /// before it, then on with `tugs_kept` tugs fast instead of the
            /// rest.
            pub fn runBranch(self: *Incidents, from_tick: u32, tugs_kept: u8) void {
                const from = instantOf(from_tick);
                var kept: usize = 0;
                for (recorded_scenario.script) |scripted| {
                    if (scripted.at >= from) continue;
                    self.branch_script[kept] = scripted;
                    kept += 1;
                }
                self.branch_scenario = recorded_scenario.*;
                self.branch_scenario.script = self.branch_script[0..kept];
                const model = &self.branch;
                model.init(&self.branch_scenario);
                while (model.tick < from_tick) model.step();
                var outcome: Outcome = .{ .from_tick = from_tick, .tugs_kept = tugs_kept, .checksum_at_branch = model.checksum() };
                var cursor = model.events.written;
                var cleared = false;
                stepping: while (model.tick < branch_most_ticks) {
                    const vessel = model.vesselBySerial(recorded_vessel) orelse break;
                    if (vessel.phase == .queued and !cleared) {
                        _ = model.submit(.{ .clear_to_approach = .{ .vessel = recorded_vessel, .tugs = tugs_kept } });
                        cleared = true;
                    }
                    if (vessel.tugs_fast > tugs_kept) _ = model.submit(.{ .release_tug = .{ .vessel = recorded_vessel } });
                    model.step();
                    var events = model.events.read(&cursor);
                    while (events.next()) |event| {
                        if (event.vessel != recorded_vessel) continue;
                        switch (event.kind) {
                            .allision => outcome.contact = true,
                            .alongside => {
                                outcome.alongside_at = event.at;
                                outcome.impact_millimetres_per_second = model.vesselBySerial(recorded_vessel).?.closing_speed_millimetres_per_second;
                                break :stepping;
                            },
                            else => {},
                        }
                    }
                }
                self.outcome = outcome;
            }
        };
    };
}
