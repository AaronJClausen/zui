const std = @import("std");
const zui = @import("zui");

/// The desktop compositor's clock: one refresh it composed at, on the
/// host's clock, and the interval between refreshes.
pub const CompositorTiming = struct {
    /// May lie ahead of now: Windows reports the refresh it composes for.
    refresh_at: zui.Instant,
    refresh_ns: u64,

    /// The first refresh strictly after `instant`.
    pub fn nextRefreshAfter(self: CompositorTiming, instant: zui.Instant) zui.Instant {
        const anchor = self.refresh_at.nanoseconds;
        if (instant.nanoseconds >= anchor) {
            const refreshes_since = (instant.nanoseconds - anchor) / self.refresh_ns;
            return .fromNanoseconds(anchor + (refreshes_since + 1) * self.refresh_ns);
        }
        const whole_refreshes_ahead = (anchor - instant.nanoseconds - 1) / self.refresh_ns;
        return .fromNanoseconds(anchor - whole_refreshes_ahead * self.refresh_ns);
    }
};

/// A window's frame clock, kept from the compositor's refreshes. The
/// renderer, not the host, owns the swapchain, so no report of a frame's
/// presentation reaches the host: a frame presented before a refresh is
/// taken as shown at that refresh, while the window shows its frames at
/// all, and as discarded when the window is hidden, minimized or cloaked.
/// That refresh is fixed when the frame is presented, since the phase
/// Windows reports drifts between reads, as on a display of variable
/// refresh.
///
/// Not thread-safe: the host guards it with its lock.
pub const WindowFrameClock = struct {
    in_flight: [capacity]?PresentedFrame = @splat(null),
    /// Frames presented while every slot was in flight, so never reported
    /// shown.
    frames_untracked: u32 = 0,
    /// When the first frame not yet shown was presented; null while every
    /// frame presented has been shown.
    unanswered_since: ?zui.Instant = null,
    /// The compositor has shown one of the window's frames, so it paces
    /// them; a window never shown holds none.
    paced_by_compositor: bool = false,
    shown: ?zui.FrameShown = null,

    /// How many frames may await their refresh at once.
    pub const capacity = 4;
    /// How long a frame may go unanswered before the window is taken to
    /// show nothing, and takes frames only for input.
    pub const answer_expected_within_ns = 100 * std.time.ns_per_ms;

    const PresentedFrame = struct { number: u64, at: zui.Instant, refresh: zui.Instant };

    /// Until when the window's next frame is held.
    pub const Hold = union(enum) {
        released,
        until: zui.Instant,
        /// The answer is overdue: the window takes a frame for input alone.
        until_input,
    };

    /// Frame `number` is presented at `at`; the first refresh after it
    /// answers it.
    pub fn presenting(self: *WindowFrameClock, number: u64, at: zui.Instant, timing: CompositorTiming) void {
        const slot = for (&self.in_flight) |*slot| {
            if (slot.* == null) break slot;
        } else {
            self.frames_untracked +|= 1;
            return;
        };
        slot.* = .{ .number = number, .at = at, .refresh = timing.nextRefreshAfter(at) };
        if (self.unanswered_since == null) self.unanswered_since = at;
    }

    /// Answers each frame whose refresh has come by `now`: shown at that
    /// refresh when the window shows its frames, discarded when it does
    /// not.
    pub fn settle(self: *WindowFrameClock, now: zui.Instant, shows_frames: bool) void {
        var newest_shown: ?zui.FrameShown = null;
        var oldest_waiting: ?zui.Instant = null;
        for (&self.in_flight) |*slot| {
            const presented = slot.* orelse continue;
            if (now.isBefore(presented.refresh)) {
                if (oldest_waiting == null or presented.at.isBefore(oldest_waiting.?)) oldest_waiting = presented.at;
                continue;
            }
            slot.* = null;
            if (!shows_frames) continue;
            if (newest_shown == null or presented.number > newest_shown.?.frame) newest_shown = .{ .frame = presented.number, .at = presented.refresh };
        }
        if (newest_shown) |shown| {
            self.shown = shown;
            self.paced_by_compositor = true;
        }
        if (shows_frames) self.unanswered_since = oldest_waiting;
    }

    /// Whether, and until when, the next frame waits, once `settle` has
    /// answered what it can: while the compositor has yet to show the
    /// last frame, until it does; while it shows none, for
    /// `answer_expected_within_ns` and then until input.
    pub fn hold(self: *const WindowFrameClock, now: zui.Instant, shows_frames: bool) Hold {
        if (!self.paced_by_compositor) return .released;
        const since = self.unanswered_since orelse return .released;
        if (shows_frames) {
            var answered_at: ?zui.Instant = null;
            for (self.in_flight) |slot| if (slot) |presented| {
                if (answered_at == null or answered_at.?.isBefore(presented.refresh)) answered_at = presented.refresh;
            };
            if (answered_at) |instant| return .{ .until = instant };
        }
        const overdue_at = since.addNanoseconds(answer_expected_within_ns);
        return if (now.isBefore(overdue_at)) .{ .until = overdue_at } else .until_input;
    }

    /// The clock as `zui.FrameClock` reports it at `now`, once it has
    /// answered what it can: ready unless the next frame is held, or held
    /// until input and `input_waits`.
    pub fn read(self: *WindowFrameClock, now: zui.Instant, timing: CompositorTiming, shows_frames: bool, input_waits: bool) zui.FrameClock {
        self.settle(now, shows_frames);
        return .{
            .ready = switch (self.hold(now, shows_frames)) {
                .released => true,
                .until => false,
                .until_input => input_waits,
            },
            .predicted = timing.nextRefreshAfter(now),
            .refresh_ns = timing.refresh_ns,
            .shown = self.shown,
        };
    }
};

const testing = std.testing;

fn atMilliseconds(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

const every_10_ms: CompositorTiming = .{ .refresh_at = atMilliseconds(1000), .refresh_ns = 10 * std.time.ns_per_ms };

test "the next refresh is the first strictly after an instant, before the refresh reported as after it" {
    try testing.expectEqual(atMilliseconds(1010), every_10_ms.nextRefreshAfter(atMilliseconds(1000)));
    try testing.expectEqual(atMilliseconds(1010), every_10_ms.nextRefreshAfter(atMilliseconds(1004)));
    try testing.expectEqual(atMilliseconds(1050), every_10_ms.nextRefreshAfter(atMilliseconds(1040)));
    try testing.expectEqual(atMilliseconds(1000), every_10_ms.nextRefreshAfter(atMilliseconds(995)));
    try testing.expectEqual(atMilliseconds(990), every_10_ms.nextRefreshAfter(atMilliseconds(980)));
    try testing.expectEqual(atMilliseconds(980), every_10_ms.nextRefreshAfter(atMilliseconds(979)));
}

test "a frame is shown at the first refresh after it was presented, and holds the next until then" {
    var clock: WindowFrameClock = .{};
    clock.presenting(1, atMilliseconds(1003), every_10_ms);
    const first = clock.read(atMilliseconds(1012), every_10_ms, true, false);
    try testing.expectEqual(zui.FrameShown{ .frame = 1, .at = atMilliseconds(1010) }, first.shown.?);
    try testing.expect(first.ready);
    try testing.expectEqual(atMilliseconds(1020), first.predicted.?);
    try testing.expectEqual(@as(u64, 10 * std.time.ns_per_ms), first.refresh_ns);

    clock.presenting(2, atMilliseconds(1013), every_10_ms);
    try testing.expect(!clock.read(atMilliseconds(1019), every_10_ms, true, true).ready);
    try testing.expectEqual(WindowFrameClock.Hold{ .until = atMilliseconds(1020) }, clock.hold(atMilliseconds(1019), true));
    const second = clock.read(atMilliseconds(1020), every_10_ms, true, false);
    try testing.expect(second.ready);
    try testing.expectEqual(@as(u64, 2), second.shown.?.frame);
}

test "a window never shown holds no frame, however many it presents, and counts those past its slots" {
    var clock: WindowFrameClock = .{};
    for (1..WindowFrameClock.capacity + 3) |frame| clock.presenting(frame, atMilliseconds(1001), every_10_ms);
    try testing.expectEqual(@as(u32, 2), clock.frames_untracked);
    try testing.expect(clock.read(atMilliseconds(1002), every_10_ms, false, false).ready);
    try testing.expect(clock.read(atMilliseconds(1500), every_10_ms, false, false).ready);
    try testing.expectEqual(null, clock.shown);
    clock.presenting(9, atMilliseconds(1501), every_10_ms);
    try testing.expectEqual(@as(u32, 2), clock.frames_untracked);
}

test "frames presented within one refresh are shown together as the newest" {
    var clock: WindowFrameClock = .{};
    clock.presenting(4, atMilliseconds(1001), every_10_ms);
    clock.presenting(5, atMilliseconds(1006), every_10_ms);
    try testing.expectEqual(zui.FrameShown{ .frame = 5, .at = atMilliseconds(1010) }, clock.read(atMilliseconds(1010), every_10_ms, true, false).shown.?);
}

test "a window that stops showing its frames holds the next for a hundred milliseconds, then takes one for input alone" {
    var clock: WindowFrameClock = .{};
    clock.presenting(1, atMilliseconds(1001), every_10_ms);
    _ = clock.read(atMilliseconds(1011), every_10_ms, true, false);

    clock.presenting(2, atMilliseconds(1012), every_10_ms);
    try testing.expect(!clock.read(atMilliseconds(1025), every_10_ms, false, true).ready);
    try testing.expectEqual(WindowFrameClock.Hold{ .until = atMilliseconds(1112) }, clock.hold(atMilliseconds(1025), false));
    try testing.expect(!clock.read(atMilliseconds(1112), every_10_ms, false, false).ready);
    try testing.expect(clock.read(atMilliseconds(1112), every_10_ms, false, true).ready);
    try testing.expectEqual(WindowFrameClock.Hold.until_input, clock.hold(atMilliseconds(5000), false));
    try testing.expectEqual(@as(u64, 1), clock.shown.?.frame);

    try testing.expect(clock.read(atMilliseconds(5000), every_10_ms, true, false).ready);
}

test "a frame keeps the refresh it was presented before, however the phase Windows reports moves" {
    var clock: WindowFrameClock = .{};
    clock.presenting(1, atMilliseconds(1003), every_10_ms);
    const shifted: CompositorTiming = .{ .refresh_at = atMilliseconds(1004), .refresh_ns = every_10_ms.refresh_ns };
    try testing.expectEqual(zui.FrameShown{ .frame = 1, .at = atMilliseconds(1010) }, clock.read(atMilliseconds(1011), shifted, true, false).shown.?);
}
