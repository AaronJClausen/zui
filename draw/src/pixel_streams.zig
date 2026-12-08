const std = @import("std");
const zui = @import("zui");
const ProducerLink = @import("producer_link.zig").ProducerLink;
const reference = @import("reference.zig");
const target_side_limit = @import("scene_builder.zig").target_side_limit;

/// How many content streams are kept at once, and the pixels their rings
/// hold together, reserved at `init`: each stream takes its
/// `max_pixel_size` times its `ring`.
pub const StreamCapacities = struct {
    count: u16 = 8,
    texels: u32 = 1 << 20,
};

/// The content streams whose producers draw pixels on the processor, each
/// a ring of pixel buffers in memory reserved at `init`. Every call is the
/// submitting thread's but those of the `zui.StreamProducer`s it gives,
/// and no call waits for another thread.
///
/// ```zig
/// streams.beginFrame(surface.window, frame.commands(), frame.params);
/// defer streams.endFrame();
/// if (streams.frameOf(id)) |newest| sample(newest);
/// ```
pub const PixelStreams = struct {
    texels: [][4]u8,
    slots: []Slot,
    made: u32 = 0,

    const Slot = struct {
        /// Null for a slot free to make a stream in.
        id: ?zui.StreamId = null,
        ring: zui.StreamRing = .init(zui.StreamRing.min_length),
        max_pixel_size: [2]u32 = .{ 0, 0 },
        texels: [][4]u8 = &.{},
        /// The pixels of each frame its producer drew, from the top-left.
        drawn: [zui.StreamRing.max_length][2]u32 = @splat(.{ 0, 0 }),
        /// Which of the producer's frames each holds, counted from 1.
        ordinals: [zui.StreamRing.max_length]usize = @splat(0),
        link: ProducerLink = .{},
        held_frame: ?u8 = null,

        fn frameTexels(slot: *const Slot, index: u8) [][4]u8 {
            const frame_length = slot.texels.len / slot.ring.length;
            return slot.texels[index * frame_length ..][0..frame_length];
        }

        fn indexOf(slot: *const Slot, bytes: []const u8) ?u8 {
            for (0..slot.ring.length) |index| {
                if (@intFromPtr(slot.frameTexels(@intCast(index)).ptr) == @intFromPtr(bytes.ptr)) return @intCast(index);
            }
            return null;
        }
    };

    pub fn init(gpa: std.mem.Allocator, capacities: StreamCapacities) error{OutOfMemory}!PixelStreams {
        const texels = try gpa.alloc([4]u8, capacities.texels);
        errdefer gpa.free(texels);
        const slots = try gpa.alloc(Slot, capacities.count);
        @memset(slots, .{});
        return .{ .texels = texels, .slots = slots };
    }

    pub fn deinit(streams: *PixelStreams, gpa: std.mem.Allocator) void {
        gpa.free(streams.slots);
        gpa.free(streams.texels);
    }

    /// A stream for a `.cpu` producer of SDR pixels; `error.TooLarge` when
    /// its ring is more than all the texels reserved, and
    /// `error.OutOfMemory` when it is more than other streams leave.
    pub fn make(streams: *PixelStreams, options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
        if (options.ring < zui.StreamRing.min_length or options.ring > zui.StreamRing.max_length) return error.RingOutOfRange;
        if (options.producer != .cpu or options.format != .sdr) return error.Unsupported;
        const width, const height = options.max_pixel_size;
        if (width == 0 or height == 0) return error.Unsupported;
        if (width > target_side_limit or height > target_side_limit) return error.TooLarge;
        const texel_count = @as(u64, width) * height * options.ring;
        if (texel_count > streams.texels.len) return error.TooLarge;
        const slot = for (streams.slots) |*slot| {
            if (slot.id == null) break slot;
        } else return error.TooManyStreams;
        const texels = streams.firstFreeRun(@intCast(texel_count)) orelse return error.OutOfMemory;
        streams.made += 1;
        const id: zui.StreamId = @enumFromInt(streams.made);
        slot.* = .{
            .id = id,
            .ring = .init(options.ring),
            .max_pixel_size = options.max_pixel_size,
            .texels = texels,
            .link = .{ .waker = options.waker },
        };
        return .{ .id = id, .layer = .none };
    }

    /// Frees the stream's slot and pixels. Its producer's thread has made
    /// its last call.
    pub fn destroy(streams: *PixelStreams, id: zui.StreamId) void {
        const slot = streams.slotOf(id) orelse return;
        slot.* = .{};
    }

    /// The stream's producer, or `.none` for one destroyed or never made.
    pub fn producer(streams: *PixelStreams, id: zui.StreamId) zui.StreamProducer {
        const slot = streams.slotOf(id) orelse return .none;
        return .{ .context = slot, .calls = &producer_calls };
    }

    pub fn report(streams: *const PixelStreams, id: zui.StreamId) zui.StreamReport {
        const slot = streams.slotOf(id) orelse return .{ .path = .pixels_copied, .reason = .cpu_producer };
        return slot.link.report(.pixels_copied, .cpu_producer);
    }

    /// Publishes to each producer where `commands`, the frame about to be
    /// drawn into `window`, shows its stream, and holds the newest frame of
    /// each stream shown until `endFrame`.
    pub fn beginFrame(streams: *PixelStreams, window: zui.WindowId, commands: anytype, params: zui.FrameParams) void {
        for (streams.slots) |*slot| {
            const id = slot.id orelse continue;
            if (slot.link.placeIn(window, id, commands, params)) slot.held_frame = slot.ring.holdNewest({}, zui.StreamRing.everyFrame);
        }
    }

    pub fn endFrame(streams: *PixelStreams) void {
        for (streams.slots) |*slot| {
            if (slot.held_frame) |index| slot.ring.release(index);
            slot.held_frame = null;
        }
    }

    /// The part its producer drew of the frame held for the stream; null
    /// before its first is finished.
    pub fn frameOf(streams: *const PixelStreams, id: zui.StreamId) ?reference.Image {
        const slot = streams.slotOf(id) orelse return null;
        const index = slot.held_frame orelse return null;
        const width, const height = slot.drawn[index];
        if (width == 0 or height == 0) return null;
        return .{ .width = width, .height = height, .texels = slot.frameTexels(index), .texels_per_row = slot.max_pixel_size[0] };
    }

    /// Rows of a held frame to copy into a texture of the stream's
    /// `max_pixel_size`.
    pub const RowsToCopy = struct {
        /// The producer's frames counted from 1: a frame already copied has
        /// the ordinal it had.
        ordinal: usize,
        drawn: [2]u32,
        row_count: u32,
        /// Whole rows of `max_pixel_size[0]`, packed.
        texels: []const [4]u8,
    };

    /// The frame held for the stream, its last column and row repeated once
    /// past it where there is room, so a texture sampled between texels up
    /// to the frame's edge blends with nothing else; null before its first
    /// is finished.
    pub fn rowsToCopy(streams: *PixelStreams, id: zui.StreamId) ?RowsToCopy {
        const slot = streams.slotOf(id) orelse return null;
        const index = slot.held_frame orelse return null;
        const width, const height = slot.drawn[index];
        if (width == 0 or height == 0) return null;
        const stride = slot.max_pixel_size[0];
        const texels = slot.frameTexels(index);
        if (width < stride) for (0..height) |row| {
            texels[row * stride + width] = texels[row * stride + width - 1];
        };
        const repeats_last_row = height < slot.max_pixel_size[1];
        if (repeats_last_row) @memcpy(texels[height * stride ..][0..stride], texels[(height - 1) * stride ..][0..stride]);
        const row_count = height + @intFromBool(repeats_last_row);
        return .{ .ordinal = slot.ordinals[index], .drawn = .{ width, height }, .row_count = row_count, .texels = texels[0 .. row_count * stride] };
    }

    /// Its producer's link; null for a stream destroyed or never made.
    pub fn linkOf(streams: *PixelStreams, id: zui.StreamId) ?*ProducerLink {
        const slot = streams.slotOf(id) orelse return null;
        return &slot.link;
    }

    fn slotOf(streams: *const PixelStreams, id: zui.StreamId) ?*Slot {
        for (streams.slots) |*slot| if (slot.id == id) return slot;
        return null;
    }

    fn firstFreeRun(streams: *const PixelStreams, count: usize) ?[][4]u8 {
        if (streams.freeRunAt(0, count)) |run| return run;
        for (streams.slots) |*slot| {
            if (slot.id == null) continue;
            const after = (@intFromPtr(slot.texels.ptr) - @intFromPtr(streams.texels.ptr)) / @sizeOf([4]u8) + slot.texels.len;
            if (streams.freeRunAt(after, count)) |run| return run;
        }
        return null;
    }

    fn freeRunAt(streams: *const PixelStreams, first: usize, count: usize) ?[][4]u8 {
        if (count > streams.texels.len - first) return null;
        const run = streams.texels[first..][0..count];
        for (streams.slots) |*slot| {
            if (slot.id == null) continue;
            const taken_start = @intFromPtr(slot.texels.ptr);
            const taken_end = taken_start + slot.texels.len * @sizeOf([4]u8);
            const run_start = @intFromPtr(run.ptr);
            if (run_start < taken_end and taken_start < run_start + count * @sizeOf([4]u8)) return null;
        }
        return run;
    }

    const producer_calls: zui.StreamProducer.Calls = .{
        .placement = newestPlacement,
        .acquire = acquire,
        .finish = finish,
        .close = close,
    };

    fn newestPlacement(context: *anyopaque) ?zui.StreamPlacement {
        const slot: *Slot = @ptrCast(@alignCast(context));
        return slot.link.newestPlacement();
    }

    fn acquire(context: *anyopaque) ?zui.StreamFrame {
        const slot: *Slot = @ptrCast(@alignCast(context));
        if (slot.link.isClosed()) return null;
        const index = slot.ring.acquire() orelse {
            slot.link.acquireRefused();
            return null;
        };
        return .{ .pixels = .{ .bytes = std.mem.sliceAsBytes(slot.frameTexels(index)), .stride = slot.max_pixel_size[0] * @sizeOf([4]u8) } };
    }

    fn finish(context: *anyopaque, frame: zui.StreamFrame, drawn: [2]u32) void {
        const slot: *Slot = @ptrCast(@alignCast(context));
        if (frame != .pixels or slot.link.isClosed()) return;
        const index = slot.indexOf(frame.pixels.bytes) orelse return;
        if (!slot.ring.isDrawing(index)) return;
        slot.drawn[index] = .{ @min(drawn[0], slot.max_pixel_size[0]), @min(drawn[1], slot.max_pixel_size[1]) };
        slot.ordinals[index] = slot.link.frames_finished.load(.monotonic) + 1;
        _ = slot.ring.finish(index);
        slot.link.frameFinished();
    }

    fn close(context: *anyopaque) void {
        const slot: *Slot = @ptrCast(@alignCast(context));
        slot.link.close();
    }
};
