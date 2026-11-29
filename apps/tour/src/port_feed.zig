const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const DemandedProducer = @import("shared.zig").DemandedProducer;
pub const port = @import("port/port.zig");

/// How much of the port the tour simulates, fixed when it is built.
pub const capacity: port.Capacity = .{};
pub const Model = port.Port(capacity);

pub const command_ring_capacity = 32;
pub const event_stream_capacity = 256;
pub const telemetry_stream_capacity = 512;
/// A frame that has not read the telemetry for this many frames lets the
/// feed stop publishing it.
pub const unread_frames_before_pausing = 2;
/// The readings the stepper holds for one feed source's producer that it
/// has not yet published.
pub const source_mailbox_capacity = telemetry_stream_capacity;
/// The most ticks one catch-up steps; time owed beyond them is dropped and
/// counted, so a stepper woken after a long sleep does not stall the frame.
pub const most_ticks_per_catch_up = 360;

const tick_nanoseconds: u64 = port.tick_seconds * std.time.ns_per_s;
const no_heartbeat = std.math.maxInt(u32);

/// How fast simulated time runs against the tour's clock.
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

    /// As the training banner says it: "simulated at 30×".
    pub fn describe(speed: Speed) []const u8 {
        return switch (speed) {
            .paused => "simulation paused",
            .real_time => "simulated in real time",
            .ten => "simulated at 10×",
            .thirty => "simulated at 30×",
            .one_twenty => "simulated at 120×",
        };
    }
};

/// What the feed counts that it could not keep.
pub const FeedCounts = struct {
    /// Model events overwritten in its ring before the feed published them.
    events_missed: u64 = 0,
    telemetry_missed: u64 = 0,
    /// Ticks owed past `most_ticks_per_catch_up`, which were not stepped.
    ticks_dropped: u64 = 0,
    /// Commands the tour's ring or the model's queue refused.
    commands_refused: u32 = 0,
};

/// A model event, with the run of the model that made it.
pub const PortEvent = struct { run: u32, event: port.Event };
/// A model reading, with the run of the model that made it.
pub const PortReading = struct { run: u32, reading: port.Telemetry };

pub const SnapshotSource = zui_async.Latest(Snapshot);
pub const EventSource = zui_async.Stream(PortEvent, .{ .capacity = event_stream_capacity });
/// Each feed source's producer publishes into it alongside the others.
pub const TelemetrySource = zui_async.Stream(PortReading, .{ .capacity = telemetry_stream_capacity, .producers = .many });
pub const TelemetrySources = std.EnumSet(port.TelemetrySource);

/// What one feed source's producer published into the telemetry stream,
/// and dropped because the stream or its mailbox was full, since the run
/// began. Its producer counts; any thread reads.
pub const SourceCounts = struct {
    published: std.atomic.Value(u32) = .init(0),
    dropped: std.atomic.Value(u32) = .init(0),
};
pub const SourceCountsBySource = std.EnumArray(port.TelemetrySource, SourceCounts);

pub const TideWindow = port.TideWindow;

/// Everything a page shows of the port at one instant, copied out of the
/// model as plain data. `run` changes each time the model restarts.
pub const Snapshot = struct {
    run: u32 = 0,
    /// Into `port.scenarios.all`.
    scenario_index: u8 = 0,
    speed: Speed = .thirty,
    /// Seconds since midnight of the scenario's first day, in port time.
    now: u32 = 0,
    vessel_count: u16 = 0,
    /// The first `vessel_count` are the vessels in the port's care.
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

    /// The port clock: seconds since midnight.
    pub fn timeOfDay(snapshot: *const Snapshot) u32 {
        return snapshot.now % port.seconds_per_day;
    }

    /// Whether trucks leave by the gate now, under this snapshot's rules.
    pub fn gateOpen(snapshot: *const Snapshot) bool {
        return snapshot.rules.gateOpenAt(snapshot.timeOfDay());
    }

    /// The grid's load as a share of its soft cap, in percent.
    pub fn gridPercent(snapshot: *const Snapshot) u32 {
        return snapshot.grid.load_kilowatts * 100 / @max(1, snapshot.rules.grid_soft_cap_kilowatts);
    }

    /// Whether a vessel of `draft_decimetres` has water in the channel at
    /// `seconds`, under the rules of this snapshot.
    pub fn hasWater(snapshot: *const Snapshot, draft_decimetres: u16, seconds: u32) bool {
        const depth: i64 = @as(i64, port.channel_depth_decimetres) * 100 + snapshot.scenario().tide.heightAt(seconds);
        return depth >= @as(i64, snapshot.rules.requiredDepthDecimetres(draft_decimetres)) * 100;
    }

    /// The next span of at least half an hour from `from` in which a vessel
    /// of `draft_decimetres` has water, looking two days ahead.
    pub fn nextTideWindow(snapshot: *const Snapshot, draft_decimetres: u16, from: u32) ?TideWindow {
        const step_seconds = 600;
        var at = from;
        var opens: ?u32 = null;
        while (at < from + 2 * port.seconds_per_day) : (at += step_seconds) {
            const water = snapshot.hasWater(draft_decimetres, at);
            if (water and opens == null) opens = at;
            if (!water) {
                if (opens) |window_opens| {
                    if (at - window_opens >= 1800) return .{ .opens = window_opens, .closes = at };
                    opens = null;
                }
            }
        }
        return if (opens) |window_opens| .{ .opens = window_opens, .closes = at } else null;
    }

    pub fn nextHighWater(snapshot: *const Snapshot) u32 {
        return snapshot.scenario().tide.nextHighWater(snapshot.now);
    }

    /// The scenario's wind at `seconds` without gusts, in tenths of a knot:
    /// what the forecast says it will be.
    pub fn forecastWindAt(snapshot: *const Snapshot, seconds: u32) u16 {
        const forecast = snapshot.scenario();
        var wind: u32 = forecast.base_wind;
        for (forecast.fronts) |front| wind += snapshot.conditions.scaledByWeather(@as(u32, front.peak_wind) * front.strengthAt(seconds) / 1000);
        return @intCast(@min(wind, std.math.maxInt(u16)));
    }

    /// The tugs the rules ask of a vessel of `length_metres` in the wind
    /// forecast for `seconds`.
    pub fn minimumTugsAt(snapshot: *const Snapshot, length_metres: u16, seconds: u32) u8 {
        return snapshot.rules.minimumTugs(length_metres, snapshot.forecastWindAt(seconds));
    }

    /// The tugs the rules ask of a vessel of `length_metres` in the wind now.
    pub fn minimumTugsNow(snapshot: *const Snapshot, length_metres: u16) u8 {
        return snapshot.rules.minimumTugs(length_metres, snapshot.weather.wind);
    }
};

/// Commands from the UI thread to the model's stepper: one producer, one
/// consumer. A full ring refuses the command and counts it.
pub const CommandRing = struct {
    commands: [command_ring_capacity]port.Command = undefined,
    written: std.atomic.Value(u32) = .init(0),
    taken: std.atomic.Value(u32) = .init(0),
    refused: std.atomic.Value(u32) = .init(0),

    comptime {
        std.debug.assert(std.math.isPowerOfTwo(command_ring_capacity));
    }

    /// The UI thread. False when the ring is full.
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

/// What a page sees of the port in a frame: the snapshot, the events since
/// the frame before, and the way to send the model a command. Pages never
/// touch the model itself.
///
/// ```zig
/// const snapshot = shell.port.snapshot;
/// for (shell.port.events) |event| if (event.kind == .request_filed) self.flash(event.vessel);
/// if (accepted) _ = shell.port.submit(.{ .accept = .{ .vessel = serial } });
/// ```
pub const PortView = struct {
    snapshot: *const Snapshot,
    /// This run's events that arrived since the frame before, oldest first.
    events: []const port.Event,
    /// No frame reads the telemetry, so the feed stopped publishing it.
    telemetry_paused: bool,
    /// What each feed source's producer published and dropped this run.
    source_counts: *const SourceCountsBySource,
    commands: *CommandRing,
    motion_followed: *bool,
    sources_read: *TelemetrySources,
    nudge: *std.Io.Event,
    io: std.Io,

    /// Sends the model a command for its next tick; false, counted, when
    /// the tour's ring is full.
    pub fn submit(view: PortView, command: port.Command) bool {
        if (!view.commands.push(command)) return false;
        view.nudge.set(view.io);
        return true;
    }

    /// Asks for a frame at every tick while this frame's page shows vessels
    /// moving; otherwise the feed wakes the frame only when the shown
    /// minute, a count, the wind, the speed or a phase changes, or a
    /// command is answered.
    pub fn followMotion(view: PortView) void {
        view.motion_followed.* = true;
    }

    /// This run's readings in this frame, read through `ui`, so the feed
    /// keeps every source's producer publishing them.
    ///
    /// ```zig
    /// var readings = shell.port.readings(ui);
    /// while (readings.next()) |reading| if (reading.source == .ais) self.plot(reading);
    /// ```
    pub fn readings(view: PortView, ui: anytype) Readings {
        return view.readingsOf(ui, .initFull());
    }

    /// This run's readings from `sources` in this frame, read through
    /// `ui`. The producers of the sources no page reads stop publishing.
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

/// A feed source's producer: a task that publishes the source's readings
/// into the telemetry stream while a page reads them, beside the other
/// sources' tasks. The stepper posts the readings to its mailbox, which it
/// alone writes and the task alone reads.
const SourceProducer = struct {
    task: DemandedProducer = .{},
    route: std.atomic.Value(Route) = .init(.unread),
    mailbox: [source_mailbox_capacity]PortReading = undefined,
    posted: std.atomic.Value(u32) = .init(0),
    taken: std.atomic.Value(u32) = .init(0),
    arrived: std.Io.Event = .unset,

    /// Where the stepper hands the source's readings.
    const Route = enum(u8) {
        /// No page reads them, so they are skipped.
        unread,
        to_task,
        /// No task could start, so the stepper publishes them itself.
        to_stream,
    };

    comptime {
        std.debug.assert(std.math.isPowerOfTwo(source_mailbox_capacity));
    }

    /// The stepper. False when the mailbox is full.
    fn post(producer: *SourceProducer, reading: PortReading) bool {
        const posted = producer.posted.load(.monotonic);
        if (posted -% producer.taken.load(.acquire) == source_mailbox_capacity) return false;
        producer.mailbox[posted % source_mailbox_capacity] = reading;
        producer.posted.store(posted +% 1, .release);
        return true;
    }

    /// The source's task.
    fn take(producer: *SourceProducer) ?PortReading {
        const taken = producer.taken.load(.monotonic);
        if (taken == producer.posted.load(.acquire)) return null;
        const reading = producer.mailbox[taken % source_mailbox_capacity];
        producer.taken.store(taken +% 1, .release);
        return reading;
    }
};

/// The sources the feed publishes into, which the tour's `Sources` hold.
pub const Outlets = struct {
    snapshot: *SnapshotSource,
    events: *EventSource,
    telemetry: *TelemetrySource,
};

/// What steps the model: a producer task on the app's `Io`, or, where the
/// `Io` has no concurrency, the frames, from each frame's instant.
pub const Stepper = enum { producer, frames };

/// The port model running for the tour. It owns the model, steps it by the
/// time its `Io` reads at `speed`, takes commands through a ring, and
/// publishes a snapshot and the model's events, waking the frame only when
/// something shown changed. Each feed source's readings go out through a
/// producer of their own, while a page reads them. Every byte is reserved
/// here.
///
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
    /// What the training environment runs its scenarios under, kept for
    /// each restart. The UI thread.
    conditions: port.Conditions = .{},
    commands: CommandRing = .{},
    /// Set by the UI thread after each frame, for the stepper.
    motion_followed: std.atomic.Value(bool) = .init(false),
    source_producers: std.EnumArray(port.TelemetrySource, SourceProducer) = .initFill(.{}),
    source_counts: SourceCountsBySource = .initFill(.{}),
    /// The sources this frame's pages read, and those the frames read
    /// last, whose producers publish. The UI thread.
    sources_read_this_frame: TelemetrySources = .initEmpty(),
    sources_demanded: TelemetrySources = .initEmpty(),
    /// Set when a command or a new speed should not wait for the minute.
    nudge: std.Io.Event = .unset,
    /// The nanoseconds past each whole second of the `Io`'s awake clock
    /// at which the frame's heartbeat wakes it, or `no_heartbeat`.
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
    /// Shown while no snapshot has reached a frame.
    stand_in: Snapshot = .{},
    frame_events: [event_stream_capacity]port.Event = undefined,
    frame_event_count: usize = 0,
    motion_followed_this_frame: bool = false,

    /// What the frame shows that a tick can change and that is worth a
    /// frame of its own; the rest, such as the grid's load, shows at the
    /// next of these.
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
                .wind_knots = snapshot.weather.wind / 10,
                .incident_count = snapshot.incident_count,
                .speed = snapshot.speed,
            };
        }
    };

    /// Starts `port.scenarios.all[scenario_index]` and publishes its first
    /// snapshot. The feed stays where it is from here on.
    pub fn init(feed: *PortFeed, io: std.Io, outlets: Outlets, scenario_index: u8) void {
        feed.* = .{ .io = io, .outlets = outlets };
        feed.load(scenario_index);
    }

    /// Stops the producer, so the sources outlive it.
    pub fn deinit(feed: *PortFeed) void {
        feed.stopProducer();
    }

    /// Starts the model again on another scenario: stops the producer and
    /// waits for it, starts the model, publishes its first snapshot, and
    /// leaves the producer for the next `keepStepping` to start. The UI
    /// thread; the caller wakes the frame.
    pub fn restart(feed: *PortFeed, scenario_index: u8) void {
        feed.stopProducer();
        feed.load(scenario_index);
    }

    /// Runs the scenario under `conditions` from the next tick, and each
    /// restart from its start. The UI thread; false, counted, when the
    /// command ring is full.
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

    /// The UI thread, after each frame: starts the producer, or, where it
    /// cannot start, steps the model to `now`.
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

    /// Steps the model on the frames from here on, as where the `Io` has no
    /// concurrency, for a run that must be the same every time. Before the
    /// first frame.
    pub fn stepOnFrames(feed: *PortFeed) void {
        feed.stepper = .frames;
    }

    /// The UI thread, after each frame: starts the producer of each feed
    /// source the frame's pages read, and stops the others once the frames
    /// have not read the telemetry for `unread_frames_before_pausing`.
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

    /// Whether a page reads the readings of any feed source.
    pub fn telemetryDemanded(feed: *const PortFeed) bool {
        return feed.sources_demanded.count() != 0;
    }

    /// The UI thread: the frame wakes each whole second from `origin`, or
    /// on no heartbeat for null. The shown minute's turn then waits for the
    /// heartbeat at or after it, and costs no frame of its own.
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

    /// While the frames step the model: the instant the shown minute turns,
    /// or the heartbeat after it, for the frame to ask for; null while
    /// paused or on a producer.
    pub fn nextChangeAt(feed: *const PortFeed, now: zui.Instant) ?zui.Instant {
        if (feed.stepper != .frames) return null;
        const multiplier = feed.speed.load(.monotonic).multiplier();
        if (multiplier == 0) return null;
        const into_minute: u64 = feed.model.now % 60;
        const simulated_left = (60 - into_minute) * std.time.ns_per_s -| feed.owed_simulated_nanoseconds;
        const anchor = feed.frames_stepped_at orelse now;
        return .fromNanoseconds(feed.heartbeatAtOrAfter(anchor.nanoseconds + (std.math.divCeil(u64, @max(1, simulated_left), multiplier) catch unreachable)));
    }

    /// The UI thread, while declaring: this frame's view, of the snapshot
    /// in `snapshot_view` and this run's events among `event_items`, an
    /// iterator of `*const PortEvent`.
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

    /// The view `view` made, again, of `snapshot`.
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

    /// The stepper: takes the commands sent, steps the model through
    /// `elapsed_nanoseconds` of the tour's time at its speed, and publishes
    /// what changed. True when the frame should wake.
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

    /// The time from `now`, on the `Io`'s awake clock, until the producer
    /// must step again: the next tick while a command waits or a page
    /// follows the vessels, otherwise the tick that turns the shown minute,
    /// or the heartbeat after it; null while paused.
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

    /// Steps the model by the `Io`'s clock, and sleeps until the next
    /// step, or until a command or a new speed nudges it.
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

    /// Publishes the model's new events and readings and, when it stepped
    /// or its speed changed, its snapshot. True when the frame should wake for them.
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

    /// An event the stream refuses stays the model's, published next time.
    /// True when one of them should wake the frame.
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

    /// Whether an event changes a phase or a count, or answers a command,
    /// so a page should show it at once; a ship's reports in between wait
    /// for the next minute.
    fn wakesTheFrame(kind: port.EventKind) bool {
        return switch (kind) {
            .eta_changed, .pilot_aboard, .tugs_fast, .waiting_for_water, .reefers_deferred, .reefers_restored, .cranes_throttled, .cranes_restored => false,
            else => true,
        };
    }

    /// Hands each reading of a source a page reads to its producer, and
    /// skips the rest. True when one published should wake the frame.
    fn publishTelemetry(feed: *PortFeed) bool {
        var readings = feed.model.telemetry.read(&feed.telemetry_cursor);
        feed.counts.telemetry_missed += readings.missed;
        var wake = false;
        var posted: TelemetrySources = .initEmpty();
        while (readings.next()) |reading| {
            const tagged: PortReading = .{ .run = feed.run, .reading = reading };
            const producer = feed.source_producers.getPtr(reading.source);
            switch (producer.route.load(.acquire)) {
                .unread => {},
                .to_task => if (producer.post(tagged)) {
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

    /// Publishes `tagged` for its source's producer, or counts it dropped
    /// when the stream is full: a reading published late would show a
    /// state already gone, so none is kept to publish again.
    fn publishReading(feed: *PortFeed, tagged: PortReading) ?zui.Wake {
        const counts = feed.source_counts.getPtr(tagged.reading.source);
        const wake = feed.outlets.telemetry.publish(tagged) catch {
            _ = counts.dropped.fetchAdd(1, .monotonic);
            return null;
        };
        _ = counts.published.fetchAdd(1, .monotonic);
        return wake;
    }

    /// A feed source's producer: publishes what the stepper posts to its
    /// mailbox until no page reads the source.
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
