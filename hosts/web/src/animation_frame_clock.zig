const std = @import("std");
const zui = @import("zui");

/// A page's frame clock, kept from the timestamps of its animation
/// frames, which the browser gives at the start of each of the display's
/// frames. A frame is shown by the first animation frame whose timestamp
/// is not before the instant it was presented: what the page draws after
/// one frame began reaches the screen with the next.
///
/// Every call may come from any thread.
pub const AnimationFrameClock = struct {
    lock: std.atomic.Mutex = .unlocked,
    latest_animation_frame_at: ?zui.Instant = null,
    refresh_ns: u64 = 0,
    unanswered_frame: ?PresentedFrame = null,
    shown: ?zui.FrameShown = null,

    /// How long a frame may go unanswered before the page is taken to show
    /// nothing, as a covered page does, and takes frames only for input.
    pub const answer_expected_within_ns = 100 * std.time.ns_per_ms;
    /// The shortest interval between animation frames taken for a display's
    /// refresh, 500 Hz; a shorter one is two callbacks of the same frame.
    pub const shortest_refresh_ns = 2 * std.time.ns_per_ms;
    /// The longest, 20 Hz; a longer one spans a page that was hidden or
    /// throttled, not a refresh.
    pub const longest_refresh_ns = 50 * std.time.ns_per_ms;

    const PresentedFrame = struct { number: u64, at: zui.Instant };

    /// An animation frame began at `at`. It measures the refresh from the
    /// frames before, and reports shown the frame presented before it
    /// began. True while a frame is still waiting for one.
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

    /// Frame `number` is presented at `at`; the next animation frame to
    /// begin after `at` shows it.
    pub fn presenting(self: *AnimationFrameClock, number: u64, at: zui.Instant) void {
        self.acquire();
        defer self.lock.unlock();
        self.unanswered_frame = .{ .number = number, .at = at };
    }

    /// Forgets the frame waiting for an animation frame, as a hidden page,
    /// which shows none, never answers it.
    pub fn forgetUnansweredFrame(self: *AnimationFrameClock) void {
        self.acquire();
        defer self.lock.unlock();
        self.unanswered_frame = null;
    }

    /// Whether a frame has been presented that no animation frame has
    /// answered.
    pub fn hasUnansweredFrame(self: *AnimationFrameClock) bool {
        self.acquire();
        defer self.lock.unlock();
        return self.unanswered_frame != null;
    }

    /// The first animation frame after `instant`, or null before the
    /// refresh has been measured.
    pub fn nextAnimationFrameAfter(self: *AnimationFrameClock, instant: zui.Instant) ?zui.Instant {
        self.acquire();
        defer self.lock.unlock();
        return self.nextAnimationFrameAfterLocked(instant);
    }

    /// The clock as `zui.FrameClock` reports it at `now`: ready unless the
    /// last frame is unanswered, or, once an answer is overdue, unless
    /// `input_waits`.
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
    /// page missed make, averages in as one refresh; one that is not, as a
    /// move to another display makes, replaces it.
    fn measureRefresh(self: *AnimationFrameClock, at: zui.Instant) void {
        const latest = self.latest_animation_frame_at orelse {
            self.latest_animation_frame_at = at;
            return;
        };
        if (!latest.isBefore(at)) return;
        self.latest_animation_frame_at = at;
        const interval = at.nanoseconds - latest.nanoseconds;
        if (interval < shortest_refresh_ns or interval > longest_refresh_ns) return;
        if (self.refresh_ns == 0) {
            self.refresh_ns = interval;
            return;
        }
        const refreshes_spanned = @max(1, (interval + self.refresh_ns / 2) / self.refresh_ns);
        const per_refresh = interval / refreshes_spanned;
        const differs = if (per_refresh > self.refresh_ns) per_refresh - self.refresh_ns else self.refresh_ns - per_refresh;
        self.refresh_ns = if (differs <= self.refresh_ns / 8) (3 * self.refresh_ns + per_refresh) / 4 else interval;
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
