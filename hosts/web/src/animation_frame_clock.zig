const std = @import("std");
const zui = @import("zui");

/// A page's frame clock, kept from the timestamps of its animation frames.
/// The first animation frame that begins once a frame was presented shows it:
/// what the page draws during one frame reaches the screen with the next.
/// Any thread may call any method.
pub const AnimationFrameClock = struct {
    lock: std.atomic.Mutex = .unlocked,
    latest_animation_frame_at: ?zui.Instant = null,
    refresh_ns: u64 = 0,
    next_requested_at: ?zui.Instant = null,
    slower_display_evidence: ?SlowerDisplayEvidence = null,
    unanswered_frame: ?PresentedFrame = null,
    shown: ?zui.FrameShown = null,

    /// A frame unanswered for longer means the page shows nothing, as a covered
    /// page does. The clock is then ready only for input.
    pub const answer_expected_within_ns = 100 * std.time.ns_per_ms;
    /// 500 Hz. A shorter interval is two callbacks of the same frame.
    pub const shortest_refresh_ns = 2 * std.time.ns_per_ms;
    /// 20 Hz. A longer interval spans a hidden or throttled page.
    pub const longest_refresh_ns = 50 * std.time.ns_per_ms;

    /// So many promptly requested animation frames in a row, each as many
    /// refreshes after the last, are a slower display's, not missed ones.
    pub const late_frames_of_a_slower_display = 30;

    const SlowerDisplayEvidence = struct { refreshes_spanned: u64, late_frames: u32 };
    const PresentedFrame = struct { number: u64, at: zui.Instant };

    /// True while a presented frame still waits for an animation frame.
    pub fn animationFrame(self: *AnimationFrameClock, at: zui.Instant) bool {
        self.acquire();
        defer self.lock.unlock();
        self.measureRefresh(at);
        if (self.unanswered_frame) |presented| {
            if (!at.isBefore(presented.at)) {
                self.shown = .{ .frame = presented.number, .at = at };
                self.unanswered_frame = null;
            }
        }
        return self.unanswered_frame != null;
    }

    /// Call when the page asks for its next animation frame.
    pub fn requestingAnimationFrame(self: *AnimationFrameClock, at: zui.Instant) void {
        self.acquire();
        defer self.lock.unlock();
        if (self.next_requested_at == null) self.next_requested_at = at;
    }

    pub fn presenting(self: *AnimationFrameClock, number: u64, at: zui.Instant) void {
        self.acquire();
        defer self.lock.unlock();
        self.unanswered_frame = .{ .number = number, .at = at };
    }

    /// For a hidden page, which never answers it.
    pub fn forgetUnansweredFrame(self: *AnimationFrameClock) void {
        self.acquire();
        defer self.lock.unlock();
        self.unanswered_frame = null;
    }

    pub fn hasUnansweredFrame(self: *AnimationFrameClock) bool {
        self.acquire();
        defer self.lock.unlock();
        return self.unanswered_frame != null;
    }

    /// Null before the refresh has been measured.
    pub fn nextAnimationFrameAfter(self: *AnimationFrameClock, instant: zui.Instant) ?zui.Instant {
        self.acquire();
        defer self.lock.unlock();
        return self.nextAnimationFrameAfterLocked(instant);
    }

    /// Ready unless the last frame is unanswered. After
    /// `answer_expected_within_ns`, `input_waits` makes it ready too.
    pub fn read(self: *AnimationFrameClock, now: zui.Instant, input_waits: bool) zui.FrameClock {
        self.acquire();
        defer self.lock.unlock();
        const ready = if (self.unanswered_frame) |presented|
            input_waits and !now.isBefore(presented.at.addNanoseconds(answer_expected_within_ns))
        else
            true;
        return .{
            .ready = ready,
            .predicted = self.nextAnimationFrameAfterLocked(now),
            .refresh_ns = self.refresh_ns,
            .shown = self.shown,
        };
    }

    fn acquire(self: *AnimationFrameClock) void {
        while (!self.lock.tryLock()) std.atomic.spinLoopHint();
    }

    fn nextAnimationFrameAfterLocked(self: *const AnimationFrameClock, instant: zui.Instant) ?zui.Instant {
        const latest = self.latest_animation_frame_at orelse return null;
        if (self.refresh_ns == 0) return null;
        const refreshes_since = (instant.nanoseconds -| latest.nanoseconds) / self.refresh_ns;
        return latest.addNanoseconds((refreshes_since + 1) * self.refresh_ns);
    }

    /// An interval that is a whole number of the refresh, as frames the
    /// page missed make, averages in as one refresh, until a slower display
    /// explains it better; one that is not, as a move to another display
    /// makes, replaces it.
    fn measureRefresh(self: *AnimationFrameClock, at: zui.Instant) void {
        const latest = self.latest_animation_frame_at orelse {
            self.latest_animation_frame_at = at;
            return;
        };
        if (!latest.isBefore(at)) return;
        self.latest_animation_frame_at = at;
        const requested_at = self.next_requested_at;
        self.next_requested_at = null;
        const interval = at.nanoseconds - latest.nanoseconds;
        if (interval < shortest_refresh_ns or interval > longest_refresh_ns) return;
        if (self.refresh_ns == 0) {
            self.refresh_ns = interval;
            return;
        }
        const refreshes_spanned = @max(1, (interval + self.refresh_ns / 2) / self.refresh_ns);
        const per_refresh = interval / refreshes_spanned;
        const differs = if (per_refresh > self.refresh_ns) per_refresh - self.refresh_ns else self.refresh_ns - per_refresh;
        const requested_promptly = if (requested_at) |requested| requested.isBefore(latest.addNanoseconds(self.refresh_ns / 2)) else false;
        const whole_refreshes = differs <= self.refresh_ns / 8;
        if (!whole_refreshes or self.displayIsSlower(refreshes_spanned, requested_promptly)) {
            self.refresh_ns = interval;
            self.slower_display_evidence = null;
        } else {
            self.refresh_ns = (3 * self.refresh_ns + per_refresh) / 4;
        }
    }

    /// A frame requested late may have missed a refresh by that alone, so it
    /// tells nothing.
    fn displayIsSlower(self: *AnimationFrameClock, refreshes_spanned: u64, requested_promptly: bool) bool {
        if (refreshes_spanned == 1) {
            self.slower_display_evidence = null;
            return false;
        }
        if (!requested_promptly) return false;
        const late_frames_before = if (self.slower_display_evidence) |evidence|
            if (evidence.refreshes_spanned == refreshes_spanned) evidence.late_frames else 0
        else
            0;
        self.slower_display_evidence = .{ .refreshes_spanned = refreshes_spanned, .late_frames = late_frames_before + 1 };
        return late_frames_before + 1 >= late_frames_of_a_slower_display;
    }
};

const testing = std.testing;

fn atMilliseconds(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

test "the refresh is measured from the second animation frame and smoothed over the rest" {
    var clock: AnimationFrameClock = .{};
    _ = clock.animationFrame(atMilliseconds(1000));
    try testing.expectEqual(0, clock.read(atMilliseconds(1000), false).refresh_ns);
    try testing.expectEqual(null, clock.read(atMilliseconds(1001), false).predicted);

    _ = clock.animationFrame(.fromNanoseconds(1_000_000_000 + 16_000_000));
    try testing.expectEqual(16_000_000, clock.read(atMilliseconds(1017), false).refresh_ns);
    _ = clock.animationFrame(.fromNanoseconds(1_000_000_000 + 33_000_000));
    try testing.expectEqual(16_250_000, clock.read(atMilliseconds(1034), false).refresh_ns);
}

test "predicted is the first animation frame after now" {
    var clock: AnimationFrameClock = .{};
    _ = clock.animationFrame(atMilliseconds(1000));
    _ = clock.animationFrame(atMilliseconds(1010));
    try testing.expectEqual(atMilliseconds(1020), clock.read(atMilliseconds(1010), false).predicted.?);
    try testing.expectEqual(atMilliseconds(1020), clock.read(atMilliseconds(1015), false).predicted.?);
    try testing.expectEqual(atMilliseconds(1030), clock.read(atMilliseconds(1020), false).predicted.?);
    try testing.expectEqual(atMilliseconds(1020), clock.read(atMilliseconds(1009), false).predicted.?);
}

test "frames the page missed leave the refresh as it was, and a new display replaces it" {
    var clock: AnimationFrameClock = .{};
    for ([_]u64{ 1000, 1016, 1032, 1048 }) |at_ms| _ = clock.animationFrame(atMilliseconds(at_ms));
    try testing.expectEqual(16_000_000, clock.read(atMilliseconds(1049), false).refresh_ns);
    _ = clock.animationFrame(atMilliseconds(1112));
    try testing.expectEqual(16_000_000, clock.read(atMilliseconds(1113), false).refresh_ns);

    _ = clock.animationFrame(atMilliseconds(1119));
    try testing.expectEqual(7_000_000, clock.read(atMilliseconds(1120), false).refresh_ns);
}

test "a gap that spans a hidden page, and two callbacks of one frame, measure nothing" {
    var clock: AnimationFrameClock = .{};
    for ([_]u64{ 1000, 1016, 1032 }) |at_ms| _ = clock.animationFrame(atMilliseconds(at_ms));
    _ = clock.animationFrame(atMilliseconds(5000));
    _ = clock.animationFrame(atMilliseconds(5000));
    _ = clock.animationFrame(.fromNanoseconds(5_000_000_000 + 500_000));
    try testing.expectEqual(16_000_000, clock.read(atMilliseconds(5001), false).refresh_ns);
    try testing.expectEqual(zui.Instant.fromNanoseconds(5_016_500_000), clock.read(atMilliseconds(5001), false).predicted.?);
}

test "the animation frame after a frame was presented shows it, at its own start" {
    var clock: AnimationFrameClock = .{};
    _ = clock.animationFrame(atMilliseconds(1000));
    _ = clock.animationFrame(atMilliseconds(1016));
    clock.presenting(7, atMilliseconds(1020));
    try testing.expect(!clock.read(atMilliseconds(1021), false).ready);
    try testing.expectEqual(null, clock.read(atMilliseconds(1021), false).shown);

    try testing.expect(!clock.animationFrame(atMilliseconds(1032)));
    const clock_now = clock.read(atMilliseconds(1033), false);
    try testing.expect(clock_now.ready);
    try testing.expectEqual(zui.FrameShown{ .frame = 7, .at = atMilliseconds(1032) }, clock_now.shown.?);
}

test "a frame presented after an animation frame began waits for the next, however late the callback ran" {
    var clock: AnimationFrameClock = .{};
    _ = clock.animationFrame(atMilliseconds(1000));
    _ = clock.animationFrame(atMilliseconds(1016));
    clock.presenting(3, atMilliseconds(1040));
    try testing.expect(clock.animationFrame(atMilliseconds(1032)));
    try testing.expect(!clock.read(atMilliseconds(1041), false).ready);
    try testing.expect(!clock.animationFrame(atMilliseconds(1048)));
    try testing.expectEqual(3, clock.read(atMilliseconds(1049), false).shown.?.frame);
}

test "an answer overdue by a hundred milliseconds readies the clock for input alone" {
    var clock: AnimationFrameClock = .{};
    clock.presenting(1, atMilliseconds(1000));
    try testing.expect(!clock.read(atMilliseconds(1099), true).ready);
    try testing.expect(clock.read(atMilliseconds(1100), true).ready);
    try testing.expect(!clock.read(atMilliseconds(1100), false).ready);
    try testing.expect(!clock.read(atMilliseconds(5000), false).ready);
}

test "a forgotten frame is never shown, and the clock is ready" {
    var clock: AnimationFrameClock = .{};
    clock.presenting(1, atMilliseconds(1000));
    try testing.expect(clock.hasUnansweredFrame());
    clock.forgetUnansweredFrame();
    try testing.expect(!clock.hasUnansweredFrame());
    try testing.expect(clock.read(atMilliseconds(1001), false).ready);
    _ = clock.animationFrame(atMilliseconds(1016));
    try testing.expectEqual(null, clock.read(atMilliseconds(1017), false).shown);
}
