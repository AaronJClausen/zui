const std = @import("std");
const zui = @import("zui");
const host_conformance = @import("host_conformance.zig");

const HostConformance = host_conformance.HostConformance;
const HostViolation = host_conformance.HostViolation;
const now = host_conformance.now;
const milliseconds = host_conformance.milliseconds;

const at_wait_ns = 30 * std.time.ns_per_ms;
const other_thread_wake_ns = 20 * std.time.ns_per_ms;
const empty_polls = 3;

/// Runs a host that declares `zuiRun` through the platform's loop it
/// runs, handing it a `zui.Driver` whose steps ask, in turn, for the next
/// turn `.immediately`, `.at` an instant 30 ms on, and `.on_event`, with a
/// wake from another thread 20 ms later; then has the harness take the
/// surface away and give it back, and ends the run. It checks that the
/// host starts the driver once and before any step, schedules each step
/// as the one before asked, reports the lost surface and its return,
/// stops the driver, and steps no more once a step has ended the run.
///
/// With `pacing`, before it ends the run, it checks the host's frame clock.
/// Each step that finds the clock ready polls and presents a frame, and each
/// step asks for `.next_display_frame`:
/// - within `event_arrival_ns`, in which a host may measure its display from
///   the frames presented, a polled record predicts when its frame will be
///   shown, not before it was polled, and the clock knows the refresh;
/// - `paced_frames` frames then take at least half a refresh each, and none
///   waits longer than a refresh and `prompt_ns`;
/// - fewer steps than frames find the clock not ready, so a stray wake
///   passes;
/// - the last frame is reported shown within `event_arrival_ns`.
///
/// The harness declares `host()`, the host before `zuiRun`, and
/// `takeSurfaceAway()`, `giveSurfaceBack()` and `quit()`, which make the
/// platform do each on a later callback. The suite calls `quit()` from
/// another thread when the platform has stopped stepping, so no run waits
/// without a bound. With `pacing` the harness also declares `present`, as
/// for `findPacingViolation`, and its platform has a display.
///
/// ```zig
/// test "the Android host conforms" {
///     var harness: AndroidHostHarness = try .init();
///     defer harness.deinit();
///     try zui_testing.expectPushedHostConforms(AndroidHost, &harness, .{ .io = std.testing.io });
/// }
/// ```
pub fn expectPushedHostConforms(comptime Host: type, harness: anytype, conformance: HostConformance) !void {
    const violation = try findPushedHostViolation(Host, harness, conformance) orelse return;
    std.debug.print("zui_testing.expectPushedHostConforms: {s} {s}\n", .{ @typeName(Host), violation.description() });
    return violation.kind;
}

/// `expectPushedHostConforms` without printing: the first violation, or
/// null.
pub fn findPushedHostViolation(comptime Host: type, harness: anytype, conformance: HostConformance) !?HostViolation {
    comptime checkPushed(Host, @typeInfo(@TypeOf(harness)).pointer.child);
    var run: PushedRun(Host, @TypeOf(harness)) = .{ .host = harness.host(), .harness = harness, .conformance = conformance };
    defer run.watchdog.stop(conformance.io);
    try run.host.zuiRun(conformance.io, .{ .title = "zui_testing", .visible = false }, run.driver());
    run.watchdog.stop(conformance.io);
    if (run.violation) |violation| return violation;
    if (run.watchdog.quit_platform.load(.acquire)) {
        return .init(error.WakeLost, "stopped stepping, so the suite quit its platform after {d} ms", .{milliseconds(2 * conformance.lost_wake_ns)});
    }
    if (run.stops == 0) return .init(error.NotStopped, "returned from zuiRun without calling Driver.stop", .{});
    if (run.turn != .ended) return .init(error.NotStopped, "returned from zuiRun before a step ended the run", .{});
    return null;
}

fn checkPushed(comptime Host: type, comptime Harness: type) void {
    zui.checkHost(Host);
    const name = @typeName(Host);
    if (!@hasDecl(Host, "zuiRun")) @compileError("zui_testing: " ++ name ++ " declares no `zuiRun`; expectPushedHostConforms tests a host whose platform runs the loop, and expectHostConforms one zui waits on");
    if (@typeInfo(@TypeOf(Host.zuiRun)).@"fn".return_type.? == noreturn) {
        @compileError("zui_testing: " ++ name ++ ".zuiRun never returns, so expectPushedHostConforms cannot run it in this process");
    }
    for ([_][]const u8{ "host", "takeSurfaceAway", "giveSurfaceBack", "quit" }) |declaration| {
        if (!@hasDecl(Harness, declaration)) @compileError("zui_testing: " ++ @typeName(Harness) ++ " tests a pushed host, so it must declare `" ++ declaration ++ "`");
    }
}

fn PushedRun(comptime Host: type, comptime HarnessPointer: type) type {
    return struct {
        const Self = @This();

        host: *Host,
        harness: HarnessPointer,
        conformance: HostConformance,
        turn: Turn = .first,
        starts: u32 = 0,
        stops: u32 = 0,
        last_step: zui.Instant = .zero,
        instant: zui.Instant = .zero,
        deadline: zui.Instant = .zero,
        violation: ?HostViolation = null,
        watchdog: Watchdog = .{},
        event_buffer: [16]zui.Event = undefined,
        text_buffer: [64]u8 = undefined,
        builder: ?zui.RecordBuilder = null,
        last_frame: u64 = 0,
        last_presented_at: zui.Instant = .zero,
        pacing_started_at: zui.Instant = .zero,
        paced_frames_left: u32 = 0,
        paced_steps_before_ready: u64 = 0,

        const Turn = enum { first, after_immediately, after_at, after_on_event, awaiting_suspend, awaiting_resume, resumed, learning_refresh, pacing, awaiting_shown, ended };

        const harness_presents = @hasDecl(@typeInfo(HarnessPointer).pointer.child, "present");
        const keeps_frame_clock = @hasDecl(Host, "zuiFrameClock");

        const calls: zui.Driver.Calls = .{
            .start = start,
            .step = step,
            .suspendSurfaces = suspendSurfaces,
            .resumeSurfaces = resumeSurfaces,
            .stop = stop,
        };

        fn driver(self: *Self) zui.Driver {
            return .{ .context = self, .calls = &calls };
        }

        fn of(context: *anyopaque) *Self {
            return @ptrCast(@alignCast(context));
        }

        fn fail(self: *Self, violation: HostViolation) void {
            if (self.violation == null) self.violation = violation;
        }

        fn start(context: *anyopaque, _: std.Io) anyerror!void {
            const self = of(context);
            self.starts += 1;
            if (self.starts > 1) return self.fail(.init(error.StartedTwice, "called Driver.start twice", .{}));
            const kind = self.host.zuiSurface(.main).kind();
            if (!Host.zui_surfaces.contains(kind)) self.fail(.init(error.SurfaceNotDeclared, "gave a .{t} surface, which its zui_surfaces does not name", .{kind}));
        }

        fn step(context: *anyopaque) anyerror!?zui.NextFrame {
            const self = of(context);
            const io = self.conformance.io;
            if (self.turn == .ended) {
                self.fail(.init(error.SteppedAfterTheEnd, "called Driver.step after a step had ended the run", .{}));
                return null;
            }
            if (self.starts == 0) {
                self.fail(.init(error.SteppedBeforeStart, "called Driver.step before Driver.start", .{}));
                return self.end();
            }
            if (comptime harness_presents and keeps_frame_clock) switch (self.turn) {
                .learning_refresh, .pacing, .awaiting_shown => return self.stepOnDisplay(),
                else => {},
            };
            self.watchdog.stop(io);
            const polled = self.poll() orelse return self.end();
            if (self.violation != null) return self.end();
            const since_last = polled.nanoseconds -| self.last_step.nanoseconds;
            self.last_step = polled;
            switch (self.turn) {
                .first => {
                    self.turn = .after_immediately;
                    return .immediately;
                },
                .after_immediately => {
                    if (since_last > self.conformance.prompt_ns) {
                        self.fail(.init(error.ImmediateNotStepped, "took {d} ms to step again after a step asked for .immediately", .{milliseconds(since_last)}));
                        return self.end();
                    }
                    self.instant = polled.addNanoseconds(at_wait_ns);
                    self.turn = .after_at;
                    return .{ .at = self.instant };
                },
                .after_at => {
                    if (polled.isBefore(self.instant)) {
                        self.fail(.init(error.SteppedBeforeInstant, "stepped {d} ms before the instant a step asked for", .{milliseconds(self.instant.nanoseconds - polled.nanoseconds)}));
                        return self.end();
                    }
                    if (polled.nanoseconds - self.instant.nanoseconds > self.conformance.prompt_ns) {
                        self.fail(.init(error.SteppedPastInstant, "stepped {d} ms after the instant a step asked for", .{milliseconds(polled.nanoseconds - self.instant.nanoseconds)}));
                        return self.end();
                    }
                    self.turn = .after_on_event;
                    try self.watchdog.start(self, other_thread_wake_ns);
                    return .on_event;
                },
                .after_on_event => {
                    if (since_last >= self.conformance.lost_wake_ns) {
                        self.fail(.init(error.WakeLost, "took {d} ms to step after a wake from another thread {d} ms into an .on_event wait", .{ milliseconds(since_last), milliseconds(other_thread_wake_ns) }));
                        return self.end();
                    }
                    self.harness.takeSurfaceAway();
                    self.deadline = polled.addNanoseconds(self.conformance.event_arrival_ns);
                    self.turn = .awaiting_suspend;
                    return .immediately;
                },
                .awaiting_suspend, .awaiting_resume => {
                    if (!polled.isBefore(self.deadline)) {
                        const lost_step = self.turn == .awaiting_suspend;
                        self.fail(if (lost_step)
                            .init(error.SurfaceLossNotReported, "did not call Driver.suspendSurfaces within {d} ms of its platform taking the surface away", .{milliseconds(self.conformance.event_arrival_ns)})
                        else
                            .init(error.SurfaceNotGivenBack, "did not call Driver.resumeSurfaces within {d} ms of its platform giving the surface back", .{milliseconds(self.conformance.event_arrival_ns)}));
                        return self.end();
                    }
                    return .immediately;
                },
                .resumed => {
                    if (!self.conformance.pacing) return self.end();
                    if (!harness_presents or !keeps_frame_clock) {
                        self.fail(if (harness_presents) host_conformance.no_frame_clock else host_conformance.no_presentation);
                        return self.end();
                    }
                    self.turn = .learning_refresh;
                    self.deadline = now(io).addNanoseconds(self.conformance.event_arrival_ns);
                    try self.watchdog.start(self, null);
                    return .next_display_frame;
                },
                .learning_refresh, .pacing, .awaiting_shown, .ended => unreachable,
            }
        }

        fn stepOnDisplay(self: *Self) ?zui.NextFrame {
            self.watchdog.noteStep();
            const clock = self.host.zuiFrameClock(.main);
            if (clock.ready and self.poll() == null) return self.end();
            const found = switch (self.turn) {
                .learning_refresh => self.learnRefresh(clock),
                .pacing => self.pace(clock),
                .awaiting_shown => self.awaitShown(clock),
                else => unreachable,
            };
            if (found) |violation| self.fail(violation);
            if (self.violation != null or self.turn == .ended) return self.end();
            return .next_display_frame;
        }

        fn learnRefresh(self: *Self, clock: zui.FrameClock) ?HostViolation {
            const polled = self.builder.?.params;
            const unknown = host_conformance.findPredictionViolation(polled) orelse host_conformance.findRefreshViolation(clock.refresh_ns);
            if (clock.ready and unknown == null) {
                self.turn = .pacing;
                self.paced_frames_left = self.conformance.paced_frames;
                self.pacing_started_at = now(self.conformance.io);
                self.presentPacedFrame();
                return null;
            }
            const predicted_the_past = if (polled.predicted) |predicted| predicted.isBefore(polled.now) else false;
            if (predicted_the_past) return unknown;
            if (!now(self.conformance.io).isBefore(self.deadline)) {
                return unknown orelse .init(error.DisplayFrameWaitedLong, "kept its frame clock from being ready for {d} ms", .{milliseconds(self.conformance.event_arrival_ns)});
            }
            if (clock.ready) self.presentNextFrame();
            return null;
        }

        fn pace(self: *Self, clock: zui.FrameClock) ?HostViolation {
            const stepped_at = now(self.conformance.io);
            if (host_conformance.findRefreshViolation(clock.refresh_ns)) |violation| return violation;
            const waited = stepped_at.nanoseconds -| self.last_presented_at.nanoseconds;
            if (host_conformance.findLongDisplayFrameWait(waited, clock.refresh_ns, self.conformance)) |violation| return violation;
            if (!clock.ready) {
                self.paced_steps_before_ready += 1;
                return null;
            }
            if (self.paced_frames_left > 0) {
                self.presentPacedFrame();
                return null;
            }
            const elapsed = stepped_at.nanoseconds -| self.pacing_started_at.nanoseconds;
            if (host_conformance.findFramesOutrunningDisplay(elapsed, clock.refresh_ns, self.conformance)) |violation| return violation;
            if (self.paced_steps_before_ready >= @max(1, self.conformance.paced_frames)) {
                return .init(error.SteppedBeforeClockReady, "stepped {d} times for .next_display_frame while its frame clock was not ready, over {d} frames", .{ self.paced_steps_before_ready, self.conformance.paced_frames });
            }
            self.turn = .awaiting_shown;
            self.deadline = stepped_at.addNanoseconds(self.conformance.event_arrival_ns);
            return self.awaitShown(clock);
        }

        fn awaitShown(self: *Self, clock: zui.FrameClock) ?HostViolation {
            const last_shown = if (clock.shown) |shown| shown.frame else 0;
            if (last_shown >= self.last_frame) {
                self.turn = .ended;
                return null;
            }
            if (now(self.conformance.io).isBefore(self.deadline)) return null;
            return host_conformance.frameNotShown(self.last_frame, self.conformance);
        }

        fn presentPacedFrame(self: *Self) void {
            self.paced_frames_left -|= 1;
            self.presentNextFrame();
        }

        fn presentNextFrame(self: *Self) void {
            self.last_frame += 1;
            host_conformance.presentFrame(self.host, self.harness, .main, .{ .frame = self.last_frame, .pixel_size = host_conformance.pixelSize(self.builder.?.params) });
            self.last_presented_at = now(self.conformance.io);
        }

        fn end(self: *Self) ?zui.NextFrame {
            self.turn = .ended;
            return null;
        }

        /// The time the host's record gives, or null when a poll blocked
        /// or closed the window.
        fn poll(self: *Self) ?zui.Instant {
            if (self.builder == null) self.builder = .init(&self.event_buffer, &self.text_buffer);
            const builder = &self.builder.?;
            const started = now(self.conformance.io);
            if (!self.host.zuiPoll(.main, builder)) {
                self.fail(.init(error.WindowClosed, "closed its window during the run", .{}));
                return null;
            }
            const polled_for = now(self.conformance.io).nanoseconds -| started.nanoseconds;
            if (polled_for > self.conformance.prompt_ns) {
                self.fail(.init(error.PollBlocked, "took {d} ms to poll; a poll never blocks", .{milliseconds(polled_for)}));
                return null;
            }
            return builder.params.now;
        }

        fn suspendSurfaces(context: *anyopaque) void {
            const self = of(context);
            if (self.turn != .awaiting_suspend) return;
            self.turn = .awaiting_resume;
            self.harness.giveSurfaceBack();
        }

        fn resumeSurfaces(context: *anyopaque) anyerror!void {
            const self = of(context);
            if (self.turn != .awaiting_resume) return;
            self.turn = .resumed;
        }

        fn stop(context: *anyopaque) void {
            of(context).stops += 1;
        }

        fn quit(context: *anyopaque) void {
            of(context).harness.quit();
        }
    };
}

/// Wakes the host from another thread, once after `wake_after_ns` and then
/// again and again once no step has come for `lost_wake_ns`, and quits the
/// platform once none has come for twice that, until it is stopped.
const Watchdog = struct {
    group: std.Io.Group = .init,
    running: bool = false,
    stopping: std.atomic.Value(bool) = .init(false),
    steps: std.atomic.Value(u32) = .init(0),
    quit_platform: std.atomic.Value(bool) = .init(false),
    waker: zui.Waker = undefined,
    io: std.Io = undefined,
    wake_after_ns: ?u64 = null,
    lost_wake_ns: u64 = 0,
    run_context: *anyopaque = undefined,
    quitFn: *const fn (*anyopaque) void = undefined,

    const rescue_interval_ns = 50 * std.time.ns_per_ms;
    const poll_interval_ns = 2 * std.time.ns_per_ms;

    fn start(self: *Watchdog, run: anytype, wake_after_ns: ?u64) !void {
        self.stopping.store(false, .release);
        self.waker = run.host.zuiWaker();
        self.io = run.conformance.io;
        self.wake_after_ns = wake_after_ns;
        self.lost_wake_ns = run.conformance.lost_wake_ns;
        self.run_context = run;
        self.quitFn = @TypeOf(run.*).quit;
        self.group = .init;
        try self.group.concurrent(self.io, watch, .{self});
        self.running = true;
    }

    fn stop(self: *Watchdog, io: std.Io) void {
        if (!self.running) return;
        self.stopping.store(true, .release);
        self.group.await(io) catch {};
        self.running = false;
    }

    fn noteStep(self: *Watchdog) void {
        _ = self.steps.fetchAdd(1, .release);
    }

    fn watch(self: *Watchdog) void {
        var waiting_since = now(self.io);
        if (self.wake_after_ns) |wake_after_ns| {
            if (!self.sleepUntil(waiting_since.addNanoseconds(wake_after_ns))) return;
            self.waker.wake();
        }
        var steps_seen = self.steps.load(.acquire);
        while (!self.stopping.load(.acquire)) {
            const steps = self.steps.load(.acquire);
            if (steps != steps_seen) {
                steps_seen = steps;
                waiting_since = now(self.io);
            }
            const waited = now(self.io).nanoseconds -| waiting_since.nanoseconds;
            if (waited >= 2 * self.lost_wake_ns) {
                self.quit_platform.store(true, .release);
                self.quitFn(self.run_context);
                self.waker.wake();
                return;
            }
            const wake_was_lost = waited >= self.lost_wake_ns;
            if (wake_was_lost) self.waker.wake();
            self.io.sleep(.fromNanoseconds(if (wake_was_lost) rescue_interval_ns else poll_interval_ns), .awake) catch return;
        }
    }

    /// False when it was stopped first.
    fn sleepUntil(self: *Watchdog, instant: zui.Instant) bool {
        while (now(self.io).isBefore(instant)) {
            if (self.stopping.load(.acquire)) return false;
            self.io.sleep(.fromNanoseconds(poll_interval_ns), .awake) catch return false;
        }
        return !self.stopping.load(.acquire);
    }
};

/// Tests a host that declares neither `zuiWait` nor `zuiRun`, a window
/// whose application steps it from a loop of its own: its poll never
/// blocks, with nothing to report or after a wake from another thread; it
/// gives a surface it declares; and events the harness posts arrive in
/// order. The harness declares `host()` and `post(event)` as for
/// `expectHostConforms`, and `close()` if it can close the window.
///
/// ```zig
/// test "the editor's panel host conforms" {
///     var harness: PanelHarness = try .init();
///     defer harness.deinit();
///     try zui_testing.expectSteppedHostConforms(PanelHost, &harness, .{ .io = std.testing.io });
/// }
/// ```
pub fn expectSteppedHostConforms(comptime Host: type, harness: anytype, conformance: HostConformance) !void {
    const violation = try findSteppedHostViolation(Host, harness, conformance) orelse return;
    std.debug.print("zui_testing.expectSteppedHostConforms: {s} {s}\n", .{ @typeName(Host), violation.description() });
    return violation.kind;
}

/// `expectSteppedHostConforms` without printing: the first violation, or
/// null.
pub fn findSteppedHostViolation(comptime Host: type, harness: anytype, conformance: HostConformance) !?HostViolation {
    comptime zui.checkHost(Host);
    inline for (.{ "zuiWait", "zuiRun" }) |loop_call| {
        if (@hasDecl(Host, loop_call)) @compileError("zui_testing: " ++ @typeName(Host) ++ " declares `" ++ loop_call ++ "`; expectSteppedHostConforms tests a host the application steps, which declares neither loop call");
    }
    const Harness = @typeInfo(@TypeOf(harness)).pointer.child;
    const host: *Host = harness.host();
    const io = conformance.io;

    var event_buffer: [64]zui.Event = undefined;
    var text_buffer: [64]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&event_buffer, &text_buffer);

    for (0..empty_polls) |_| {
        if (try expectPromptPoll(host, &builder, conformance, "with nothing to report")) |violation| return violation;
    }
    const surface_kind = host.zuiSurface(.main).kind();
    if (!Host.zui_surfaces.contains(surface_kind)) {
        return .init(error.SurfaceNotDeclared, "gave a .{t} surface, which its zui_surfaces does not name", .{surface_kind});
    }

    var group: std.Io.Group = .init;
    try group.concurrent(io, wakeFromAnotherThread, .{host.zuiWaker()});
    group.await(io) catch {};
    if (try expectPromptPoll(host, &builder, conformance, "after a wake from another thread")) |violation| return violation;

    if (try host_conformance.expectPostedEvents(host, harness, &builder, conformance)) |violation| return violation;
    if (@hasDecl(Harness, "close")) {
        harness.close();
        if (host.zuiPoll(.main, &builder)) return .init(error.ClosedWindowPolled, "polled true after its window was closed", .{});
    }
    return null;
}

fn expectPromptPoll(host: anytype, builder: *zui.RecordBuilder, conformance: HostConformance, comptime context: []const u8) !?HostViolation {
    const started = now(conformance.io);
    if (!host.zuiPoll(.main, builder)) return .init(error.WindowClosed, "closed its window when polled " ++ context, .{});
    const polled_for = now(conformance.io).nanoseconds -| started.nanoseconds;
    if (polled_for > conformance.prompt_ns) return .init(error.PollBlocked, "took {d} ms to poll " ++ context ++ "; a poll never blocks", .{milliseconds(polled_for)});
    return null;
}

fn wakeFromAnotherThread(waker: zui.Waker) void {
    waker.wake();
}

/// A mistake `PushedQueueHost` makes, which the suite must catch.
const PushedFlaw = enum {
    none,
    /// It steps at once when a step asks for an instant.
    steps_at_once_for_at,
    /// It never tells the driver its surface was taken away.
    ignores_lost_surface,
    /// It returns from `zuiRun` without stopping the driver.
    never_stops,
};

/// A platform's loop in miniature: it steps the driver, then waits as the
/// step asked, on an `Io.Event` its waker and its platform's events set.
fn PushedQueueHost(comptime flaw: PushedFlaw) type {
    return struct {
        const Self = @This();
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

        io: std.Io,
        woken: std.Io.Event = .unset,
        surface_taken: bool = false,
        surface_given_back: bool = false,
        quitting: std.atomic.Value(bool) = .init(false),

        const longest_wait_ns = 10 * std.time.ns_per_s;

        pub fn zuiRun(self: *Self, io: std.Io, _: zui.WindowOptions, driver: zui.Driver) !void {
            self.io = io;
            try driver.start(io);
            defer if (flaw != .never_stops) driver.stop();
            var suspended = false;
            while (!self.quitting.load(.acquire)) {
                if (self.surface_taken and !suspended and flaw != .ignores_lost_surface) {
                    driver.suspendSurfaces();
                    suspended = true;
                }
                if (self.surface_given_back and suspended) {
                    try driver.resumeSurfaces();
                    suspended = false;
                }
                const next = try driver.step() orelse return;
                self.waitFor(if (flaw == .steps_at_once_for_at and next == .at) .immediately else next);
            }
        }

        fn waitFor(self: *Self, next: zui.NextFrame) void {
            const deadline: zui.Instant = switch (next) {
                .immediately, .next_display_frame => return,
                .at => |instant| instant,
                .on_event => now(self.io).addNanoseconds(longest_wait_ns),
            };
            const awake_deadline: std.Io.Clock.Timestamp = .{ .raw = .{ .nanoseconds = deadline.nanoseconds }, .clock = .awake };
            while (!self.woken.isSet() and now(self.io).isBefore(deadline)) {
                self.woken.waitTimeout(self.io, .{ .deadline = awake_deadline }) catch {};
            }
            self.woken.reset();
        }

        pub fn zuiPoll(self: *Self, window: zui.WindowId, record: *zui.RecordBuilder) bool {
            std.debug.assert(window == .main);
            record.begin(.{ .now = now(self.io), .viewport = .{ 800, 600 } });
            return true;
        }

        pub fn zuiWaker(self: *Self) zui.Waker {
            return .{ .context = self, .wakeFn = wake };
        }

        pub fn zuiSurface(_: *Self, window: zui.WindowId) zui.Surface {
            std.debug.assert(window == .main);
            return .offscreen(.{ .pixel_size = .{ 800, 600 } });
        }

        pub fn zuiApply(_: *Self, _: zui.WindowId, _: zui.HostRequests) void {}

        fn wake(context: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.woken.set(self.io);
        }
    };
}

fn PushedQueueHostHarness(comptime Host: type) type {
    return struct {
        const Self = @This();

        pushed_host: Host,

        pub fn host(self: *Self) *Host {
            return &self.pushed_host;
        }

        pub fn takeSurfaceAway(self: *Self) void {
            self.pushed_host.surface_taken = true;
            self.pushed_host.woken.set(self.pushed_host.io);
        }

        pub fn giveSurfaceBack(self: *Self) void {
            self.pushed_host.surface_given_back = true;
            self.pushed_host.woken.set(self.pushed_host.io);
        }

        pub fn quit(self: *Self) void {
            self.pushed_host.quitting.store(true, .release);
        }
    };
}

/// A window its application steps: it reports what its harness posts,
/// and with `blocks_in_poll` waits in every poll as a pulled host waits.
fn SteppedQueueHost(comptime blocks_in_poll: bool) type {
    return struct {
        const Self = @This();
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

        io: std.Io,
        queued: [16]zui.Event = undefined,
        queued_count: usize = 0,
        window_open: bool = true,

        pub fn zuiPoll(self: *Self, window: zui.WindowId, record: *zui.RecordBuilder) bool {
            std.debug.assert(window == .main);
            if (!self.window_open) return false;
            if (blocks_in_poll) self.io.sleep(.fromNanoseconds(150 * std.time.ns_per_ms), .awake) catch {};
            record.begin(.{ .now = now(self.io), .viewport = .{ 800, 600 } });
            for (self.queued[0..self.queued_count]) |event| switch (event) {
                .text => |text| record.appendText(text),
                else => record.append(event),
            };
            self.queued_count = 0;
            return true;
        }

        pub fn zuiWaker(self: *Self) zui.Waker {
            return .{ .context = self, .wakeFn = ignoreWake };
        }

        pub fn zuiSurface(_: *Self, window: zui.WindowId) zui.Surface {
            std.debug.assert(window == .main);
            return .offscreen(.{ .pixel_size = .{ 800, 600 } });
        }

        pub fn zuiApply(_: *Self, _: zui.WindowId, _: zui.HostRequests) void {}

        fn ignoreWake(_: *anyopaque) void {}
    };
}

fn SteppedQueueHostHarness(comptime Host: type) type {
    return struct {
        const Self = @This();

        stepped_host: Host,

        pub fn host(self: *Self) *Host {
            return &self.stepped_host;
        }

        pub fn post(self: *Self, event: zui.Event) bool {
            self.stepped_host.queued[self.stepped_host.queued_count] = event;
            self.stepped_host.queued_count += 1;
            return true;
        }

        pub fn close(self: *Self) void {
            self.stepped_host.window_open = false;
        }
    };
}

test "a pushed host that keeps the contract passes the suite" {
    const Host = PushedQueueHost(.none);
    var harness: PushedQueueHostHarness(Host) = .{ .pushed_host = .{ .io = std.testing.io } };
    try expectPushedHostConforms(Host, &harness, .{ .io = std.testing.io });
}

test "a pushed host that steps before the instant a step asked for fails the suite" {
    const Host = PushedQueueHost(.steps_at_once_for_at);
    var harness: PushedQueueHostHarness(Host) = .{ .pushed_host = .{ .io = std.testing.io } };
    const violation = (try findPushedHostViolation(Host, &harness, .{ .io = std.testing.io })).?;
    try std.testing.expectEqual(error.SteppedBeforeInstant, violation.kind);
    try std.testing.expect(std.mem.endsWith(u8, violation.description(), " ms before the instant a step asked for"));
}

test "a pushed host that never reports a lost surface fails the suite" {
    const Host = PushedQueueHost(.ignores_lost_surface);
    var harness: PushedQueueHostHarness(Host) = .{ .pushed_host = .{ .io = std.testing.io } };
    const violation = (try findPushedHostViolation(Host, &harness, .{ .io = std.testing.io, .event_arrival_ns = 50 * std.time.ns_per_ms })).?;
    try std.testing.expectEqual(error.SurfaceLossNotReported, violation.kind);
    try std.testing.expectEqualStrings("did not call Driver.suspendSurfaces within 50 ms of its platform taking the surface away", violation.description());
}

test "a pushed host that returns without stopping the driver fails the suite" {
    const Host = PushedQueueHost(.never_stops);
    var harness: PushedQueueHostHarness(Host) = .{ .pushed_host = .{ .io = std.testing.io } };
    const violation = (try findPushedHostViolation(Host, &harness, .{ .io = std.testing.io })).?;
    try std.testing.expectEqual(error.NotStopped, violation.kind);
    try std.testing.expectEqualStrings("returned from zuiRun without calling Driver.stop", violation.description());
}

test "a stepped host that keeps the contract passes the suite" {
    const Host = SteppedQueueHost(false);
    var harness: SteppedQueueHostHarness(Host) = .{ .stepped_host = .{ .io = std.testing.io } };
    try expectSteppedHostConforms(Host, &harness, .{ .io = std.testing.io });
}

test "a stepped host whose poll waits fails the suite" {
    const Host = SteppedQueueHost(true);
    var harness: SteppedQueueHostHarness(Host) = .{ .stepped_host = .{ .io = std.testing.io } };
    const violation = (try findSteppedHostViolation(Host, &harness, .{ .io = std.testing.io, .prompt_ns = 100 * std.time.ns_per_ms })).?;
    try std.testing.expectEqual(error.PollBlocked, violation.kind);
    try std.testing.expect(std.mem.endsWith(u8, violation.description(), " ms to poll with nothing to report; a poll never blocks"));
}
