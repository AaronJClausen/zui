const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");

/// A content stream's textures, which a producer on another thread draws
/// into in turn with the graphics API itself. The renderer holds the
/// newest one the producer's fence says is finished, until a newer one is
/// and a fence of the renderer's own reaches the value its last frame with
/// it signals, and no texture held is lent. Neither side waits for the
/// other.
///
/// ```zig
/// // The producer's thread:
/// const frame = ring.acquire() orelse return;
/// draw(frame.texture); // its last submission signals frame.fence at frame.value
/// _ = ring.finish(frame);
/// // The renderer's:
/// ring.releaseThrough(backend.zuiFenceCompleted(frames));
/// if (ring.holdNewest(backend, isFinished, this_frame)) |shown| sample(ring.textures[shown]);
/// ```
pub const TextureRing = struct {
    order: zui.StreamRing,
    /// Reached at a frame's value once its producer has drawn it.
    fence: contract.Fence,
    textures: [max_length]contract.Texture,
    /// Each texture as the API's object.
    native_textures: [max_length]u64 = @splat(0),
    /// The fence as the API's object, or 0 where the producer makes one for
    /// each frame, as OpenGL's does.
    native_fence: u64 = 0,
    /// The fence's value that marks each texture finished.
    finished_at: [max_length]u64 = @splat(0),
    /// What the producer signalled each texture with.
    producer_fences: [max_length]u64 = @splat(0),
    /// The producer's.
    next_value: u64 = 1,
    /// The renderer's: the value of its own fence each texture held is held
    /// until, or 0.
    held_until: [max_length]u64 = @splat(0),
    /// The renderer's: the texture last held, kept while the newer ones are
    /// unfinished.
    shown: ?u8 = null,
    /// A texture newer than the one last held was not finished yet.
    newer_is_unfinished: bool = false,

    pub const max_length = zui.StreamRing.max_length;

    pub fn init(textures: []const contract.Texture, fence: contract.Fence) TextureRing {
        var ring: TextureRing = .{ .order = .init(@intCast(textures.len)), .fence = fence, .textures = undefined };
        @memcpy(ring.textures[0..textures.len], textures);
        return ring;
    }

    /// The oldest texture the producer may draw into, and what its last
    /// submission signals; null when the rest are held, being drawn or the
    /// newest. A producer submits in the order it acquired. On OpenGL
    /// `fence` is a sync object the producer made for an earlier frame,
    /// which it deletes, or 0.
    pub fn acquire(ring: *TextureRing) ?zui.NativeStreamTexture {
        const index = ring.order.acquire() orelse return null;
        const value = ring.next_value;
        ring.next_value += 1;
        ring.finished_at[index] = value;
        const unused_sync = ring.producer_fences[index];
        ring.producer_fences[index] = 0;
        return .{ .texture = ring.native_textures[index], .fence = if (ring.native_fence != 0) ring.native_fence else unused_sync, .value = value };
    }

    /// Makes `frame`, acquired, the newest, which is shown once its fence
    /// says so; its index, or null for one that is not being drawn. On
    /// OpenGL `frame.fence` is the sync object made after its last draw.
    pub fn finish(ring: *TextureRing, frame: zui.NativeStreamTexture) ?u8 {
        const index = ring.indexBeingDrawn(frame.value) orelse return null;
        ring.producer_fences[index] = frame.fence;
        return if (ring.order.finish(index)) index else null;
    }

    /// The texture the producer was lent at `value`; null when it has
    /// finished it.
    pub fn indexBeingDrawn(ring: *const TextureRing, value: u64) ?u8 {
        for (0..ring.order.length) |each| {
            const index: u8 = @intCast(each);
            if (ring.order.isDrawing(index) and ring.finished_at[index] == value) return index;
        }
        return null;
    }

    /// The newest texture `isFinished` accepts, given its fence's value and
    /// what its producer signalled it with, held until the renderer's own
    /// fence reaches `until`; null when there is none.
    pub fn holdNewest(ring: *TextureRing, context: anytype, comptime isFinished: fn (@TypeOf(context), contract.FenceValue, u64) bool, until: u64) ?u8 {
        const Candidate = struct {
            ring: *TextureRing,
            context: @TypeOf(context),

            fn isReady(candidate: @This(), index: u8) bool {
                const asked = candidate.ring;
                if (isFinished(candidate.context, .{ .fence = asked.fence, .value = asked.finished_at[index] }, asked.producer_fences[index])) {
                    asked.producer_fences[index] = 0;
                    return true;
                }
                asked.newer_is_unfinished = true;
                return false;
            }
        };
        ring.newer_is_unfinished = false;
        const index = ring.order.holdNewest(Candidate{ .ring = ring, .context = context }, Candidate.isReady) orelse return null;
        ring.held_until[index] = until;
        ring.shown = index;
        return index;
    }

    /// Holds what was held until `value` until `later` instead, for passes
    /// executed again.
    pub fn extendHold(ring: *TextureRing, value: u64, later: u64) void {
        for (&ring.held_until) |*until| if (until.* == value) {
            until.* = later;
        };
    }

    /// Whether the producer waits for `releaseThrough` to draw again.
    pub fn everyTextureIsHeld(ring: *const TextureRing) bool {
        return std.mem.indexOfScalar(u64, ring.held_until[0..ring.order.length], 0) == null;
    }

    /// Gives back each texture but the one shown that was held until
    /// `completed`, the value the renderer's own fence has reached, or
    /// before.
    pub fn releaseThrough(ring: *TextureRing, completed: u64) void {
        for (ring.held_until[0..ring.order.length], 0..) |*until, each| {
            const index: u8 = @intCast(each);
            if (until.* == 0 or until.* > completed or index == ring.shown) continue;
            until.* = 0;
            ring.order.release(index);
        }
    }
};

const testing = std.testing;

const Signalled = struct {
    completed: u64,

    fn isFinished(signalled: Signalled, signal: contract.FenceValue, _: u64) bool {
        return signal.value <= signalled.completed;
    }
};

test "a ring of textures shows the newest finished one and never lends one a frame in flight samples" {
    var ring: TextureRing = .init(&.{ @enumFromInt(10), @enumFromInt(11), @enumFromInt(12) }, @enumFromInt(0));
    const first = ring.acquire().?;
    const second = ring.acquire().?;
    try testing.expectEqual(1, first.value);
    const first_index = ring.finish(first).?;
    const second_index = ring.finish(second).?;
    try testing.expectEqual(null, ring.finish(second));
    try testing.expectEqual(null, ring.holdNewest(Signalled{ .completed = 0 }, Signalled.isFinished, 1));
    try testing.expectEqual(first_index, ring.holdNewest(Signalled{ .completed = 1 }, Signalled.isFinished, 1));
    try testing.expect(ring.newer_is_unfinished);

    const third = ring.acquire().?;
    try testing.expectEqual(null, ring.acquire());
    try testing.expectEqual(second_index, ring.holdNewest(Signalled{ .completed = 2 }, Signalled.isFinished, 2));
    try testing.expect(!ring.newer_is_unfinished);
    _ = ring.finish(third);
    try testing.expectEqual(null, ring.acquire());
    ring.releaseThrough(0);
    try testing.expectEqual(null, ring.acquire());
    ring.releaseThrough(1);
    const fourth = ring.acquire().?;
    try testing.expectEqual(first_index, ring.indexBeingDrawn(fourth.value));
}

test "a texture shown by two frames is held until the later" {
    var ring: TextureRing = .init(&.{ @enumFromInt(0), @enumFromInt(1) }, @enumFromInt(0));
    const shown = ring.finish(ring.acquire().?).?;
    const everything: Signalled = .{ .completed = std.math.maxInt(u64) };
    try testing.expectEqual(shown, ring.holdNewest(everything, Signalled.isFinished, 1));
    try testing.expectEqual(shown, ring.holdNewest(everything, Signalled.isFinished, 2));
    const newer = ring.finish(ring.acquire().?).?;
    try testing.expect(!ring.everyTextureIsHeld());
    try testing.expectEqual(newer, ring.holdNewest(everything, Signalled.isFinished, 4));
    try testing.expect(ring.everyTextureIsHeld());
    ring.releaseThrough(1);
    try testing.expectEqual(null, ring.acquire());
    ring.extendHold(2, 3);
    ring.releaseThrough(2);
    try testing.expectEqual(null, ring.acquire());
    ring.releaseThrough(3);
    try testing.expect(ring.acquire() != null);
}

test "the texture shown stays the one shown while its producer's newer ones are unfinished" {
    var ring: TextureRing = .init(&.{ @enumFromInt(0), @enumFromInt(1), @enumFromInt(2), @enumFromInt(3) }, @enumFromInt(0));
    const shown = ring.finish(ring.acquire().?).?;
    try testing.expectEqual(shown, ring.holdNewest(Signalled{ .completed = 1 }, Signalled.isFinished, 1));
    for (2..20) |frame| {
        ring.releaseThrough(frame);
        _ = ring.finish(ring.acquire().?).?;
        try testing.expectEqual(shown, ring.holdNewest(Signalled{ .completed = 1 }, Signalled.isFinished, frame));
    }
}

test "an OpenGL producer is handed back the sync object no frame looked at, to delete" {
    var ring: TextureRing = .init(&.{ @enumFromInt(0), @enumFromInt(1) }, @enumFromInt(0));
    for ([_]u64{ 0, 0, 101, 102 }, 101..) |unused_sync, made_sync| {
        var frame = ring.acquire().?;
        try testing.expectEqual(unused_sync, frame.fence);
        frame.fence = made_sync;
        _ = ring.finish(frame).?;
    }
}
