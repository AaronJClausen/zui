const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");

const max_ring_length = zui.StreamRing.max_length;
const bytes_per_texel = 4;

/// The content streams a renderer keeps at once, whose memory it reserves
/// at `init`.
///
/// ```zig
/// const Renderer = zui_gpu_renderer.Renderer(.{ .backends = zui_gpu_renderer.default_backends, .streams = .{ .on_device = 2 } });
/// ```
pub const StreamCapacities = struct {
    /// Streams of `.cpu` producers, each finished frame copied into a
    /// texture within `Options.staging_bytes`.
    copied: u16 = 8,
    /// The pixels of every ring of a `.cpu` producer together, 4 bytes
    /// each. The default holds one 1920 by 1080 stream with its ring of 4,
    /// which is 32 MiB of memory.
    copied_texels: u32 = 1 << 23,
    /// Streams of `.gpu` producers, which draw into textures on the
    /// renderer's device. With none, the backend makes no queue or context
    /// for producers.
    on_device: u16 = 0,
    /// Makes the pipelines that clear the window over a stream's layer
    /// below it, for a host that places layers; without them it stays as
    /// drawn.
    layers_below: bool = false,
};

/// A limit a refused stream passed.
pub const StreamLimit = enum {
    /// `StreamCapacities.copied_texels`, passed by the stream's width times
    /// its height times its ring.
    copied_texels,
    /// `Options.staging_bytes`, passed by one frame of the stream beside
    /// the scene's own uploads.
    staging_bytes,
    /// The longest side of a frame the drawing or the device allows, which
    /// no option changes.
    side_length,
};

/// Why `zuiMakeStream` returned `error.TooLarge`.
pub const StreamRefusal = struct {
    limit: StreamLimit,
    /// What the limit was.
    held: u64,
    /// The least the limit may be for the stream to fit.
    needed: u64,

    pub fn format(refusal: StreamRefusal, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("a stream passed `{t}`, which is {d}; {d} would fit it", .{ refusal.limit, refusal.held, refusal.needed });
    }
};

/// What staging memory leaves a stream's frame beside a scene's uploads.
pub const StagingBudget = struct {
    staging_bytes: u32,
    reserved_for_scene_bytes: u64,

    fn largestCopyBytes(budget: StagingBudget) u64 {
        return budget.staging_bytes -| budget.reserved_for_scene_bytes;
    }
};

/// A stream's newest finished frame, as a scene samples it.
pub const ShownFrame = struct {
    texture: zui_gpu.Texture,
    /// The part drawn, from 0 to 1 of the texture.
    drawn_part: [2]f32,

    fn of(texture: zui_gpu.Texture, drawn: [2]u32, texture_size: [2]u32) ShownFrame {
        return .{ .texture = texture, .drawn_part = .{
            @as(f32, @floatFromInt(drawn[0])) / @as(f32, @floatFromInt(texture_size[0])),
            @as(f32, @floatFromInt(drawn[1])) / @as(f32, @floatFromInt(texture_size[1])),
        } };
    }
};

/// The streams of a renderer on `Gpu`. Producers keep pointers into it, so
/// it stays where it was initialized.
pub fn Streams(comptime Gpu: type, comptime capacities: StreamCapacities) type {
    return struct {
        const Self = @This();

        pub const shares_textures = capacities.on_device > 0 and Gpu.can_share_within_device;
        pub const paths: zui.StreamPaths = if (shares_textures) .initMany(&.{ .texture_on_device, .pixels_copied }) else .initOne(.pixels_copied);
        pub const sharing: zui_gpu.SharingKinds = if (shares_textures) .initOne(.within_device) else .initEmpty();
        pub const texture_count = @as(u32, capacities.copied) + if (shares_textures) @as(u32, capacities.on_device) * max_ring_length else 0;
        /// A fence for each ring, and one for the frames.
        pub const fence_count = if (shares_textures) capacities.on_device + 1 else 0;

        const Copy = struct {
            id: ?zui.StreamId = null,
            /// Null after the device was made again, until the next copy.
            texture: ?zui_gpu.Texture = null,
            size: [2]u32 = .{ 0, 0 },
            drawn_size: [2]u32 = .{ 0, 0 },
            /// The producer's frame it holds, or 0.
            ordinal: usize = 0,
            last_copy_refused: bool = false,
        };

        const OnDevice = struct {
            id: ?zui.StreamId = null,
            link: zui_draw.ProducerLink = .{},
            ring: zui_gpu.TextureRing = undefined,
            size: [2]u32 = .{ 0, 0 },
            drawn_sizes: [max_ring_length][2]u32 = @splat(.{ 0, 0 }),
            sampled_index: ?u8 = null,
            placed_this_frame: bool = false,
            device_gone: bool = false,
        };

        pixels: zui_draw.PixelStreams = undefined,
        copies: [capacities.copied]Copy = @splat(.{}),
        on_device: if (shares_textures) [capacities.on_device]OnDevice else [0]OnDevice = @splat(.{}),
        made_on_device: u32 = 0,
        /// Reached at a frame's value once the GPU has drawn it.
        frame_fence: ?zui_gpu.Fence = null,
        frame_value: u64 = 0,
        waits: [capacities.on_device]zui_gpu.FenceValue = undefined,
        wait_count: u16 = 0,
        frame_signal: [1]zui_gpu.FenceValue = undefined,
        samples_shared_texture: bool = false,
        /// Copies left out for want of staging memory, each leaving its
        /// element as it was last drawn.
        copies_refused: u32 = 0,
        last_refusal: ?StreamRefusal = null,

        pub fn init(self: *Self, gpa: std.mem.Allocator) error{OutOfMemory}!void {
            self.* = .{ .pixels = try .init(gpa, .{ .count = capacities.copied, .texels = capacities.copied_texels }) };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.pixels.deinit(gpa);
        }

        pub fn deviceStarted(self: *Self, gpu: *Gpu) !void {
            if (!sharesNow(gpu)) return;
            self.frame_fence = try gpu.createFence();
            self.frame_value = 0;
        }

        /// Called before the backend starts again. Pixel streams go on; a
        /// stream whose textures went with the device gives its producer no
        /// frame and shows nothing.
        pub fn deviceGone(self: *Self) void {
            for (&self.copies) |*copy| {
                copy.texture = null;
                copy.ordinal = 0;
            }
            for (&self.on_device) |*stream| {
                stream.link.close();
                stream.device_gone = true;
                stream.sampled_index = null;
            }
            self.frame_fence = null;
        }

        fn sharesNow(gpu: *Gpu) bool {
            return shares_textures and gpu.capabilities().sharing.contains(.within_device);
        }

        pub fn make(self: *Self, gpu: *Gpu, options: zui.StreamOptions, staging: StagingBudget) zui.StreamError!zui.StreamHandle {
            if (gpu.lost()) return error.DeviceLost;
            if (options.producer == .gpu) return self.makeOnDevice(gpu, options);
            const made = self.pixels.make(options) catch |err| {
                if (err == error.TooLarge) self.last_refusal = pixelsRefusal(options);
                return err;
            };
            errdefer self.pixels.destroy(made.id);
            const frame_bytes = @as(u64, options.max_pixel_size[0]) * options.max_pixel_size[1] * bytes_per_texel;
            if (frame_bytes > staging.largestCopyBytes()) {
                self.last_refusal = .{ .limit = .staging_bytes, .held = staging.staging_bytes, .needed = frame_bytes + staging.reserved_for_scene_bytes };
                return error.TooLarge;
            }
            const copy = for (&self.copies) |*copy| {
                if (copy.id == null) break copy;
            } else return error.TooManyStreams;
            const texture = try self.makeTextureReporting(gpu, options.max_pixel_size, .initOne(.sampled));
            copy.* = .{ .id = made.id, .size = options.max_pixel_size, .texture = texture };
            return made;
        }

        fn makeOnDevice(self: *Self, gpu: *Gpu, options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            if (comptime !shares_textures) return error.Unsupported;
            if (options.ring < zui.StreamRing.min_length or options.ring > max_ring_length) return error.RingOutOfRange;
            if (options.format != .sdr or !sharesNow(gpu)) return error.Unsupported;
            const stream = for (&self.on_device) |*stream| {
                if (stream.id == null) break stream;
            } else return error.TooManyStreams;
            var textures: [max_ring_length]zui_gpu.Texture = undefined;
            var made_count: u8 = 0;
            errdefer for (textures[0..made_count]) |texture| gpu.destroyTexture(texture);
            while (made_count < options.ring) : (made_count += 1) textures[made_count] = try self.makeTextureReporting(gpu, options.max_pixel_size, .initMany(&.{ .sampled, .drawn_into }));
            const fence = gpu.createFence() catch |err| return streamError(err);

            self.made_on_device += 1;
            stream.* = .{
                .id = @enumFromInt(first_id_on_device + self.made_on_device),
                .link = .{ .waker = options.waker },
                .ring = .init(textures[0..options.ring], fence),
                .size = options.max_pixel_size,
            };
            stream.ring.native_fence = gpu.nativeFence(fence);
            for (textures[0..options.ring], stream.ring.native_textures[0..options.ring]) |texture, *native| native.* = gpu.nativeTexture(texture).texture;
            return .{ .id = stream.id.?, .layer = .none };
        }

        /// Past every id `zui_draw.PixelStreams` counts up to.
        const first_id_on_device = 1 << 31;

        fn pixelsRefusal(options: zui.StreamOptions) StreamRefusal {
            const longest_side = @max(options.max_pixel_size[0], options.max_pixel_size[1]);
            if (longest_side > zui_draw.target_side_limit) return .{ .limit = .side_length, .held = zui_draw.target_side_limit, .needed = longest_side };
            return .{ .limit = .copied_texels, .held = capacities.copied_texels, .needed = @as(u64, options.max_pixel_size[0]) * options.max_pixel_size[1] * options.ring };
        }

        fn makeTextureReporting(self: *Self, gpu: *Gpu, size: [2]u32, uses: zui_gpu.TextureUses) zui.StreamError!zui_gpu.Texture {
            return makeTexture(gpu, size, uses) catch |err| {
                if (err == error.TooLarge) self.last_refusal = .{ .limit = .side_length, .held = gpu.capabilities().max_texture_side, .needed = @max(size[0], size[1]) };
                return err;
            };
        }

        fn makeTexture(gpu: *Gpu, size: [2]u32, uses: zui_gpu.TextureUses) zui.StreamError!zui_gpu.Texture {
            if (size[0] == 0 or size[1] == 0) return error.Unsupported;
            const largest_side = gpu.capabilities().max_texture_side;
            if (size[0] > largest_side or size[1] > largest_side) return error.TooLarge;
            return gpu.createTexture(.{ .size = size, .format = .rgba8_unorm, .uses = uses }) catch |err| return streamError(err);
        }

        const CreateError = zui_gpu.ResourceError || error{CapacityExceeded};

        fn streamError(err: CreateError) zui.StreamError {
            return switch (err) {
                error.CapacityExceeded => error.TooManyStreams,
                error.OutOfMemory => error.OutOfMemory,
                error.Unsupported => error.Unsupported,
                error.DeviceLost => error.DeviceLost,
            };
        }

        pub fn destroy(self: *Self, gpu: *Gpu, id: zui.StreamId) void {
            self.pixels.destroy(id);
            for (&self.copies) |*copy| if (copy.id == id) {
                if (copy.texture) |texture| gpu.destroyTexture(texture);
                copy.* = .{};
            };
            if (comptime !shares_textures) return;
            const stream = self.onDevice(id) orelse return;
            if (!stream.device_gone) {
                const ring = &stream.ring;
                for (ring.producer_fences[0..ring.order.length], ring.finished_at[0..ring.order.length]) |producer_fence, value| {
                    if (producer_fence != 0 and ring.native_fence == 0) _ = gpu.producerFinished(.{ .fence = ring.fence, .value = value }, producer_fence);
                }
                for (ring.textures[0..ring.order.length]) |texture| gpu.destroyTexture(texture);
                gpu.destroyFence(ring.fence);
            }
            stream.* = .{};
        }

        pub fn producer(self: *Self, id: zui.StreamId) zui.StreamProducer {
            const stream = self.onDevice(id) orelse return self.pixels.producer(id);
            return .{ .context = stream, .calls = &on_device_calls };
        }

        pub fn report(self: *const Self, id: zui.StreamId) zui.StreamReport {
            for (&self.on_device) |*stream| if (stream.id == id) {
                var made = stream.link.report(.texture_on_device, .first);
                made.producer_lost = stream.device_gone;
                return made;
            };
            return self.pixels.report(id);
        }

        fn onDevice(self: *Self, id: zui.StreamId) ?*OnDevice {
            for (&self.on_device) |*stream| if (stream.id == id) return stream;
            return null;
        }

        /// Publishes each placement of the frame and holds each stream's
        /// newest finished frame.
        pub fn beginFrame(self: *Self, gpu: *Gpu, window: zui.WindowId, commands: anytype, params: zui.FrameParams) void {
            self.pixels.beginFrame(window, commands, params);
            self.wait_count = 0;
            self.samples_shared_texture = false;
            if (comptime !shares_textures) return;
            const frame_fence = self.frame_fence orelse return;
            const completed = gpu.fenceCompleted(frame_fence);
            const value = self.frame_value + 1;
            for (&self.on_device) |*stream| {
                const id = stream.id orelse continue;
                stream.sampled_index = null;
                stream.placed_this_frame = stream.link.placeIn(window, id, commands, params);
                if (stream.device_gone) continue;
                const ring = &stream.ring;
                ring.releaseThrough(completed);
                if (!stream.placed_this_frame) continue;
                const index = ring.holdNewest(gpu, Gpu.producerFinished, value) orelse continue;
                stream.sampled_index = index;
                self.samples_shared_texture = true;
                if (ring.native_fence == 0) continue;
                self.waits[self.wait_count] = .{ .fence = ring.fence, .value = ring.finished_at[index] };
                self.wait_count += 1;
            }
            if (!self.samples_shared_texture) return;
            self.frame_value = value;
            self.frame_signal[0] = .{ .fence = frame_fence, .value = value };
        }

        /// Copies each stream's held pixels that its texture does not have,
        /// within `spare_bytes` of staging memory; the bytes copied.
        pub fn copyNewestPixels(self: *Self, gpu: *Gpu, spare_bytes: u64) !usize {
            var copied: usize = 0;
            for (&self.copies) |*copy| {
                const id = copy.id orelse continue;
                const rows = self.pixels.rowsToCopy(id) orelse continue;
                if (rows.ordinal == copy.ordinal) continue;
                const bytes = std.mem.sliceAsBytes(rows.texels);
                if (copied + bytes.len > spare_bytes) {
                    self.copies_refused +%= 1;
                    if (!copy.last_copy_refused) self.pixels.linkOf(id).?.wakeAgain();
                    copy.last_copy_refused = true;
                    continue;
                }
                if (copy.texture == null) copy.texture = try makeTexture(gpu, copy.size, .initOne(.sampled));
                try gpu.writeTexture(copy.texture.?, .{ .width = copy.size[0], .height = rows.row_count }, bytes);
                copied += bytes.len;
                copy.drawn_size = rows.drawn_size;
                copy.ordinal = rows.ordinal;
                copy.last_copy_refused = false;
            }
            return copied;
        }

        /// Null before the stream's first finished frame.
        pub fn shownFrame(self: *const Self, id: zui.StreamId) ?ShownFrame {
            for (&self.copies) |*copy| if (copy.id == id) {
                return if (copy.ordinal == 0) null else .of(copy.texture.?, copy.drawn_size, copy.size);
            };
            for (&self.on_device) |*stream| if (stream.id == id) {
                const index = stream.sampled_index orelse return null;
                const drawn = stream.drawn_sizes[index];
                return if (drawn[0] == 0 or drawn[1] == 0) null else .of(stream.ring.textures[index], drawn, stream.size);
            };
            return null;
        }

        pub fn fencePasses(self: *const Self, passes: []zui_gpu.Pass) void {
            if (!self.samples_shared_texture) return;
            passes[0].waits = self.waits[0..self.wait_count];
            passes[passes.len - 1].signals = &self.frame_signal;
        }

        /// Called before the frame's passes are executed again.
        pub fn executingAgain(self: *Self) void {
            if (!self.samples_shared_texture) return;
            for (&self.on_device) |*stream| if (stream.sampled_index != null) stream.ring.extendHold(self.frame_value, self.frame_value + 1);
            self.frame_value += 1;
            self.frame_signal[0].value = self.frame_value;
        }

        /// Asks for another frame where one is needed to show what a
        /// producer's GPU work has not finished, or to lend it a texture.
        pub fn endFrame(self: *Self) void {
            self.pixels.endFrame();
            for (&self.on_device) |*stream| {
                if (stream.id == null or stream.device_gone or !stream.placed_this_frame) continue;
                if (stream.ring.newer_is_unfinished or stream.ring.everyTextureIsHeld()) stream.link.wakeAgain();
            }
        }

        const on_device_calls: zui.StreamProducer.Calls = .{
            .placement = newestPlacement,
            .acquire = acquire,
            .finish = finish,
            .close = close,
        };

        fn newestPlacement(context: *anyopaque) ?zui.StreamPlacement {
            const stream: *OnDevice = @ptrCast(@alignCast(context));
            return stream.link.newestPlacement();
        }

        fn acquire(context: *anyopaque) ?zui.StreamFrame {
            const stream: *OnDevice = @ptrCast(@alignCast(context));
            if (stream.link.isClosed()) return null;
            const texture = stream.ring.acquire() orelse {
                stream.link.acquireRefused();
                return null;
            };
            return .{ .texture = texture };
        }

        fn finish(context: *anyopaque, frame: zui.StreamFrame, drawn: [2]u32) void {
            const stream: *OnDevice = @ptrCast(@alignCast(context));
            if (frame != .texture or stream.link.isClosed()) return;
            const index = stream.ring.indexBeingDrawn(frame.texture.value) orelse return;
            stream.drawn_sizes[index] = .{ @min(drawn[0], stream.size[0]), @min(drawn[1], stream.size[1]) };
            _ = stream.ring.finish(frame.texture);
            stream.link.frameFinished();
        }

        fn close(context: *anyopaque) void {
            const stream: *OnDevice = @ptrCast(@alignCast(context));
            stream.link.close();
        }
    };
}
