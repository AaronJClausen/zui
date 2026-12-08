const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");

const Allocator = std.mem.Allocator;
const Texture = contract.Texture;
const Buffer = contract.Buffer;
const Pipeline = contract.Pipeline;
const Swapchain = contract.Swapchain;
const PixelRegion = contract.PixelRegion;

/// How a recording backend behaves, so a test can make it fail as a
/// device would.
pub const RecordingBehaviour = struct {
    /// What it reports itself as, so two of them stand for two APIs.
    api: contract.Api = .recording,
    fail_at_start: ?contract.StartError = null,
    /// A pipeline it refuses, by its description's name.
    reject_pipeline: ?[]const u8 = null,
    max_texture_side: u32 = 4096,
    /// Holds every texture, buffer and swapchain image, reserved at start.
    memory_bytes: u32 = 4 << 20,
    call_capacity: u32 = 1024,
    /// What `Capabilities.prefers_narrow_programs` reports.
    prefers_narrow_programs: bool = false,
    /// Values a pass signals are reached only at `completeExecutes`, as a
    /// GPU still drawing reaches them later.
    executes_stay_in_flight: bool = false,
};

/// What a recording backend was asked to do, in order.
pub const Call = union(enum) {
    start,
    create_pipeline: Pipeline,
    create_texture: Texture,
    write_texture: struct { texture: Texture, region: PixelRegion },
    destroy_texture: Texture,
    create_buffer: Buffer,
    write_buffer: struct { buffer: Buffer, offset: u32, size: u32 },
    destroy_buffer: Buffer,
    create_swapchain: Swapchain,
    resize_swapchain: struct { swapchain: Swapchain, size: [2]u32 },
    destroy_swapchain: Swapchain,
    execute: struct { passes: u32, draws: u32 },
    present: Swapchain,
    read_texture: Texture,
};

/// A GPU backend with no GPU: it records each call, keeps textures,
/// buffers and swapchain images in memory reserved at start, and answers
/// read-back from what was written and cleared. It rasterizes nothing, so
/// a draw changes no texel.
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{ .api = .vulkan, .fail_at_start = error.DriverMissing }), zui_gpu.Recording(.{}) }) = .{};
/// ```
pub fn Recording(comptime behaviour: RecordingBehaviour) type {
    return struct {
        const Self = @This();

        pub const zui_api: contract.Api = behaviour.api;
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_render_thread = true;
        pub const zui_sharing: contract.SharingKinds = .initOne(.within_device);

        const block_bytes = 256;

        gpa: ?Allocator = null,
        device: enum { stopped, running, lost } = .stopped,
        capacities: contract.Capacities = .{},
        memory: []u8 = &.{},
        used_blocks: std.DynamicBitSetUnmanaged = .{},
        textures: []?Image = &.{},
        buffers: []?Bytes = &.{},
        swapchains: []?SwapchainImage = &.{},
        pipelines: []?contract.TextureFormat = &.{},
        call_storage: []Call = &.{},
        call_count: u32 = 0,
        calls_dropped: u32 = 0,
        staged_bytes: u32 = 0,
        executes: u64 = 0,
        shares: bool = false,
        fences: []?FenceState = &.{},

        const FenceState = struct {
            /// What a producer's thread stores to signal it.
            reached: std.atomic.Value(usize) = .init(0),
            signalled_in_flight: u64 = 0,
        };

        const Image = struct {
            description: contract.TextureDescription,
            texels: []u8,
        };

        const Bytes = struct {
            description: contract.BufferDescription,
            bytes: []u8,
        };

        const SwapchainImage = struct {
            description: contract.SwapchainDescription,
            image: Image,
            presented: u32 = 0,
        };

        pub fn zuiStart(self: *Self, gpa: Allocator, options: *const contract.StartOptions) contract.StartError!void {
            if (behaviour.fail_at_start) |failure| return failure;
            const capacities = options.capacities;
            self.* = .{ .gpa = gpa, .capacities = capacities };
            errdefer self.release();
            self.memory = try gpa.alloc(u8, behaviour.memory_bytes);
            self.used_blocks = try .initEmpty(gpa, behaviour.memory_bytes / block_bytes);
            self.textures = try reserveTable(Image, gpa, capacities.textures);
            self.buffers = try reserveTable(Bytes, gpa, capacities.buffers);
            self.swapchains = try reserveTable(SwapchainImage, gpa, capacities.swapchains);
            self.pipelines = try reserveTable(contract.TextureFormat, gpa, capacities.pipelines);
            self.fences = try reserveTable(FenceState, gpa, capacities.fences);
            self.call_storage = try gpa.alloc(Call, behaviour.call_capacity);
            self.shares = options.sharing.contains(.within_device);
            self.device = .running;
            self.record(.start);
        }

        fn reserveTable(comptime Entry: type, gpa: Allocator, capacity: u32) Allocator.Error![]?Entry {
            const table = try gpa.alloc(?Entry, capacity);
            @memset(table, null);
            return table;
        }

        pub fn zuiStop(self: *Self) void {
            self.release();
            self.* = .{};
        }

        fn release(self: *Self) void {
            const gpa = self.gpa orelse return;
            gpa.free(self.memory);
            self.used_blocks.deinit(gpa);
            gpa.free(self.textures);
            gpa.free(self.buffers);
            gpa.free(self.swapchains);
            gpa.free(self.pipelines);
            gpa.free(self.fences);
            gpa.free(self.call_storage);
        }

        /// Every call since start, oldest first; past `call_capacity`,
        /// the rest are counted in `calls_dropped`.
        pub fn calls(self: *const Self) []const Call {
            return self.call_storage[0..self.call_count];
        }

        /// From now on every call fails with `error.DeviceLost`, as a removed
        /// device's would.
        pub fn loseDevice(self: *Self) void {
            if (self.device == .running) self.device = .lost;
        }

        pub fn presentedCount(self: *const Self, swapchain: Swapchain) u32 {
            return self.swapchainAt(swapchain).presented;
        }

        /// What was last drawn into `swapchain`'s image, as `zuiReadTexture`
        /// gives it.
        pub fn swapchainTexels(self: *const Self, swapchain: Swapchain) []const u8 {
            return self.swapchainAt(swapchain).image.texels;
        }

        pub fn zuiCapabilities(self: *const Self) contract.Capabilities {
            std.debug.assert(self.device != .stopped);
            return .{
                .api = behaviour.api,
                .adapter = "zui_gpu.Recording",
                .max_texture_side = behaviour.max_texture_side,
                .sampled_formats = .initFull(),
                .render_target_formats = .initFull(),
                .output_formats = .initFull(),
                .read_back = true,
                .prefers_narrow_programs = behaviour.prefers_narrow_programs,
                .sharing = if (self.shares) .initOne(.within_device) else .initEmpty(),
            };
        }

        pub fn zuiCreateFence(self: *Self, fence: contract.Fence) contract.ResourceError!void {
            try self.expectRunning();
            if (!self.shares) return error.Unsupported;
            const slot = &self.fences[@intFromEnum(fence)];
            if (slot.* != null) violation("fence {d} is made twice", .{@intFromEnum(fence)});
            slot.* = .{};
        }

        pub fn zuiDestroyFence(self: *Self, fence: contract.Fence) void {
            if (self.device == .lost) return;
            _ = self.fenceAt(fence);
            self.fences[@intFromEnum(fence)] = null;
        }

        pub fn zuiFenceCompleted(self: *Self, fence: contract.Fence) u64 {
            return self.fenceAt(fence).reached.load(.acquire);
        }

        pub fn zuiNativeDevice(_: *Self) contract.NativeDevice {
            return .recording;
        }

        /// The address of its texels, in rows from the top, packed.
        pub fn zuiNativeTexture(self: *Self, texture: Texture) contract.NativeTexture {
            return .{ .texture = @intFromPtr(self.textureAt(texture).texels.ptr) };
        }

        /// The address of a `std.atomic.Value(usize)`, which a producer
        /// stores the value it signals in.
        pub fn zuiNativeFence(self: *Self, fence: contract.Fence) u64 {
            return @intFromPtr(&self.fenceAt(fence).reached);
        }

        pub fn zuiProducerFinished(self: *Self, signal: contract.FenceValue, _: u64) bool {
            return self.zuiFenceCompleted(signal.fence) >= signal.value;
        }

        /// Every value signalled so far is reached.
        pub fn completeExecutes(self: *Self) void {
            for (self.fences) |*slot| if (slot.*) |*fence| {
                if (fence.signalled_in_flight > fence.reached.load(.monotonic)) fence.reached.store(@intCast(fence.signalled_in_flight), .release);
            };
        }

        fn fenceAt(self: *const Self, fence: contract.Fence) *FenceState {
            const index = @intFromEnum(fence);
            if (index >= self.fences.len) violation("fence {d} is past its capacity of {d}", .{ index, self.fences.len });
            if (self.fences[index]) |*held| return held;
            violation("fence {d} was not made", .{index});
        }

        pub fn zuiCreatePipeline(self: *Self, pipeline: Pipeline, description: *const contract.PipelineDescription) contract.PipelineError!void {
            try self.expectRunning();
            const slot = &self.pipelines[@intFromEnum(pipeline)];
            if (slot.* != null) violation("pipeline {d} is made twice", .{@intFromEnum(pipeline)});
            if (!description.hasAnyCode()) return error.ShaderMissing;
            if (behaviour.reject_pipeline) |rejected| {
                if (std.mem.eql(u8, rejected, description.name)) return error.PipelineRejected;
            }
            slot.* = description.target_format;
            self.record(.{ .create_pipeline = pipeline });
        }

        pub fn zuiCreateTexture(self: *Self, texture: Texture, description: contract.TextureDescription) contract.ResourceError!void {
            try self.expectRunning();
            const slot = &self.textures[@intFromEnum(texture)];
            if (slot.* != null) violation("texture {d} is made twice", .{@intFromEnum(texture)});
            if (!self.zuiCapabilities().allows(description)) return error.Unsupported;
            slot.* = .{ .description = description, .texels = try self.take(description.byteCount()) };
            self.record(.{ .create_texture = texture });
        }

        pub fn zuiWriteTexture(self: *Self, texture: Texture, region: PixelRegion, texels: []const u8) contract.WriteError!void {
            try self.expectRunning();
            const image = self.textureAt(texture);
            try self.stage(texels.len);
            writeRegion(image, region, texels);
            self.record(.{ .write_texture = .{ .texture = texture, .region = region } });
        }

        pub fn zuiDestroyTexture(self: *Self, texture: Texture) void {
            if (self.device == .lost) return;
            self.give(self.textureAt(texture).texels);
            self.textures[@intFromEnum(texture)] = null;
            self.record(.{ .destroy_texture = texture });
        }

        pub fn zuiCreateBuffer(self: *Self, buffer: Buffer, description: contract.BufferDescription) contract.ResourceError!void {
            try self.expectRunning();
            const slot = &self.buffers[@intFromEnum(buffer)];
            if (slot.* != null) violation("buffer {d} is made twice", .{@intFromEnum(buffer)});
            if (description.size == 0) return error.Unsupported;
            slot.* = .{ .description = description, .bytes = try self.take(description.size) };
            self.record(.{ .create_buffer = buffer });
        }

        pub fn zuiWriteBuffer(self: *Self, buffer: Buffer, offset: u32, bytes: []const u8) contract.WriteError!void {
            try self.expectRunning();
            const held = self.bufferAt(buffer);
            if (offset > held.bytes.len or bytes.len > held.bytes.len - offset) violation("a write of {d} bytes at {d} into buffer {d} of {d}", .{ bytes.len, offset, @intFromEnum(buffer), held.bytes.len });
            try self.stage(bytes.len);
            @memcpy(held.bytes[offset..][0..bytes.len], bytes);
            self.record(.{ .write_buffer = .{ .buffer = buffer, .offset = offset, .size = @intCast(bytes.len) } });
        }

        pub fn zuiDestroyBuffer(self: *Self, buffer: Buffer) void {
            if (self.device == .lost) return;
            self.give(self.bufferAt(buffer).bytes);
            self.buffers[@intFromEnum(buffer)] = null;
            self.record(.{ .destroy_buffer = buffer });
        }

        pub fn zuiCreateSwapchain(self: *Self, swapchain: Swapchain, surface: zui.Surface, description: contract.SwapchainDescription) contract.SwapchainError!void {
            try self.expectRunning();
            if (!zui_surfaces.contains(surface.kind())) return error.SurfaceUnsupported;
            const slot = &self.swapchains[@intFromEnum(swapchain)];
            if (slot.* != null) violation("swapchain {d} is made twice", .{@intFromEnum(swapchain)});
            slot.* = .{ .description = description, .image = try self.swapchainImage(description) };
            self.record(.{ .create_swapchain = swapchain });
        }

        pub fn zuiResizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) contract.SwapchainError!void {
            try self.expectRunning();
            const held = self.swapchainAt(swapchain);
            self.give(held.image.texels);
            held.description.size = size;
            held.image = try self.swapchainImage(held.description);
            self.record(.{ .resize_swapchain = .{ .swapchain = swapchain, .size = size } });
        }

        fn swapchainImage(self: *Self, description: contract.SwapchainDescription) error{OutOfMemory}!Image {
            const format: contract.TextureFormat = switch (description.format) {
                .sdr => .rgba8_unorm,
                .scrgb_fp16 => .rgba16_float,
            };
            const texture: contract.TextureDescription = .{ .size = description.size, .format = format, .uses = .initMany(&.{ .render_target, .read_back }) };
            return .{ .description = texture, .texels = try self.take(texture.byteCount()) };
        }

        pub fn zuiDestroySwapchain(self: *Self, swapchain: Swapchain) void {
            if (self.device == .lost) return;
            self.give(self.swapchainAt(swapchain).image.texels);
            self.swapchains[@intFromEnum(swapchain)] = null;
            self.record(.{ .destroy_swapchain = swapchain });
        }

        pub fn zuiExecute(self: *Self, passes: []const contract.Pass) contract.ExecuteError!void {
            try self.expectRunning();
            if (passes.len > self.capacities.passes) violation("an execute of {d} passes, past its capacity of {d}", .{ passes.len, self.capacities.passes });
            var draws: u32 = 0;
            for (passes) |*pass| {
                const target = self.targetOf(pass.target);
                for (pass.waits) |wait| {
                    if (self.zuiFenceCompleted(wait.fence) < wait.value) violation("a pass waits for value {d} of fence {d}, which nothing has reached", .{ wait.value, @intFromEnum(wait.fence) });
                }
                for (pass.signals) |signal| {
                    const fence = self.fenceAt(signal.fence);
                    if (signal.value <= fence.signalled_in_flight) violation("fence {d} is signalled at {d} after {d}", .{ @intFromEnum(signal.fence), signal.value, fence.signalled_in_flight });
                    fence.signalled_in_flight = signal.value;
                }
                for (pass.draws) |*draw| self.expectDrawable(draw, target);
                draws += @intCast(pass.draws.len);
                switch (pass.load) {
                    .keep => {},
                    .clear => |color| clear(target, color),
                }
            }
            if (draws > self.capacities.draws) violation("an execute of {d} draws, past its capacity of {d}", .{ draws, self.capacities.draws });
            if (!behaviour.executes_stay_in_flight) self.completeExecutes();
            self.staged_bytes = 0;
            self.executes += 1;
            self.record(.{ .execute = .{ .passes = @intCast(passes.len), .draws = draws } });
        }

        pub fn zuiPresent(self: *Self, swapchain: Swapchain) contract.PresentError!void {
            try self.expectRunning();
            self.swapchainAt(swapchain).presented += 1;
            self.record(.{ .present = swapchain });
        }

        pub fn zuiReadTexture(self: *Self, texture: Texture, region: PixelRegion, into: []u8) contract.ReadError!void {
            try self.expectRunning();
            const image = self.textureAt(texture);
            if (!image.description.uses.contains(.read_back)) violation("texture {d} is read back without .read_back", .{@intFromEnum(texture)});
            readRegion(image, region, into);
            self.record(.{ .read_texture = texture });
        }

        fn expectRunning(self: *const Self) error{DeviceLost}!void {
            switch (self.device) {
                .running => {},
                .lost => return error.DeviceLost,
                .stopped => violation("called before zuiStart", .{}),
            }
        }

        fn record(self: *Self, call: Call) void {
            if (self.call_count == self.call_storage.len) {
                self.calls_dropped += 1;
                return;
            }
            self.call_storage[self.call_count] = call;
            self.call_count += 1;
        }

        fn stage(self: *Self, byte_count: usize) error{StagingFull}!void {
            if (byte_count > self.capacities.staging_bytes - self.staged_bytes) return error.StagingFull;
            self.staged_bytes += @intCast(byte_count);
        }

        fn take(self: *Self, byte_count: usize) error{OutOfMemory}![]u8 {
            const blocks = std.math.divCeil(usize, @max(byte_count, 1), block_bytes) catch unreachable;
            const total = self.used_blocks.bit_length;
            var first: usize = 0;
            while (first + blocks <= total) {
                var run: usize = 0;
                while (run < blocks and !self.used_blocks.isSet(first + run)) run += 1;
                if (run == blocks) {
                    self.used_blocks.setRangeValue(.{ .start = first, .end = first + blocks }, true);
                    const bytes = self.memory[first * block_bytes ..][0..byte_count];
                    @memset(bytes, 0);
                    return bytes;
                }
                first += run + 1;
            }
            return error.OutOfMemory;
        }

        fn give(self: *Self, bytes: []u8) void {
            const first = (@intFromPtr(bytes.ptr) - @intFromPtr(self.memory.ptr)) / block_bytes;
            const blocks = std.math.divCeil(usize, @max(bytes.len, 1), block_bytes) catch unreachable;
            self.used_blocks.setRangeValue(.{ .start = first, .end = first + blocks }, false);
        }

        fn textureAt(self: *const Self, texture: Texture) *Image {
            const index = @intFromEnum(texture);
            if (index >= self.textures.len) violation("texture {d} is past its capacity of {d}", .{ index, self.textures.len });
            if (self.textures[index]) |*image| return @constCast(image);
            violation("texture {d} was not made", .{index});
        }

        fn bufferAt(self: *const Self, buffer: Buffer) *Bytes {
            const index = @intFromEnum(buffer);
            if (index >= self.buffers.len) violation("buffer {d} is past its capacity of {d}", .{ index, self.buffers.len });
            if (self.buffers[index]) |*held| return @constCast(held);
            violation("buffer {d} was not made", .{index});
        }

        fn swapchainAt(self: *const Self, swapchain: Swapchain) *SwapchainImage {
            const index = @intFromEnum(swapchain);
            if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
            if (self.swapchains[index]) |*held| return @constCast(held);
            violation("swapchain {d} was not made", .{index});
        }

        fn targetOf(self: *const Self, target: contract.Target) *Image {
            return switch (target) {
                .swapchain => |swapchain| &self.swapchainAt(swapchain).image,
                .texture => |texture| image: {
                    const image = self.textureAt(texture);
                    if (!image.description.uses.contains(.render_target)) violation("texture {d} is drawn into without .render_target", .{@intFromEnum(texture)});
                    break :image image;
                },
            };
        }

        fn expectDrawable(self: *const Self, draw: *const contract.Draw, target: *const Image) void {
            const pipeline = @intFromEnum(draw.pipeline);
            if (pipeline >= self.pipelines.len or self.pipelines[pipeline] == null) violation("pipeline {d} was not made", .{pipeline});
            for (draw.textures) |bound| {
                const image = self.textureAt(bound orelse continue);
                if (!image.description.uses.contains(.sampled)) violation("texture {d} is sampled without .sampled", .{@intFromEnum(bound.?)});
                if (image.texels.ptr == target.texels.ptr) violation("texture {d} is sampled by the pass that draws into it", .{@intFromEnum(bound.?)});
            }
            if (draw.instances) |range| self.expectRange(range, .instances);
            for (draw.uniforms) |bound| {
                const range = bound orelse continue;
                self.expectRange(range, .uniforms);
                if (range.offset % contract.uniform_alignment != 0 or range.size > contract.max_uniform_range) violation("uniforms at {d}, {d} long", .{ range.offset, range.size });
            }
            if (draw.scissor) |scissor| {
                if (!scissor.fitsIn(target.description.size)) violation("a scissor outside its target", .{});
            }
        }

        fn expectRange(self: *const Self, range: contract.BufferRange, use: contract.BufferUse) void {
            const held = self.bufferAt(range.buffer);
            if (held.description.use != use) violation("buffer {d} holds {t}, not {t}", .{ @intFromEnum(range.buffer), held.description.use, use });
            if (range.offset > held.bytes.len or range.size > held.bytes.len - range.offset) violation("a range past buffer {d}", .{@intFromEnum(range.buffer)});
        }
    };
}

fn writeRegion(image: anytype, region: PixelRegion, texels: []const u8) void {
    const description = image.description;
    if (!region.fitsIn(description.size)) violation("a region outside its texture", .{});
    if (texels.len != region.byteCount(description.format)) violation("{d} bytes for a region of {d}", .{ texels.len, region.byteCount(description.format) });
    const texel_bytes = description.format.bytesPerTexel();
    const row_bytes = region.width * texel_bytes;
    for (0..region.height) |row| {
        const start = ((region.y + row) * description.size[0] + region.x) * texel_bytes;
        @memcpy(image.texels[start..][0..row_bytes], texels[row * row_bytes ..][0..row_bytes]);
    }
}

fn readRegion(image: anytype, region: PixelRegion, into: []u8) void {
    const description = image.description;
    if (!region.fitsIn(description.size)) violation("a region outside its texture", .{});
    if (into.len != region.byteCount(description.format)) violation("{d} bytes for a region of {d}", .{ into.len, region.byteCount(description.format) });
    const texel_bytes = description.format.bytesPerTexel();
    const row_bytes = region.width * texel_bytes;
    for (0..region.height) |row| {
        const start = ((region.y + row) * description.size[0] + region.x) * texel_bytes;
        @memcpy(into[row * row_bytes ..][0..row_bytes], image.texels[start..][0..row_bytes]);
    }
}

/// Every texel of `image` as `color` encodes into its format: 8 bits a
/// channel rounded to nearest, or each channel as a little-endian float.
fn clear(image: anytype, color: [4]f32) void {
    var texel: [16]u8 = undefined;
    const format = image.description.format;
    const texel_bytes = format.bytesPerTexel();
    switch (format) {
        .rgba8_unorm, .rg8_unorm => for (texel[0..texel_bytes], color[0..texel_bytes]) |*byte, channel| {
            byte.* = @intFromFloat(@floor(std.math.clamp(channel, 0, 1) * 255 + 0.5));
        },
        .rgba16_float => for (0..4) |channel| std.mem.writeInt(u16, texel[channel * 2 ..][0..2], @bitCast(@as(f16, @floatCast(color[channel]))), .little),
        .rgba32_float => for (0..4) |channel| std.mem.writeInt(u32, texel[channel * 4 ..][0..4], @bitCast(color[channel]), .little),
    }
    var offset: usize = 0;
    while (offset < image.texels.len) : (offset += texel_bytes) @memcpy(image.texels[offset..][0..texel_bytes], texel[0..texel_bytes]);
}

fn violation(comptime format: []const u8, arguments: anytype) noreturn {
    std.debug.panic("zui_gpu.Recording: " ++ format ++ ", which the GPU contract forbids", arguments);
}
