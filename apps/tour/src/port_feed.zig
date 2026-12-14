const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const DemandedProducer = @import("shared.zig").DemandedProducer;
pub const port = @import("port/port.zig");

pub const capacity: port.Capacity = .{};
pub const Model = port.Port(capacity);

pub const command_ring_capacity = 32;
pub const event_stream_capacity = 256;
pub const telemetry_stream_capacity = 512;
pub const unread_frames_before_pausing = 2;
pub const source_mailbox_capacity = telemetry_stream_capacity;
/// So a stepper woken after a long sleep does not stall the frame.
pub const most_ticks_per_catch_up = 360;

const tick_nanoseconds: u64 = port.tick_seconds * std.time.ns_per_s;
const no_heartbeat = std.math.maxInt(u32);

pub const Speed = enum(u8) {
    paused,
    real_time,
    ten,
    thirty,
    one_twenty,

    pub fn multiplier(speed: Speed) u32 {
        return switch (speed) {
            .paused => 0,
            .real_time => 1,
            .ten => 10,
            .thirty => 30,
            .one_twenty => 120,
        };
    }
};

pub const FeedCounts = struct {
    events_missed: u64 = 0,
    telemetry_missed: u64 = 0,
    ticks_dropped: u64 = 0,
    commands_refused: u32 = 0,
};

pub const PortEvent = struct { run: u32, event: port.Event };
pub const PortReading = struct { run: u32, reading: port.Telemetry };

pub const SnapshotSource = zui_async.Latest(Snapshot);
pub const EventSource = zui_async.Stream(PortEvent, .{ .capacity = event_stream_capacity });
pub const TelemetrySource = zui_async.Stream(PortReading, .{ .capacity = telemetry_stream_capacity, .producers = .many });
pub const TelemetrySources = std.EnumSet(port.TelemetrySource);

pub const SourceCounts = struct {
    published: std.atomic.Value(u32) = .init(0),
    dropped: std.atomic.Value(u32) = .init(0),
};
pub const SourceCountsBySource = std.EnumArray(port.TelemetrySource, SourceCounts);

pub const TideWindow = port.TideWindow;

pub const Snapshot = struct {
    /// Changes on each restart.
    run: u32 = 0,
    scenario_index: u8 = 0,
    speed: Speed = .thirty,
    /// Seconds since midnight of the scenario's first day.
    now: u32 = 0,
    vessel_count: u16 = 0,
    vessels: [capacity.vessels]port.Vessel = undefined,
    berths: [port.berth_count]port.Berth = @splat(.{}),
    crane_berths: [port.crane_count]u8 = @splat(0),
    crane_moves: [port.crane_count]u32 = @splat(0),
    crane_shift_paused: bool = false,
    tugs_in_use: u8 = 0,
    pilots_in_use: u8 = 0,
    reefers: [port.reefer_stack_names.len]port.ReeferStack = undefined,
    yard: [port.yard_part_count]port.YardPart = @splat(.{}),
    grid: port.Grid = .{},
    rules: port.Rules = .{},
    conditions: port.Conditions = .{},
    weather: port.Weather = .{},
    tide_millimetres: i32 = 0,
    tide_rising: bool = false,
    incident_count: u16 = 0,
    refused_vessels: u32 = 0,
    feed: FeedCounts = .{},

    pub fn scenario(snapshot: *const Snapshot) *const port.Scenario {
        return port.scenarios.all[snapshot.scenario_index];
    }

    pub fn vesselList(snapshot: *const Snapshot) []const port.Vessel {
        return snapshot.vessels[0..snapshot.vessel_count];
    }

    pub fn vesselBySerial(snapshot: *const Snapshot, serial: u32) ?*const port.Vessel {
        for (snapshot.vesselList()) |*vessel| {
            if (vessel.serial == serial) return vessel;
        }
        return null;
    }

    pub fn timeOfDay(snapshot: *const Snapshot) u32 {
        return snapshot.now % port.seconds_per_day;
    }

    pub fn gateOpen(snapshot: *const Snapshot) bool {
        return snapshot.rules.gateOpenAt(snapshot.timeOfDay());
    }

    pub fn gridPercent(snapshot: *const Snapshot) u32 {
        return snapshot.grid.load_kilowatts * 100 / @max(1, snapshot.rules.grid_soft_cap_kilowatts);
    }

    pub fn hasWater(snapshot: *const Snapshot, draft_decimetres: u16, seconds: u32) bool {
        return port.channelHasWater(snapshot.scenario().tide, snapshot.rules, draft_decimetres, seconds);
    }

    pub fn nextTideWindow(snapshot: *const Snapshot, draft_decimetres: u16, from: u32) ?TideWindow {
        return port.nextTideWindowFrom(snapshot.scenario().tide, snapshot.rules, draft_decimetres, from);
    }

    pub fn nextHighWater(snapshot: *const Snapshot) u32 {
        return snapshot.scenario().tide.nextHighWater(snapshot.now);
    }

    pub fn forecastWindAt(snapshot: *const Snapshot, seconds: u32) u16 {
        const forecast = snapshot.scenario();
        var wind: u32 = forecast.base_wind_deciknots;
        for (forecast.fronts) |front| wind += snapshot.conditions.scaledByWeather(@as(u32, front.peak_wind_deciknots) * front.strengthPermilleAt(seconds) / 1000);
        return @intCast(@min(wind, std.math.maxInt(u16)));
    }

    pub fn minimumTugsAt(snapshot: *const Snapshot, length_metres: u16, seconds: u32) u8 {
        return snapshot.rules.minimumTugs(length_metres, snapshot.forecastWindAt(seconds));
    }

    pub fn minimumTugsNow(snapshot: *const Snapshot, length_metres: u16) u8 {
        return snapshot.rules.minimumTugs(length_metres, snapshot.weather.wind_deciknots);
    }
};

/// One producer (UI thread), one consumer (stepper).
pub const CommandRing = struct {
    commands: [command_ring_capacity]port.Command = undefined,
    written: std.atomic.Value(u32) = .init(0),
    taken: std.atomic.Value(u32) = .init(0),
    refused: std.atomic.Value(u32) = .init(0),

    comptime {
        std.debug.assert(std.math.isPowerOfTwo(command_ring_capacity));
    }

    /// The UI thread.
    pub fn push(ring: *CommandRing, command: port.Command) bool {
        const written = ring.written.load(.monotonic);
        if (written -% ring.taken.load(.acquire) == command_ring_capacity) {
            _ = ring.refused.fetchAdd(1, .monotonic);
            return false;
        }
        ring.commands[written % command_ring_capacity] = command;
        ring.written.store(written +% 1, .release);
        return true;
    }

    /// The stepper.
    pub fn pop(ring: *CommandRing) ?port.Command {
        const taken = ring.taken.load(.monotonic);
        if (taken == ring.written.load(.acquire)) return null;
        const command = ring.commands[taken % command_ring_capacity];
        ring.taken.store(taken +% 1, .release);
        return command;
    }
};

/// ```zig
/// const snapshot = shell.port.snapshot;
/// for (shell.port.events) |event| if (event.kind == .request_filed) self.flash(event.vessel);
/// if (accepted) _ = shell.port.submit(.{ .accept = .{ .vessel = serial } });
/// ```
pub const PortView = struct {
    snapshot: *const Snapshot,
    events: []const port.Event,
    telemetry_paused: bool,
    source_counts: *const SourceCountsBySource,
    commands: *CommandRing,
    motion_followed: *bool,
    sources_read: *TelemetrySources,
    nudge: *std.Io.Event,
    io: std.Io,

    pub fn submit(view: PortView, command: port.Command) bool {
        if (!view.commands.push(command)) return false;
        view.nudge.set(view.io);
        return true;
    }

    /// Asks for a frame at every tick while this frame's page shows vessels
    /// moving.
    pub fn followMotion(view: PortView) void {
        view.motion_followed.* = true;
    }

    pub fn readings(view: PortView, ui: anytype) Readings {
        return view.readingsOf(ui, .initFull());
    }

    /// Sources no page reads stop publishing.
    ///
    /// ```zig
    /// var readings = shell.port.readingsOf(ui, .initOne(.weather));
    /// while (readings.next()) |reading| self.wind = reading.value;
    /// ```
    pub fn readingsOf(view: PortView, ui: anytype, sources: TelemetrySources) Readings {
        view.sources_read.setUnion(sources);
        return .{ .items = ui.source(.port_telemetry).items(), .run = view.snapshot.run, .sources = sources };
    }

    pub const Readings = struct {
        items: TelemetrySource.Iterator,
        run: u32,
        sources: TelemetrySources,

        pub fn next(left: *Readings) ?port.Telemetry {
            while (left.items.next()) |tagged| {
                if (tagged.run == left.run and left.sources.contains(tagged.reading.source)) return tagged.reading;
            }
            return null;
        }
    };
};

/// The stepper alone writes the mailbox; the task alone reads it.
const SourceProducer = struct {
    task: DemandedProducer = .{},
    route: std.atomic.Value(Route) = .init(.unread),
    mailbox: [source_mailbox_capacity]Posted = undefined,
    /// Counts the times the pages stopped reading the source; the UI thread alone writes it.
    stops: std.atomic.Value(u32) = .init(0),
    posted: std.atomic.Value(u32) = .init(0),
    taken: std.atomic.Value(u32) = .init(0),
    arrived: std.Io.Event = .unset,

    const Posted = struct { stops_when_routed: u32, tagged: PortReading };

    const Route = enum(u8) {
        unread,
        to_task,
        /// No task could start, so the stepper publishes them itself.
        to_stream,
    };

    comptime {
        std.debug.assert(std.math.isPowerOfTwo(source_mailbox_capacity));
    }

    /// The stepper.
    fn post(producer: *SourceProducer, tagged: PortReading, stops_when_routed: u32) bool {
        const posted = producer.posted.load(.monotonic);
        if (posted -% producer.taken.load(.acquire) == source_mailbox_capacity) return false;
        producer.mailbox[posted % source_mailbox_capacity] = .{ .stops_when_routed = stops_when_routed, .tagged = tagged };
        producer.posted.store(posted +% 1, .release);
        return true;
    }

    /// The source's task. Skips what was posted before the last stop.
    fn take(producer: *SourceProducer) ?PortReading {
        while (true) {
            const taken = producer.taken.load(.monotonic);
            if (taken == producer.posted.load(.acquire)) return null;
            const posted = producer.mailbox[taken % source_mailbox_capacity];
            producer.taken.store(taken +% 1, .release);
            if (posted.stops_when_routed == producer.stops.load(.acquire)) return posted.tagged;
        }
    }
};

pub const Outlets = struct {
    snapshot: *SnapshotSource,
    events: *EventSource,
    telemetry: *TelemetrySource,
};

pub const Stepper = enum { producer, frames };

/// ```zig
/// feed.init(io, .{ .snapshot = &sources.port_snapshot, .events = &sources.port_events, .telemetry = &sources.port_telemetry }, 0);
/// // after each frame, on the UI thread:
/// feed.followTelemetryDemand(waker, ui.framesSinceRead(.port_telemetry));
/// feed.keepStepping(waker, ui.now());
/// // on another scenario:
/// feed.restart(3);
/// waker.wake();
/// ```
pub const PortFeed = struct {
    io: std.Io,
    outlets: Outlets,
    model: Model = undefined,
    scenario_index: u8 = 0,
    run: u32 = 0,
    speed: std.atomic.Value(Speed) = .init(.thirty),
    /// The UI thread.
    conditions: port.Conditions = .{},
    commands: CommandRing = .{},
    /// Written by the UI thread, read by the stepper.
    motion_followed: std.atomic.Value(bool) = .init(false),
    source_producers: std.EnumArray(port.TelemetrySource, SourceProducer) = .initFill(.{}),
    source_counts: SourceCountsBySource = .initFill(.{}),
    /// The UI thread.
    sources_read_this_frame: TelemetrySources = .initEmpty(),
    sources_demanded: TelemetrySources = .initEmpty(),
    /// Wakes the stepper for a command or a new speed.
    nudge: std.Io.Event = .unset,
    /// Past each whole second of the awake clock, or `no_heartbeat`.
    heartbeat_phase_nanoseconds: std.atomic.Value(u32) = .init(no_heartbeat),

    owed_simulated_nanoseconds: u64 = 0,
    event_cursor: u64 = 0,
    telemetry_cursor: u64 = 0,
    shown: Shown = .{},
    counts: FeedCounts = .{},
    building: Snapshot = .{},

    stepper: Stepper = .producer,
    producer: DemandedProducer = .{},
    tasks: std.Io.Group = .init,
    frames_stepped_at: ?zui.Instant = null,
    stand_in: Snapshot = .{},
    frame_events: [event_stream_capacity]port.Event = undefined,
    frame_event_count: usize = 0,
    motion_followed_this_frame: bool = false,

    const Shown = struct {
        run: u32 = 0,
        minute: u32 = 0,
        vessel_count: u16 = 0,
        wind_knots: u16 = 0,
        incident_count: u16 = 0,
        speed: Speed = .thirty,

        fn of(snapshot: *const Snapshot) Shown {
            return .{
                .run = snapshot.run,
                .minute = snapshot.now / 60,
                .vessel_count = snapshot.vessel_count,
                .wind_knots = snapshot.weather.wind_deciknots / 10,
                .incident_count = snapshot.incident_count,
                .speed = snapshot.speed,
            };
        }
    };

    /// Must not move after `init`: views point into it.
    pub fn init(feed: *PortFeed, io: std.Io, outlets: Outlets, scenario_index: u8) void {
        feed.* = .{ .io = io, .outlets = outlets };
        feed.load(scenario_index);
    }

    /// Stops the producer, so the sources outlive it.
    pub fn deinit(feed: *PortFeed) void {
        feed.stopProducer();
    }

    /// The UI thread. The caller wakes the frame.
    pub fn restart(feed: *PortFeed, scenario_index: u8) void {
        feed.stopProducer();
        feed.load(scenario_index);
    }

    /// The UI thread.
    pub fn setConditions(feed: *PortFeed, conditions: port.Conditions) bool {
        if (!feed.commands.push(.{ .set_conditions = conditions })) return false;
        feed.conditions = conditions;
        feed.nudge.set(feed.io);
        return true;
    }

    /// The UI thread.
    pub fn setSpeed(feed: *PortFeed, speed: Speed) void {
        feed.speed.store(speed, .monotonic);
        feed.nudge.set(feed.io);
    }

    /// The UI thread, after each frame.
    pub fn keepStepping(feed: *PortFeed, waker: zui.Waker, now: zui.Instant) void {
        feed.motion_followed.store(feed.motion_followed_this_frame, .monotonic);
        feed.motion_followed_this_frame = false;
        switch (feed.stepper) {
            .producer => if (feed.producer.demand()) {
                feed.tasks.concurrent(feed.io, produce, .{ feed, waker }) catch {
                    feed.producer.release();
                    _ = feed.producer.keepGoing();
                    feed.stepper = .frames;
                    feed.stepFromFrame(waker, now);
                };
            },
            .frames => feed.stepFromFrame(waker, now),
        }
    }

    /// For runs that must repeat exactly; call before the first frame.
    pub fn stepOnFrames(feed: *PortFeed) void {
        feed.stepper = .frames;
    }

    /// The UI thread, after each frame.
    pub fn followTelemetryDemand(feed: *PortFeed, waker: zui.Waker, telemetry_frames_unread: u64) void {
        if (telemetry_frames_unread == 0) {
            feed.sources_demanded = feed.sources_read_this_frame;
        } else if (telemetry_frames_unread > unread_frames_before_pausing) {
            feed.sources_demanded = .initEmpty();
        }
        feed.sources_read_this_frame = .initEmpty();
        for (std.enums.values(port.TelemetrySource)) |source| {
            const producer = feed.source_producers.getPtr(source);
            if (!feed.sources_demanded.contains(source)) {
                if (producer.route.swap(.unread, .acq_rel) == .to_task) {
                    _ = producer.stops.fetchAdd(1, .release);
                    producer.task.release();
                    producer.arrived.set(feed.io);
                }
                continue;
            }
            if (producer.route.load(.monotonic) == .to_stream) continue;
            if (feed.stepper == .frames) {
                producer.route.store(.to_stream, .release);
                continue;
            }
            if (producer.task.demand()) {
                feed.tasks.concurrent(feed.io, produceSource, .{ feed, source, waker }) catch {
                    producer.task.release();
                    _ = producer.task.keepGoing();
                    producer.route.store(.to_stream, .release);
                    continue;
                };
            }
            producer.route.store(.to_task, .release);
        }
    }

    pub fn telemetryDemanded(feed: *const PortFeed) bool {
        return feed.sources_demanded.count() != 0;
    }

    /// The UI thread: the frame wakes each whole second from `origin`, or never
    /// for null.
    pub fn followHeartbeat(feed: *PortFeed, origin: ?zui.Instant) void {
        const phase: u32 = if (origin) |instant| @intCast(instant.nanoseconds % std.time.ns_per_s) else no_heartbeat;
        feed.heartbeat_phase_nanoseconds.store(phase, .monotonic);
    }

    fn heartbeatAtOrAfter(feed: *const PortFeed, nanoseconds: u64) u64 {
        const phase = feed.heartbeat_phase_nanoseconds.load(.monotonic);
        if (phase == no_heartbeat) return nanoseconds;
        const into_second = nanoseconds % std.time.ns_per_s;
        const until_heartbeat = (phase + std.time.ns_per_s - into_second) % std.time.ns_per_s;
        return nanoseconds + until_heartbeat;
    }

    pub fn nextChangeAt(feed: *const PortFeed, now: zui.Instant) ?zui.Instant {
        if (feed.stepper != .frames) return null;
        const multiplier = feed.speed.load(.monotonic).multiplier();
        if (multiplier == 0) return null;
        const into_minute: u64 = feed.model.now % 60;
        const simulated_left = (60 - into_minute) * std.time.ns_per_s -| feed.owed_simulated_nanoseconds;
        const anchor = feed.frames_stepped_at orelse now;
        return .fromNanoseconds(feed.heartbeatAtOrAfter(anchor.nanoseconds + (std.math.divCeil(u64, @max(1, simulated_left), multiplier) catch unreachable)));
    }

    /// The UI thread, while declaring; `event_items` iterates
    /// `*const PortEvent`.
    pub fn view(feed: *PortFeed, snapshot_view: SnapshotSource.View, event_items: anytype, telemetry_frames_unread: u64) PortView {
        const snapshot = snapshot_view.getPtr() orelse &feed.stand_in;
        var items = event_items;
        feed.frame_event_count = 0;
        while (items.next()) |tagged| {
            if (tagged.run != snapshot.run) continue;
            feed.frame_events[feed.frame_event_count] = tagged.event;
            feed.frame_event_count += 1;
        }
        return feed.viewOf(snapshot, telemetry_frames_unread);
    }

    pub fn viewOf(feed: *PortFeed, snapshot: *const Snapshot, telemetry_frames_unread: u64) PortView {
        return .{
            .snapshot = snapshot,
            .events = feed.frame_events[0..feed.frame_event_count],
            .telemetry_paused = telemetry_frames_unread > unread_frames_before_pausing,
            .source_counts = &feed.source_counts,
            .commands = &feed.commands,
            .motion_followed = &feed.motion_followed_this_frame,
            .sources_read = &feed.sources_read_this_frame,
            .nudge = &feed.nudge,
            .io = feed.io,
        };
    }

    /// The stepper.
    pub fn advanceBy(feed: *PortFeed, elapsed_nanoseconds: u64) bool {
        while (feed.commands.pop()) |command| _ = feed.model.submit(command);
        feed.owed_simulated_nanoseconds += elapsed_nanoseconds * feed.speed.load(.monotonic).multiplier();
        const owed_ticks = feed.owed_simulated_nanoseconds / tick_nanoseconds;
        feed.owed_simulated_nanoseconds -= owed_ticks * tick_nanoseconds;
        feed.counts.ticks_dropped += owed_ticks -| most_ticks_per_catch_up;
        const ticks: u32 = @intCast(@min(owed_ticks, most_ticks_per_catch_up));
        for (0..ticks) |_| feed.model.step();
        return feed.publish(ticks != 0);
    }

    pub fn nanosecondsUntilNextStep(feed: *const PortFeed, now: u64) ?u64 {
        const multiplier = feed.speed.load(.monotonic).multiplier();
        if (multiplier == 0) return null;
        const every_tick = feed.motion_followed.load(.monotonic) or feed.model.pending_count != 0;
        const seconds_left: u64 = if (every_tick) port.tick_seconds else 60 - feed.model.now % 60;
        const simulated_left = seconds_left * std.time.ns_per_s - feed.owed_simulated_nanoseconds;
        const until_step = std.math.divCeil(u64, simulated_left, multiplier) catch unreachable;
        if (every_tick) return until_step;
        return feed.heartbeatAtOrAfter(now + until_step) - now;
    }

    fn produce(feed: *PortFeed, waker: zui.Waker) std.Io.Cancelable!void {
        const io = feed.io;
        var stepped_at = std.Io.Timestamp.now(io, .awake).toNanoseconds();
        while (feed.producer.keepGoing()) {
            const now = std.Io.Timestamp.now(io, .awake).toNanoseconds();
            if (feed.advanceBy(@intCast(@max(0, now - stepped_at)))) waker.wake();
            stepped_at = now;
            const timeout: std.Io.Timeout = if (feed.nanosecondsUntilNextStep(@intCast(@max(0, now)))) |nanoseconds| .{ .duration = .{ .raw = .fromNanoseconds(nanoseconds), .clock = .awake } } else .none;
            feed.nudge.waitTimeout(io, timeout) catch |err| switch (err) {
                error.Timeout => {},
                error.Canceled => |canceled| return canceled,
            };
            feed.nudge.reset();
        }
    }

    fn stepFromFrame(feed: *PortFeed, waker: zui.Waker, now: zui.Instant) void {
        const stepped_at = feed.frames_stepped_at orelse now;
        feed.frames_stepped_at = now;
        if (feed.advanceBy(now.nanoseconds -| stepped_at.nanoseconds)) waker.wake();
    }

    fn stopProducer(feed: *PortFeed) void {
        feed.tasks.cancel(feed.io);
        feed.producer.release();
        _ = feed.producer.keepGoing();
        feed.nudge.reset();
        for (&feed.source_producers.values) |*producer| producer.* = .{};
    }

    fn load(feed: *PortFeed, scenario_index: u8) void {
        feed.scenario_index = scenario_index;
        feed.run +%= 1;
        feed.model.initWith(port.scenarios.all[scenario_index], feed.conditions);
        feed.owed_simulated_nanoseconds = 0;
        feed.event_cursor = 0;
        feed.telemetry_cursor = 0;
        feed.counts = .{};
        feed.source_counts = .initFill(.{});
        feed.frames_stepped_at = null;
        while (feed.commands.pop()) |_| {}
        _ = feed.commands.refused.swap(0, .monotonic);
        _ = feed.publish(true);
        feed.stand_in = feed.building;
    }

    fn publish(feed: *PortFeed, stepped: bool) bool {
        var wake = feed.publishEvents();
        if (feed.publishTelemetry()) wake = true;
        if (!stepped and feed.speed.load(.monotonic) == feed.shown.speed) return wake;
        feed.buildSnapshot(&feed.building);
        _ = feed.outlets.snapshot.publish(feed.building);
        const shown: Shown = .of(&feed.building);
        if (!std.meta.eql(shown, feed.shown) or feed.motion_followed.load(.monotonic)) wake = true;
        feed.shown = shown;
        return wake;
    }

    /// A refused event stays for next time.
    fn publishEvents(feed: *PortFeed) bool {
        var events = feed.model.events.read(&feed.event_cursor);
        feed.counts.events_missed += events.missed;
        var wake = false;
        while (events.next()) |event| {
            _ = feed.outlets.events.publish(.{ .run = feed.run, .event = event }) catch {
                feed.event_cursor -= 1;
                break;
            };
            if (wakesTheFrame(event.kind)) wake = true;
        }
        return wake;
    }

    fn wakesTheFrame(kind: port.EventKind) bool {
        return switch (kind) {
            .eta_changed, .pilot_aboard, .tugs_fast, .waiting_for_water, .reefers_deferred, .reefers_restored, .cranes_throttled, .cranes_restored => false,
            else => true,
        };
    }

    fn publishTelemetry(feed: *PortFeed) bool {
        var readings = feed.model.telemetry.read(&feed.telemetry_cursor);
        feed.counts.telemetry_missed += readings.missed;
        var wake = false;
        var posted: TelemetrySources = .initEmpty();
        while (readings.next()) |reading| {
            const tagged: PortReading = .{ .run = feed.run, .reading = reading };
            const producer = feed.source_producers.getPtr(reading.source);
            const stops_before_routing = producer.stops.load(.acquire);
            switch (producer.route.load(.acquire)) {
                .unread => {},
                .to_task => if (producer.post(tagged, stops_before_routing)) {
                    posted.insert(reading.source);
                } else {
                    _ = feed.source_counts.getPtr(reading.source).dropped.fetchAdd(1, .monotonic);
                },
                .to_stream => if (feed.publishReading(tagged)) |published| {
                    if (published == .needed) wake = true;
                },
            }
        }
        var to_wake = posted.iterator();
        while (to_wake.next()) |source| feed.source_producers.getPtr(source).arrived.set(feed.io);
        return wake;
    }

    /// Drops a refused reading: published late, it would show a state already
    /// gone.
    fn publishReading(feed: *PortFeed, tagged: PortReading) ?zui.Wake {
        const counts = feed.source_counts.getPtr(tagged.reading.source);
        const wake = feed.outlets.telemetry.publish(tagged) catch {
            _ = counts.dropped.fetchAdd(1, .monotonic);
            return null;
        };
        _ = counts.published.fetchAdd(1, .monotonic);
        return wake;
    }

    fn produceSource(feed: *PortFeed, source: port.TelemetrySource, waker: zui.Waker) std.Io.Cancelable!void {
        const producer = feed.source_producers.getPtr(source);
        while (producer.task.keepGoing()) {
            while (producer.take()) |tagged| {
                if (feed.publishReading(tagged)) |wake| waker.wakeIf(wake);
            }
            try producer.arrived.wait(feed.io);
            producer.arrived.reset();
        }
    }

    fn buildSnapshot(feed: *const PortFeed, snapshot: *Snapshot) void {
        const model = &feed.model;
        snapshot.run = feed.run;
        snapshot.scenario_index = feed.scenario_index;
        snapshot.speed = feed.speed.load(.monotonic);
        snapshot.now = model.now;
        snapshot.vessel_count = 0;
        for (&model.vessels, model.vessel_in_use) |*vessel, in_use| {
            if (!in_use) continue;
            snapshot.vessels[snapshot.vessel_count] = vessel.*;
            snapshot.vessel_count += 1;
        }
        snapshot.berths = model.berths;
        snapshot.crane_berths = model.crane_berths;
        snapshot.crane_moves = model.crane_moves;
        snapshot.crane_shift_paused = model.crane_shift_paused;
        snapshot.tugs_in_use = model.tugs_in_use;
        snapshot.pilots_in_use = model.pilots_in_use;
        snapshot.reefers = model.reefers;
        snapshot.yard = model.yard;
        snapshot.grid = model.grid;
        snapshot.rules = model.rules;
        snapshot.conditions = model.conditions;
        snapshot.weather = model.weather;
        snapshot.tide_millimetres = model.tideMillimetres();
        snapshot.tide_rising = model.scenario.tide.isRising(model.now);
        snapshot.incident_count = model.incident_count;
        snapshot.refused_vessels = model.refused_vessels;
        snapshot.feed = feed.counts;
        snapshot.feed.commands_refused = feed.commands.refused.load(.monotonic) + model.refused_commands;
    }
};
