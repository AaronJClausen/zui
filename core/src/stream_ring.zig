const std = @import("std");

/// Which of a content stream's frames its producer draws and which its
/// renderer shows, by index: the frames themselves, pixels or textures, are
/// the renderer's. One producer thread and one renderer thread share it
/// without locks, and neither ever waits for the other: a call runs again
/// only when the other thread finished one meanwhile. The newest frame
/// finished is never drawn over, nor is one the renderer holds.
///
/// ```zig
/// // The producer's thread:
/// const drawing = ring.acquire() orelse return;
/// draw(&frames[drawing]);
/// ring.finish(drawing);
/// // The renderer's:
/// if (ring.holdNewest({}, zui.StreamRing.everyFrame)) |shown| {
///     defer ring.release(shown);
///     sample(&frames[shown]);
/// }
/// ```
pub const StreamRing = struct {
    pub const min_length = 2;
    pub const max_length = 16;

    length: u8,
    shared: std.atomic.Value(u32) = .init(@bitCast(Shared{})),
    /// The order the frames were finished in, wrapping. Written by the
    /// producer alone.
    finished_at: [max_length]std.atomic.Value(u32) = @splat(.init(0)),
    /// The producer's.
    finished_count: u32 = 0,
    /// The frames the producer has acquired and not finished; its alone.
    drawing: u16 = 0,

    const Shared = packed struct(u32) {
        finished: u16 = 0,
        held: u16 = 0,
    };

    pub fn init(length: u8) StreamRing {
        std.debug.assert(length >= min_length and length <= max_length);
        return .{ .length = length };
    }

    /// The oldest frame the producer may draw over; null when the rest are
    /// held, being drawn, or the newest.
    pub fn acquire(ring: *StreamRing) ?u8 {
        var seen = ring.shared.load(.acquire);
        while (true) {
            const shared: Shared = @bitCast(seen);
            const newest = ring.newestOf(shared.finished);
            var oldest: ?u8 = null;
            for (0..ring.length) |each| {
                const index: u8 = @intCast(each);
                if ((shared.held | ring.drawing) & bit(index) != 0 or index == newest) continue;
                if (oldest == null or ring.isNewer(oldest.?, index)) oldest = index;
            }
            const index = oldest orelse return null;
            var taken = shared;
            taken.finished &= ~bit(index);
            seen = ring.shared.cmpxchgWeak(seen, @bitCast(taken), .acq_rel, .acquire) orelse {
                ring.drawing |= bit(index);
                return index;
            };
        }
    }

    /// Makes `index`, a frame acquired, the newest; false, changing
    /// nothing, for one that is not being drawn.
    pub fn finish(ring: *StreamRing, index: u8) bool {
        if (!ring.isDrawing(index)) return false;
        ring.drawing &= ~bit(index);
        ring.finished_count +%= 1;
        ring.finished_at[index].store(ring.finished_count, .monotonic);
        _ = ring.shared.fetchOr(@bitCast(Shared{ .finished = bit(index) }), .acq_rel);
        return true;
    }

    /// Whether the producer, which alone may ask, has `index` to draw.
    pub fn isDrawing(ring: *const StreamRing, index: u8) bool {
        return index < ring.length and ring.drawing & bit(index) != 0;
    }

    /// The newest finished frame that `isReady` accepts, held from the
    /// producer until `release`; null when there is none. Each frame is
    /// held while `isReady` is asked of it, and one held before is not
    /// asked of again. A texture is ready once its producer's fence has
    /// passed, and a pixel buffer at once, as `everyFrame` says.
    pub fn holdNewest(ring: *StreamRing, context: anytype, comptime isReady: fn (@TypeOf(context), u8) bool) ?u8 {
        var not_ready: u16 = 0;
        var seen = ring.shared.load(.acquire);
        while (true) {
            const shared: Shared = @bitCast(seen);
            const index = ring.newestOf(shared.finished & ~not_ready) orelse return null;
            var holding = shared;
            holding.held |= bit(index);
            if (ring.shared.cmpxchgWeak(seen, @bitCast(holding), .acq_rel, .acquire)) |changed| {
                seen = changed;
                continue;
            }
            const was_held = shared.held & bit(index) != 0;
            if (was_held or isReady(context, index)) return index;
            ring.release(index);
            not_ready |= bit(index);
            seen = ring.shared.load(.acquire);
        }
    }

    pub fn everyFrame(_: void, _: u8) bool {
        return true;
    }

    /// Gives `index`, a frame held, back to the ring.
    pub fn release(ring: *StreamRing, index: u8) void {
        const held: u32 = @bitCast(Shared{ .held = bit(index) });
        _ = ring.shared.fetchAnd(~held, .release);
    }

    fn newestOf(ring: *const StreamRing, frames: u16) ?u8 {
        var newest: ?u8 = null;
        var left = frames;
        while (left != 0) : (left &= left - 1) {
            const index: u8 = @ctz(left);
            if (newest == null or ring.isNewer(index, newest.?)) newest = index;
        }
        return newest;
    }

    fn isNewer(ring: *const StreamRing, index: u8, other: u8) bool {
        const finished_after: i32 = @bitCast(ring.finishedAt(index) -% ring.finishedAt(other));
        return finished_after > 0;
    }

    fn finishedAt(ring: *const StreamRing, index: u8) u32 {
        return ring.finished_at[index].load(.monotonic);
    }

    fn bit(index: u8) u16 {
        return @as(u16, 1) << @intCast(index);
    }
};

const testing = std.testing;

test "a stream ring hands out its oldest frame, and never the newest, a held one or one being drawn" {
    var ring: StreamRing = .init(3);
    try testing.expectEqual(null, ring.holdNewest({}, StreamRing.everyFrame));
    const first = ring.acquire().?;
    try testing.expect(ring.finish(first));
    const second = ring.acquire().?;
    try testing.expect(second != first);
    try testing.expectEqual(first, ring.holdNewest({}, StreamRing.everyFrame));
    try testing.expect(ring.finish(second));
    const third = ring.acquire().?;
    try testing.expect(third != first and third != second);
    try testing.expectEqual(null, ring.acquire());
    ring.release(first);
    try testing.expectEqual(first, ring.acquire());
    try testing.expect(ring.finish(third));
    try testing.expect(!ring.finish(third));
    try testing.expectEqual(third, ring.holdNewest({}, StreamRing.everyFrame));
}

test "a stream ring of two draws into the frame that is not shown, once it is not held" {
    var ring: StreamRing = .init(2);
    const first = ring.acquire().?;
    _ = ring.finish(first);
    const held = ring.holdNewest({}, StreamRing.everyFrame).?;
    const second = ring.acquire().?;
    _ = ring.finish(second);
    try testing.expectEqual(null, ring.acquire());
    ring.release(held);
    try testing.expectEqual(first, ring.acquire());
}

test "a stream ring knows its newest frame as its count of frames wraps" {
    var ring: StreamRing = .init(3);
    ring.finished_count = std.math.maxInt(u32) - 2;
    for (&ring.finished_at) |*finished_at| finished_at.* = .init(ring.finished_count);
    for (0..8) |_| {
        const drawn = ring.acquire().?;
        _ = ring.finish(drawn);
        const shown = ring.holdNewest({}, StreamRing.everyFrame).?;
        try testing.expectEqual(drawn, shown);
        ring.release(shown);
    }
}

test "a stream ring shows the newest frame that is ready" {
    const Fence = struct {
        ring: *StreamRing,
        passed: u32,
        fn isReady(fence: @This(), index: u8) bool {
            return fence.ring.finishedAt(index) <= fence.passed;
        }
    };
    var ring: StreamRing = .init(4);
    var drawn: [3]u8 = undefined;
    for (&drawn) |*index| {
        index.* = ring.acquire().?;
        _ = ring.finish(index.*);
    }
    try testing.expectEqual(null, ring.holdNewest(Fence{ .ring = &ring, .passed = 0 }, Fence.isReady));
    try testing.expectEqual(drawn[1], ring.holdNewest(Fence{ .ring = &ring, .passed = 2 }, Fence.isReady));
}

test "a stream ring shared by two threads never shows a frame being drawn, nor an older one than before" {
    if (@import("builtin").single_threaded) return error.SkipZigTest;
    const frame_count = 20_000;
    const Shared = struct {
        ring: StreamRing = .init(3),
        frames: [3][8]u64 = @splat(@splat(0)),

        fn produce(shared: *@This()) void {
            var number: u64 = 0;
            while (number < frame_count) {
                const index = shared.ring.acquire() orelse continue;
                number += 1;
                @memset(&shared.frames[index], number);
                _ = shared.ring.finish(index);
            }
        }
    };
    var shared: Shared = .{};
    const producer = try std.Thread.spawn(.{}, Shared.produce, .{&shared});
    var last_shown: u64 = 0;
    var torn = false;
    var went_back = false;
    while (last_shown < frame_count) {
        const index = shared.ring.holdNewest({}, StreamRing.everyFrame) orelse continue;
        defer shared.ring.release(index);
        const frame = shared.frames[index];
        for (frame) |word| torn = torn or word != frame[0];
        went_back = went_back or frame[0] < last_shown;
        last_shown = @max(last_shown, frame[0]);
    }
    producer.join();
    try testing.expect(!torn);
    try testing.expect(!went_back);
}
