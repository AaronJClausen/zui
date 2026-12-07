const std = @import("std");
const zui = @import("zui");

/// Long enough for a window that shows its frames to have one answered at
/// the slowest display's rate; one that takes longer is taken to be hidden.
pub const answer_expected_within_ns = 100 * std.time.ns_per_ms;

/// A display's clock: one of its refreshes, on the host's clock, and the
/// interval between them, which is not 0.
pub const RefreshTiming = struct {
    /// May lie ahead of now.
    refresh_at: zui.Instant,
    refresh_ns: u64,

    /// The first refresh strictly after `instant`.
    pub fn nextRefreshAfter(self: RefreshTiming, instant: zui.Instant) zui.Instant {
        const anchor = self.refresh_at.nanoseconds;
        if (instant.nanoseconds >= anchor) {
            const refreshes_since = (instant.nanoseconds - anchor) / self.refresh_ns;
            return self.refresh_at.addNanoseconds((refreshes_since + 1) * self.refresh_ns);
        }
        const whole_refreshes_ahead = (anchor - instant.nanoseconds - 1) / self.refresh_ns;
        return .fromNanoseconds(anchor - whole_refreshes_ahead * self.refresh_ns);
    }
};

/// The earlier of two instants, where null never comes.
pub fn earlier(first: ?zui.Instant, second: ?zui.Instant) ?zui.Instant {
    const one = first orelse return second;
    const other = second orelse return one;
    return if (other.isBefore(one)) other else one;
}

const testing = std.testing;

fn atMilliseconds(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

test "the next refresh is the first strictly after an instant, before the refresh reported as after it" {
    const every_10_ms: RefreshTiming = .{ .refresh_at = atMilliseconds(1000), .refresh_ns = 10 * std.time.ns_per_ms };
    try testing.expectEqual(atMilliseconds(1010), every_10_ms.nextRefreshAfter(atMilliseconds(1000)));
    try testing.expectEqual(atMilliseconds(1010), every_10_ms.nextRefreshAfter(atMilliseconds(1004)));
    try testing.expectEqual(atMilliseconds(1050), every_10_ms.nextRefreshAfter(atMilliseconds(1040)));
    try testing.expectEqual(atMilliseconds(1000), every_10_ms.nextRefreshAfter(atMilliseconds(995)));
    try testing.expectEqual(atMilliseconds(990), every_10_ms.nextRefreshAfter(atMilliseconds(980)));
    try testing.expectEqual(atMilliseconds(980), every_10_ms.nextRefreshAfter(atMilliseconds(979)));
}

test "the earlier of two instants is the only one there is, or null without any" {
    try testing.expectEqual(null, earlier(null, null));
    try testing.expectEqual(atMilliseconds(1), earlier(atMilliseconds(1), null));
    try testing.expectEqual(atMilliseconds(1), earlier(null, atMilliseconds(1)));
    try testing.expectEqual(atMilliseconds(1), earlier(atMilliseconds(2), atMilliseconds(1)));
    try testing.expectEqual(atMilliseconds(1), earlier(atMilliseconds(1), atMilliseconds(2)));
}
