const std = @import("std");
const zui = @import("zui");
const refresh_timing = @import("../shared/refresh_timing.zig");
const RefreshTiming = refresh_timing.RefreshTiming;
const answer_expected_within_ns = refresh_timing.answer_expected_within_ns;
const earlier = refresh_timing.earlier;

/// Guard with the window's `frame_lock`: a render thread may call
/// `zuiPresenting` while the polling thread dispatches.
pub const FrameAnswers = struct {
    /// Set by the first answer, which a window never shown may never get.
    paced: bool = false,
    first_unanswered_frame_drawn_at: ?zui.Instant = null,

    pub fn presented(self: *FrameAnswers, at: zui.Instant) void {
        if (self.first_unanswered_frame_drawn_at == null) self.first_unanswered_frame_drawn_at = at;
    }

    pub fn answered(self: *FrameAnswers) void {
        self.* = .{ .paced = true };
    }

    pub fn heldUntil(self: FrameAnswers) ?zui.Instant {
        if (!self.paced) return null;
        const drawn_at = self.first_unanswered_frame_drawn_at orelse return null;
        return drawn_at.addNanoseconds(answer_expected_within_ns);
    }

    pub fn takesFrame(self: FrameAnswers, now: zui.Instant, changed_since_poll: bool) bool {
        const held_until = self.heldUntil() orelse return true;
        return !now.isBefore(held_until) and changed_since_poll;
    }
};

pub const WindowFacts = struct {
    awaits_poll_at_once: bool = false,
    changed_since_poll: bool = false,
    held_until: ?zui.Instant = null,
};

pub const FrameHold = union(enum) {
    released,
    until: zui.Instant,
    until_answered,
};

pub fn frameHold(now: zui.Instant, open_windows: []const WindowFacts) FrameHold {
    var soonest_release: ?zui.Instant = null;
    var every_window_waits = open_windows.len > 0;
    for (open_windows) |window| {
        const held_until = window.held_until orelse {
            every_window_waits = false;
            continue;
        };
        if (now.isBefore(held_until)) soonest_release = earlier(soonest_release, held_until);
    }
    if (soonest_release) |instant| return .{ .until = instant };
    return if (every_window_waits) .until_answered else .released;
}

/// Input waits for an awaited answer, so a flood of moves merges in the inbox
/// instead of drawing frames the display never shows.
pub fn pollWantedAt(now: zui.Instant, open_windows: []const WindowFacts) ?zui.Instant {
    var changed_since_poll = false;
    for (open_windows) |window| {
        if (window.awaits_poll_at_once) return now;
        if (window.changed_since_poll) changed_since_poll = true;
    }
    if (!changed_since_poll) return null;
    return switch (frameHold(now, open_windows)) {
        .until => |release_at| release_at,
        .released, .until_answered => now,
    };
}

pub const FrameDue = union(enum) {
    at_once,
    at: zui.Instant,
    on_event,

    pub fn of(next: zui.NextFrame, now: zui.Instant, open_windows: []const WindowFacts, next_refresh: ?zui.Instant) FrameDue {
        switch (next) {
            .on_event => return .on_event,
            .at => |instant| return .{ .at = instant },
            .immediately, .next_display_frame => {},
        }
        if (frameHold(now, open_windows) != .released) return .{ .at = now };
        if (next == .immediately) return .at_once;
        return if (next_refresh) |instant| .{ .at = instant } else .at_once;
    }
};

pub const Decision = union(enum) {
    end_wait,
    /// Null waits for an event.
    wake_at: ?zui.Instant,
};

pub fn decide(now: zui.Instant, open_windows: []const WindowFacts, frame_due: FrameDue) Decision {
    const poll_at = pollWantedAt(now, open_windows);
    if (poll_at) |instant| if (!now.isBefore(instant)) return .end_wait;
    const due_at = switch (frame_due) {
        .at_once => return .end_wait,
        .on_event => return .{ .wake_at = poll_at },
        .at => |instant| instant,
    };
    const frame_wake_at: ?zui.Instant = switch (frameHold(now, open_windows)) {
        .released => if (now.isBefore(due_at)) due_at else return .end_wait,
        .until => |release_at| release_at,
        .until_answered => null,
    };
    return .{ .wake_at = earlier(frame_wake_at, poll_at) };
}

pub const WaitStep = union(enum) {
    end_wait,
    /// Null waits for an event.
    wait_ns: ?u64,
};

/// One turn of a host's wait: `other_deadline` is the soonest of the host's own timers.
pub fn waitStep(now: zui.Instant, open_windows: []const WindowFacts, frame_due: FrameDue, other_deadline: ?zui.Instant) WaitStep {
    const pacing_wake_at = switch (decide(now, open_windows, frame_due)) {
        .end_wait => return .end_wait,
        .wake_at => |instant| instant,
    };
    const wake_at = earlier(pacing_wake_at, other_deadline) orelse return .{ .wait_ns = null };
    return .{ .wait_ns = wake_at.nanoseconds -| now.nanoseconds };
}

/// Without the poll after a close or a terminate request, a wait would never end: a hidden
/// window's frames are held until the display answers one.
pub fn awaitsPollAtOnce(window: anytype) bool {
    return window.in_use and (window.closed or window.terminate_delivered);
}

pub fn factsOf(window: anytype) WindowFacts {
    const io = window.host.io;
    window.frame_lock.lockUncancelable(io);
    defer window.frame_lock.unlock(io);
    return .{
        .awaits_poll_at_once = awaitsPollAtOnce(window),
        .changed_since_poll = window.changed_since_poll,
        .held_until = window.frame_answers.heldUntil(),
    };
}

pub fn takesFrame(window: anytype, now: zui.Instant) bool {
    if (awaitsPollAtOnce(window)) return true;
    const io = window.host.io;
    window.frame_lock.lockUncancelable(io);
    defer window.frame_lock.unlock(io);
    return window.frame_answers.takesFrame(now, window.changed_since_poll);
}

/// Gathered once per turn of a wait, and again only after events are dispatched.
pub fn OpenWindowFacts(comptime max_windows: usize) type {
    return struct {
        buffer: [max_windows]WindowFacts = undefined,
        open_count: usize = 0,

        pub fn gather(self: *@This(), windows: anytype) []const WindowFacts {
            self.open_count = 0;
            for (windows) |*window| if (window.in_use) {
                self.buffer[self.open_count] = factsOf(window);
                self.open_count += 1;
            };
            return self.open();
        }

        pub fn open(self: *const @This()) []const WindowFacts {
            return self.buffer[0..self.open_count];
        }
    };
}

pub fn soonestRefreshAfter(windows: anytype, instant: zui.Instant) ?zui.Instant {
    var soonest: ?zui.Instant = null;
    for (windows) |*window| if (window.in_use) {
        soonest = earlier(soonest, window.nextRefreshAfter(instant));
    };
    return soonest;
}

pub fn nextRefreshAfter(last_shown: RefreshTiming, instant: zui.Instant) ?zui.Instant {
    if (last_shown.refresh_ns == 0) return null;
    // A compositor may report a frame shown slightly ahead of now.
    const refresh_taken = instant.isBefore(last_shown.refresh_at);
    return last_shown.nextRefreshAfter(if (refresh_taken) last_shown.refresh_at else instant);
}

const testing = std.testing;

fn atMilliseconds(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

const now_in_tests = atMilliseconds(1000);
const unheld: WindowFacts = .{};
const held: WindowFacts = .{ .held_until = atMilliseconds(1060) };
const overdue: WindowFacts = .{ .held_until = atMilliseconds(1000) };

fn withInput(window: WindowFacts) WindowFacts {
    var with_input = window;
    with_input.changed_since_poll = true;
    return with_input;
}

fn expectDecision(expected: Decision, open_windows: []const WindowFacts, frame_due: FrameDue) !void {
    try testing.expectEqual(expected, decide(now_in_tests, open_windows, frame_due));
}

test "a window takes every frame until one is answered, then none while an answer is awaited, and only for input once it is overdue" {
    var answers: FrameAnswers = .{};
    answers.presented(atMilliseconds(900));
    try testing.expectEqual(null, answers.heldUntil());
    try testing.expect(answers.takesFrame(atMilliseconds(901), false));

    answers.answered();
    try testing.expectEqual(null, answers.heldUntil());
    try testing.expect(answers.takesFrame(atMilliseconds(902), false));

    answers.presented(atMilliseconds(910));
    answers.presented(atMilliseconds(950));
    try testing.expectEqual(atMilliseconds(1010), answers.heldUntil());
    try testing.expect(!answers.takesFrame(atMilliseconds(1009), true));
    try testing.expect(!answers.takesFrame(atMilliseconds(1010), false));
    try testing.expect(answers.takesFrame(atMilliseconds(1010), true));

    answers.answered();
    try testing.expect(answers.takesFrame(atMilliseconds(1011), false));
}

test "a frame is held for an awaited answer, for an overdue one only while every window's is, and never with no window open" {
    try testing.expectEqual(FrameHold.released, frameHold(now_in_tests, &.{}));
    try testing.expectEqual(FrameHold.released, frameHold(now_in_tests, &.{unheld}));
    try testing.expectEqual(FrameHold{ .until = atMilliseconds(1060) }, frameHold(now_in_tests, &.{held}));
    try testing.expectEqual(FrameHold.until_answered, frameHold(now_in_tests, &.{overdue}));
}

test "a hidden window holds no frame of a shown one, whose own answer still does" {
    const hidden = overdue;
    try testing.expectEqual(FrameHold.released, frameHold(now_in_tests, &.{ hidden, unheld }));
    try testing.expectEqual(FrameHold{ .until = atMilliseconds(1060) }, frameHold(now_in_tests, &.{ hidden, held }));
    try testing.expectEqual(FrameHold.until_answered, frameHold(now_in_tests, &.{ hidden, hidden }));

    const held_for_less: WindowFacts = .{ .held_until = atMilliseconds(1030) };
    try testing.expectEqual(FrameHold{ .until = atMilliseconds(1030) }, frameHold(now_in_tests, &.{ held, held_for_less }));
}

test "input wants a poll at once while released or overdue, and at the release while held" {
    try testing.expectEqual(null, pollWantedAt(now_in_tests, &.{}));
    try testing.expectEqual(null, pollWantedAt(now_in_tests, &.{ unheld, held, overdue }));
    try testing.expectEqual(now_in_tests, pollWantedAt(now_in_tests, &.{withInput(unheld)}));
    try testing.expectEqual(now_in_tests, pollWantedAt(now_in_tests, &.{withInput(overdue)}));
    try testing.expectEqual(atMilliseconds(1060), pollWantedAt(now_in_tests, &.{withInput(held)}));
    try testing.expectEqual(atMilliseconds(1060), pollWantedAt(now_in_tests, &.{ withInput(unheld), held }));

    try expectDecision(.end_wait, &.{withInput(unheld)}, .on_event);
    try expectDecision(.end_wait, &.{withInput(overdue)}, .on_event);
    try expectDecision(.{ .wake_at = atMilliseconds(1060) }, &.{withInput(held)}, .on_event);
}

test "a close or a terminate request ends a wait at once, though another window's frame is held" {
    const closed: WindowFacts = .{ .awaits_poll_at_once = true };
    try testing.expectEqual(now_in_tests, pollWantedAt(now_in_tests, &.{ held, closed }));
    try expectDecision(.end_wait, &.{ held, closed }, .on_event);
    try expectDecision(.end_wait, &.{ held, closed }, .{ .at = atMilliseconds(2000) });
}

test "an immediate frame is due at once unless it is held, and then once it is released" {
    try testing.expectEqual(FrameDue.at_once, FrameDue.of(.immediately, now_in_tests, &.{}, null));
    try testing.expectEqual(FrameDue.at_once, FrameDue.of(.immediately, now_in_tests, &.{unheld}, atMilliseconds(1010)));
    try testing.expectEqual(FrameDue{ .at = now_in_tests }, FrameDue.of(.immediately, now_in_tests, &.{held}, atMilliseconds(1010)));
    try testing.expectEqual(FrameDue{ .at = now_in_tests }, FrameDue.of(.immediately, now_in_tests, &.{overdue}, null));

    try expectDecision(.{ .wake_at = atMilliseconds(1060) }, &.{held}, .{ .at = now_in_tests });
    try expectDecision(.{ .wake_at = null }, &.{overdue}, .{ .at = now_in_tests });
    try expectDecision(.end_wait, &.{unheld}, .{ .at = now_in_tests });
}

test "the next display frame is due at the predicted refresh, at once without one, and once released while held" {
    try testing.expectEqual(FrameDue.at_once, FrameDue.of(.next_display_frame, now_in_tests, &.{}, null));
    try testing.expectEqual(FrameDue.at_once, FrameDue.of(.next_display_frame, now_in_tests, &.{unheld}, null));
    try testing.expectEqual(FrameDue{ .at = atMilliseconds(1010) }, FrameDue.of(.next_display_frame, now_in_tests, &.{unheld}, atMilliseconds(1010)));
    try testing.expectEqual(FrameDue{ .at = now_in_tests }, FrameDue.of(.next_display_frame, now_in_tests, &.{held}, atMilliseconds(1010)));
    try testing.expectEqual(FrameDue{ .at = now_in_tests }, FrameDue.of(.next_display_frame, now_in_tests, &.{overdue}, null));
}

test "a frame at an instant ends the wait once it has come and nothing holds it" {
    const later = atMilliseconds(1200);
    try testing.expectEqual(FrameDue{ .at = later }, FrameDue.of(.{ .at = later }, now_in_tests, &.{held}, null));
    try expectDecision(.{ .wake_at = later }, &.{}, .{ .at = later });
    try expectDecision(.{ .wake_at = later }, &.{unheld}, .{ .at = later });
    try expectDecision(.{ .wake_at = atMilliseconds(1060) }, &.{held}, .{ .at = later });
    try expectDecision(.{ .wake_at = null }, &.{overdue}, .{ .at = later });
    try expectDecision(.end_wait, &.{}, .{ .at = atMilliseconds(999) });
}

test "a wait for an event wakes for no frame" {
    try testing.expectEqual(FrameDue.on_event, FrameDue.of(.on_event, now_in_tests, &.{unheld}, atMilliseconds(1010)));
    for ([_]WindowFacts{ unheld, held, overdue }) |window| try expectDecision(.{ .wake_at = null }, &.{window}, .on_event);
    try expectDecision(.{ .wake_at = null }, &.{}, .on_event);
}

test "waitStep ends the wait for a frame due, waits until a deadline sooner than the refresh, and without either waits for an event" {
    try testing.expectEqual(WaitStep.end_wait, waitStep(now_in_tests, &.{unheld}, .at_once, null));
    try testing.expectEqual(WaitStep.end_wait, waitStep(now_in_tests, &.{unheld}, .{ .at = atMilliseconds(999) }, atMilliseconds(1200)));

    const refresh = atMilliseconds(1016);
    try testing.expectEqual(WaitStep{ .wait_ns = 16 * std.time.ns_per_ms }, waitStep(now_in_tests, &.{unheld}, .{ .at = refresh }, null));
    try testing.expectEqual(WaitStep{ .wait_ns = 5 * std.time.ns_per_ms }, waitStep(now_in_tests, &.{unheld}, .{ .at = refresh }, atMilliseconds(1005)));
    try testing.expectEqual(WaitStep{ .wait_ns = 0 }, waitStep(now_in_tests, &.{unheld}, .{ .at = refresh }, atMilliseconds(990)));

    try testing.expectEqual(WaitStep{ .wait_ns = null }, waitStep(now_in_tests, &.{unheld}, .on_event, null));
    try testing.expectEqual(WaitStep{ .wait_ns = null }, waitStep(now_in_tests, &.{}, .on_event, null));
    try testing.expectEqual(WaitStep{ .wait_ns = 200 * std.time.ns_per_ms }, waitStep(now_in_tests, &.{held}, .on_event, atMilliseconds(1200)));
    try testing.expectEqual(WaitStep{ .wait_ns = 60 * std.time.ns_per_ms }, waitStep(now_in_tests, &.{withInput(held)}, .on_event, atMilliseconds(1200)));
}

test "the refresh that showed the last frame is never predicted, and an unknown refresh predicts nothing" {
    const refresh_ns = 10 * std.time.ns_per_ms;
    try testing.expectEqual(null, nextRefreshAfter(.{ .refresh_at = atMilliseconds(990), .refresh_ns = 0 }, now_in_tests));
    try testing.expectEqual(atMilliseconds(1005), nextRefreshAfter(.{ .refresh_at = atMilliseconds(975), .refresh_ns = refresh_ns }, now_in_tests));
    try testing.expectEqual(atMilliseconds(1011), nextRefreshAfter(.{ .refresh_at = atMilliseconds(1001), .refresh_ns = refresh_ns }, now_in_tests));
    const end_of_time: zui.Instant = .fromNanoseconds(std.math.maxInt(u64));
    try testing.expectEqual(end_of_time, nextRefreshAfter(.{ .refresh_at = end_of_time, .refresh_ns = refresh_ns }, now_in_tests));
}
