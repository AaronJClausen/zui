const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");

const Allocator = std.mem.Allocator;
const Api = contract.Api;
const Texture = contract.Texture;
const Buffer = contract.Buffer;
const Pipeline = contract.Pipeline;
const Swapchain = contract.Swapchain;
const PixelRegion = contract.PixelRegion;

/// An image the application made from pixels, as a context's
/// `Config.ImageHandle`.
pub const Image = struct {
    texture: Texture,
    size: [2]u32,
};

/// sRGB-encoded with straight alpha, 4 bytes a pixel, in rows from the
/// top, packed.
pub const ImagePixels = struct {
    size: [2]u32,
    rgba: []const u8,
};

/// What a material's shader reads from its uniforms.
pub const MaterialParameters = [8]f32;

/// A material, as a context's `Config.MaterialHandle`: an index into the
/// `MaterialDescription`s `Gpu.start` was given, and its parameters.
///
/// ```zig
/// const aurora: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
/// ui.open(.{ .decoration = .{ .background = .rgb(0x10304a), .material = aurora } });
/// ```
pub const Material = struct {
    description: u16,
    parameters: MaterialParameters = @splat(0),

    /// A pattern between two colors, moved by its phase, drawn by
    /// `pipelines.patternMaterial`:
    ///
    /// ```zig
    /// const sea: zui_gpu.Material.PatternMaterial = .{ .pattern = .aurora, .first = .rgb(0x10304a), .second = .rgb(0x40e0a0), .phase = seconds / 8 };
    /// ui.open(.{ .decoration = .{ .background = .rgb(0x1a3050), .material = sea.material() } });
    /// ```
    pub const PatternMaterial = struct {
        pattern: Pattern = .solid,
        first: zui.Color,
        second: zui.Color = .transparent,
        /// Where the pattern is in its cycle, in turns; a pattern moves as
        /// its phase grows.
        phase: f32 = 0,
        /// The width of one wave of `aurora`, in pixels.
        scale: f32 = 48,
        /// Its index among the renderer's materials; `zui_gpu_renderer.Default`
        /// and `zui_webgl.Renderer` put it at 0.
        description: u16 = 0,

        pub const Pattern = enum(u8) {
            /// `first` alone.
            solid,
            /// `first` with a soft band of `second` sweeping across it
            /// from the top left to the bottom right once per turn of the
            /// phase.
            sheen,
            /// `first` and `second` flowing into each other in waves.
            aurora,
        };

        pub fn material(self: PatternMaterial) Material {
            return .{ .description = self.description, .parameters = .{
                twoChannels(self.first.r, self.first.g),
                twoChannels(self.first.b, self.first.a),
                twoChannels(self.second.r, self.second.g),
                twoChannels(self.second.b, self.second.a),
                @floatFromInt(@intFromEnum(self.pattern)),
                self.phase,
                self.scale,
                0,
            } };
        }

        fn twoChannels(high: u8, low: u8) f32 {
            return @floatFromInt(@as(u16, high) * 256 + low);
        }
    };
};

/// A material's shader in each language, which computes only a
/// rectangle's color.
pub const MaterialDescription = struct {
    name: []const u8,
    shaders: contract.Shaders,
};

/// Where the materials' pipelines draw.
pub const MaterialTarget = struct {
    /// Each material gets a pipeline for each.
    formats: []const contract.TextureFormat = &.{.rgba8_unorm},
    /// A primitive's 64 bytes, or 72 with `zui.ExtendedColor`.
    instance_stride: u32 = 64,
};

pub const Options = struct {
    start: contract.StartOptions = .{},
    /// The drawing stage's, all of which a backend must make to start.
    pipelines: []const contract.PipelineDescription = &.{},
    /// Made after `pipelines` only where the backend `prefers_narrow_programs`,
    /// which must then make them all to start.
    narrow_pipelines: []const contract.PipelineDescription = &.{},
    /// The application's, each drawn as its fallback where not made.
    materials: []const MaterialDescription = &.{},
    material_target: MaterialTarget = .{},
    /// Backends not to try, by their API, each reported `.switched_off`,
    /// as though the machine lacked them:
    ///
    /// ```zig
    /// try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .switched_off = .initOne(.vulkan) });
    /// ```
    switched_off: std.EnumSet(Api) = .initEmpty(),
};

/// Why a backend did not start: it failed to, or refused one of the
/// drawing stage's pipelines.
pub const AttemptError = contract.StartError || contract.PipelineError;

pub const Outcome = union(enum) {
    not_tried,
    /// Named in `Options.switched_off`.
    switched_off,
    started,
    failed: AttemptError,
};

pub const Attempt = struct {
    api: Api,
    outcome: Outcome = .not_tried,
};

pub const StartReport = struct {
    /// Each backend in the order named, with what became of it.
    attempts: []const Attempt,
    /// Its index in `attempts`.
    started: ?usize,
    /// Materials this device did not make every pipeline of.
    materials_unavailable: u16,

    pub fn startedApi(report: StartReport) ?Api {
        return if (report.started) |index| report.attempts[index].api else null;
    }
};

pub const StartFailure = error{
    /// `report()` says why each backend failed.
    NoBackendStarted,
    /// More pipelines than `Capacities.pipelines`.
    CapacityExceeded,
    OutOfMemory,
};

pub const Capacity = contract.Capacity;

/// What `Gpu` refused since it started, by capacity, each with the most
/// it was asked to hold; the materials drawn as their fallbacks; and what the
/// backend's `zuiDeviceReport` says, where it has one.
pub const Diagnostics = struct {
    refused: std.EnumArray(Capacity, u32) = .initFill(0),
    peak: std.EnumArray(Capacity, u32) = .initFill(0),
    lowered_materials: u32 = 0,
    /// What the device given in `StartOptions.adopt` lacks, by the API's name
    /// for it, such as "VK_KHR_swapchain"; null when it was not refused.
    missing: ?[]const u8 = null,
    /// What last did not fit `StartOptions.memory_budget_bytes`.
    over_budget: ?Capacity = null,
    memory: contract.MemoryReport = .{},

    fn noteReport(diagnostics: *Diagnostics, report: contract.DeviceReport) void {
        if (report.missing) |missing| diagnostics.missing = missing;
        if (report.over_budget) |capacity| diagnostics.over_budget = capacity;
        diagnostics.memory = report.memory;
    }

    pub fn check(diagnostics: *const Diagnostics) error{CapacityExceeded}!void {
        for (diagnostics.refused.values) |refused| {
            if (refused != 0) return error.CapacityExceeded;
        }
    }

    fn need(diagnostics: *Diagnostics, capacity: Capacity, wanted: u32, limit: u32) error{CapacityExceeded}!void {
        diagnostics.peak.set(capacity, @max(diagnostics.peak.get(capacity), wanted));
        if (wanted <= limit) return;
        diagnostics.refused.set(capacity, diagnostics.refused.get(capacity) + 1);
        return error.CapacityExceeded;
    }
};

const HandleSet = struct {
    in_use: std.DynamicBitSetUnmanaged = .{},
    count: u32 = 0,

    fn reserve(set: *HandleSet, gpa: Allocator, capacity: u32) Allocator.Error!void {
        set.* = .{ .in_use = try .initEmpty(gpa, capacity) };
    }

    fn release(set: *HandleSet, gpa: Allocator) void {
        set.in_use.deinit(gpa);
        set.* = .{};
    }

    fn take(set: *HandleSet, diagnostics: *Diagnostics, capacity: Capacity) error{CapacityExceeded}!u32 {
        try diagnostics.need(capacity, set.count + 1, @intCast(set.in_use.bit_length));
        var free = set.in_use.iterator(.{ .kind = .unset });
        const index = free.next().?;
        set.in_use.set(index);
        set.count += 1;
        return @intCast(index);
    }

    fn give(set: *HandleSet, index: u32) void {
        std.debug.assert(set.in_use.isSet(index));
        set.in_use.unset(index);
        set.count -= 1;
    }
};

/// A set of backends named at comptime, in order; only these compile, and
/// `start` keeps the first that starts at run time.
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu.Vulkan, zui_gpu.OpenGl }) = .{};
/// try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &materials });
/// defer gpu.stop();
/// log.info("drawing through {t}", .{gpu.report().startedApi().?});
/// ```
pub fn Gpu(comptime backends: anytype) type {
    const Backends = backendTypes(backends);
    return struct {
        const Self = @This();
        pub const backend_count = Backends.len;
        const Active = ActiveBackend(Backends);
        /// Whether any backend named shares textures with a producer on
        /// another thread.
        pub const can_share_within_device = for (Backends) |Backend| {
            if (sharesWithinDevice(Backend)) break true;
        } else false;

        active: Active = .none,
        attempts: [backend_count]Attempt = initialAttempts(Backends),
        gpa: ?Allocator = null,
        capacities: contract.Capacities = .{},
        textures: HandleSet = .{},
        buffers: HandleSet = .{},
        swapchains: HandleSet = .{},
        fences: HandleSet = .{},
        /// Bytes written since the last execute.
        staged_bytes: u64 = 0,
        drawing_pipeline_count: u16 = 0,
        narrow_pipelines_made: bool = false,
        /// Every material's for the first of `material_formats`, then for the next.
        material_pipelines: []?Pipeline = &.{},
        material_formats: []const contract.TextureFormat = &.{},
        device_lost: bool = false,
        diagnostics: Diagnostics = .{},

        /// Tries each backend not switched off in turn, making the drawing
        /// stage's pipelines and then the materials', and keeps the first that
        /// starts. Every allocation `Gpu` and its backend make is here.
        pub fn start(self: *Self, gpa: Allocator, options: Options) StartFailure!void {
            std.debug.assert(self.active == .none);
            self.* = .{ .diagnostics = self.diagnostics };
            self.diagnostics.missing = null;
            self.diagnostics.over_budget = null;
            self.diagnostics.memory = .{};
            const pipeline_count = options.pipelines.len + options.narrow_pipelines.len + options.materials.len * options.material_target.formats.len;
            const capacities = options.start.capacities;
            try self.diagnostics.need(.pipelines, @intCast(pipeline_count), capacities.pipelines);
            try self.reserve(gpa, options);
            errdefer self.release();
            inline for (0..backend_count) |index| {
                if (options.switched_off.contains(Backends[index].zui_api)) {
                    self.attempts[index].outcome = .switched_off;
                } else if (options.start.adopt != null and !adopts(Backends[index], options.start.adopt.?)) {
                    self.attempts[index].outcome = .{ .failed = error.CannotAdopt };
                } else {
                    const field = comptime backendField(index);
                    self.active = @unionInit(Active, field, .{});
                    if (self.startBackend(&@field(self.active, field), gpa, options)) |_| {
                        self.attempts[index].outcome = .started;
                        return;
                    } else |err| {
                        self.attempts[index].outcome = .{ .failed = err };
                        self.active = .none;
                    }
                }
            }
            return error.NoBackendStarted;
        }

        fn reserve(self: *Self, gpa: Allocator, options: Options) Allocator.Error!void {
            const capacities = options.start.capacities;
            self.gpa = gpa;
            self.capacities = capacities;
            self.drawing_pipeline_count = @intCast(options.pipelines.len);
            try self.textures.reserve(gpa, capacities.textures);
            try self.buffers.reserve(gpa, capacities.buffers);
            try self.swapchains.reserve(gpa, capacities.swapchains);
            try self.fences.reserve(gpa, capacities.fences);
            self.material_pipelines = try gpa.alloc(?Pipeline, options.materials.len * options.material_target.formats.len);
            @memset(self.material_pipelines, null);
            self.material_formats = options.material_target.formats;
        }

        fn release(self: *Self) void {
            const gpa = self.gpa orelse return;
            self.textures.release(gpa);
            self.buffers.release(gpa);
            self.swapchains.release(gpa);
            self.fences.release(gpa);
            gpa.free(self.material_pipelines);
            self.material_pipelines = &.{};
            self.material_formats = &.{};
            self.gpa = null;
        }

        fn startBackend(self: *Self, backend: anytype, gpa: Allocator, options: Options) AttemptError!void {
            defer self.noteDeviceReport(backend);
            try backend.zuiStart(gpa, &options.start);
            errdefer backend.zuiStop();
            for (options.pipelines, 0..) |*description, index| try backend.zuiCreatePipeline(@enumFromInt(index), description);
            self.narrow_pipelines_made = options.narrow_pipelines.len > 0 and backend.zuiCapabilities().prefers_narrow_programs;
            const narrow_count = if (self.narrow_pipelines_made) options.narrow_pipelines.len else 0;
            for (options.narrow_pipelines[0..narrow_count], options.pipelines.len..) |*description, index| try backend.zuiCreatePipeline(@enumFromInt(index), description);
            for (options.material_target.formats, 0..) |format, format_index| for (options.materials, 0..) |material, material_index| {
                const index = format_index * options.materials.len + material_index;
                const pipeline: Pipeline = @enumFromInt(options.pipelines.len + narrow_count + index);
                const description: contract.PipelineDescription = .{
                    .name = material.name,
                    .shaders = material.shaders,
                    .target_format = format,
                    .instance_stride = options.material_target.instance_stride,
                };
                backend.zuiCreatePipeline(pipeline, &description) catch |err| switch (err) {
                    error.DeviceLost => return error.DeviceLost,
                    else => continue,
                };
                self.material_pipelines[index] = pipeline;
            };
        }

        /// Stops the backend that started, freeing everything `start`
        /// reserved; `start` may be called again.
        pub fn stop(self: *Self) void {
            switch (self.active) {
                .none => {},
                inline else => |*backend| backend.zuiStop(),
            }
            self.active = .none;
            self.release();
        }

        pub fn report(self: *const Self) StartReport {
            var unavailable: u16 = 0;
            for (0..self.materialCount()) |material| {
                const made_all = for (self.material_formats) |format| {
                    if (self.madePipeline(material, format) == null) break false;
                } else true;
                unavailable += @intFromBool(!made_all);
            }
            const started: ?usize = for (self.attempts, 0..) |attempt, index| {
                if (attempt.outcome == .started) break index;
            } else null;
            return .{ .attempts = &self.attempts, .started = started, .materials_unavailable = unavailable };
        }

        pub fn isStarted(self: *const Self) bool {
            return self.active != .none;
        }

        /// The device was lost: every call that can fail fails until `stop`.
        pub fn lost(self: *const Self) bool {
            return self.device_lost;
        }

        /// The backend at `index` of those named, when it is the one that
        /// started.
        pub fn backendAt(self: *Self, comptime index: usize) ?*Backends[index] {
            return switch (self.active) {
                @field(std.meta.Tag(Active), backendField(index)) => |*backend| backend,
                else => null,
            };
        }

        pub fn capabilities(self: *const Self) contract.Capabilities {
            return switch (self.active) {
                .none => unreachable,
                inline else => |*backend| backend.zuiCapabilities(),
            };
        }

        fn materialCount(self: *const Self) usize {
            return if (self.material_formats.len == 0) 0 else self.material_pipelines.len / self.material_formats.len;
        }

        fn madePipeline(self: *const Self, material: usize, format: contract.TextureFormat) ?Pipeline {
            if (material >= self.materialCount()) return null;
            const format_index = std.mem.indexOfScalar(contract.TextureFormat, self.material_formats, format) orelse return null;
            return self.material_pipelines[format_index * self.materialCount() + material];
        }

        /// The pipeline that draws `material` into a target of `format`, or
        /// null where this device did not make it, counted in
        /// `Diagnostics.lowered_materials`.
        pub fn materialPipeline(self: *Self, material: Material, format: contract.TextureFormat) ?Pipeline {
            const made = self.madePipeline(material.description, format);
            if (made == null) self.diagnostics.lowered_materials += 1;
            return made;
        }

        pub fn createTexture(self: *Self, description: contract.TextureDescription) (contract.ResourceError || error{CapacityExceeded})!Texture {
            const texture: Texture = @enumFromInt(try self.textures.take(&self.diagnostics, .textures));
            errdefer self.textures.give(@intFromEnum(texture));
            try self.noteLoss(self.call("zuiCreateTexture", .{ texture, description }));
            return texture;
        }

        pub fn writeTexture(self: *Self, texture: Texture, region: PixelRegion, texels: []const u8) contract.WriteError!void {
            try self.noteLoss(self.call("zuiWriteTexture", .{ texture, region, texels }));
            self.staged_bytes += texels.len;
        }

        pub fn destroyTexture(self: *Self, texture: Texture) void {
            self.call("zuiDestroyTexture", .{texture});
            self.textures.give(@intFromEnum(texture));
        }

        pub fn createBuffer(self: *Self, description: contract.BufferDescription) (contract.ResourceError || error{CapacityExceeded})!Buffer {
            const buffer: Buffer = @enumFromInt(try self.buffers.take(&self.diagnostics, .buffers));
            errdefer self.buffers.give(@intFromEnum(buffer));
            try self.noteLoss(self.call("zuiCreateBuffer", .{ buffer, description }));
            return buffer;
        }

        pub fn writeBuffer(self: *Self, buffer: Buffer, offset: u32, bytes: []const u8) contract.WriteError!void {
            try self.noteLoss(self.call("zuiWriteBuffer", .{ buffer, offset, bytes }));
            self.staged_bytes += bytes.len;
        }

        pub fn destroyBuffer(self: *Self, buffer: Buffer) void {
            self.call("zuiDestroyBuffer", .{buffer});
            self.buffers.give(@intFromEnum(buffer));
        }

        pub fn createSwapchain(self: *Self, surface: zui.Surface, description: contract.SwapchainDescription) (contract.SwapchainError || error{CapacityExceeded})!Swapchain {
            const swapchain: Swapchain = @enumFromInt(try self.swapchains.take(&self.diagnostics, .swapchains));
            errdefer self.swapchains.give(@intFromEnum(swapchain));
            try self.noteLoss(self.call("zuiCreateSwapchain", .{ swapchain, surface, description }));
            return swapchain;
        }

        pub fn resizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) contract.SwapchainError!void {
            return self.noteLoss(self.call("zuiResizeSwapchain", .{ swapchain, size }));
        }

        pub fn destroySwapchain(self: *Self, swapchain: Swapchain) void {
            self.call("zuiDestroySwapchain", .{swapchain});
            self.swapchains.give(@intFromEnum(swapchain));
        }

        pub fn execute(self: *Self, passes: []const contract.Pass) (contract.ExecuteError || error{CapacityExceeded})!void {
            var draws: u32 = 0;
            for (passes) |pass| draws += @intCast(pass.draws.len);
            const passes_fit = self.diagnostics.need(.passes, @intCast(passes.len), self.capacities.passes);
            const draws_fit = self.diagnostics.need(.draws, draws, self.capacities.draws);
            try passes_fit;
            try draws_fit;
            self.staged_bytes = 0;
            const executed = self.noteLoss(self.call("zuiExecute", .{passes}));
            self.noteActiveDeviceReport();
            return executed;
        }

        /// `error.Unsupported` where the device shares nothing, as
        /// `Capabilities.sharing` says.
        pub fn createFence(self: *Self) (contract.ResourceError || error{CapacityExceeded})!contract.Fence {
            if (!self.capabilities().sharing.contains(.within_device)) return error.Unsupported;
            const fence: contract.Fence = @enumFromInt(try self.fences.take(&self.diagnostics, .fences));
            errdefer self.fences.give(@intFromEnum(fence));
            try self.noteLoss(self.sharingCall("zuiCreateFence", .{fence}));
            return fence;
        }

        pub fn destroyFence(self: *Self, fence: contract.Fence) void {
            self.sharingCall("zuiDestroyFence", .{fence});
            self.fences.give(@intFromEnum(fence));
        }

        /// The highest value the GPU has reached.
        pub fn fenceCompleted(self: *Self, fence: contract.Fence) u64 {
            return self.sharingCall("zuiFenceCompleted", .{fence});
        }

        /// What a content stream's producer draws on; null where the device
        /// shares nothing.
        pub fn nativeDevice(self: *Self) ?contract.NativeDevice {
            if (!self.isStarted() or !self.capabilities().sharing.contains(.within_device)) return null;
            return self.sharingCall("zuiNativeDevice", .{});
        }

        pub fn nativeTexture(self: *Self, texture: Texture) contract.NativeTexture {
            return self.sharingCall("zuiNativeTexture", .{texture});
        }

        /// The fence as the API's object, or 0 on OpenGL, whose producer
        /// makes a sync object for each frame.
        pub fn nativeFence(self: *Self, fence: contract.Fence) u64 {
            return self.sharingCall("zuiNativeFence", .{fence});
        }

        /// Whether a producer's work has reached `signal`, which it
        /// signalled with `producer_fence`: on OpenGL a sync object, deleted
        /// once it has passed.
        pub fn producerFinished(self: *Self, signal: contract.FenceValue, producer_fence: u64) bool {
            return self.sharingCall("zuiProducerFinished", .{ signal, producer_fence });
        }

        pub fn present(self: *Self, swapchain: Swapchain) contract.PresentError!void {
            return self.noteLoss(self.call("zuiPresent", .{swapchain}));
        }

        pub fn readTexture(self: *Self, texture: Texture, region: PixelRegion, into: []u8) contract.ReadError!void {
            return self.noteLoss(self.call("zuiReadTexture", .{ texture, region, into }));
        }

        /// A sampled texture holding `pixels`.
        pub fn makeImage(self: *Self, pixels: ImagePixels) (contract.ResourceError || contract.WriteError || error{CapacityExceeded})!Image {
            std.debug.assert(pixels.rgba.len == @as(usize, pixels.size[0]) * pixels.size[1] * 4);
            const texture = try self.createTexture(.{ .size = pixels.size, .format = .rgba8_unorm });
            errdefer self.destroyTexture(texture);
            try self.writeTexture(texture, .whole(pixels.size), pixels.rgba);
            return .{ .texture = texture, .size = pixels.size };
        }

        /// Replaces a region of `image` with `rgba`, as `makeImage` takes it.
        pub fn updateImage(self: *Self, image: Image, region: PixelRegion, rgba: []const u8) contract.WriteError!void {
            std.debug.assert(region.fitsIn(image.size));
            return self.writeTexture(image.texture, region, rgba);
        }

        pub fn destroyImage(self: *Self, image: Image) void {
            self.destroyTexture(image.texture);
        }

        fn call(self: *Self, comptime declaration: []const u8, arguments: anytype) CallResult(declaration) {
            switch (self.active) {
                .none => unreachable,
                inline else => |*backend| return @call(.auto, @field(@TypeOf(backend.*), declaration), .{backend} ++ arguments),
            }
        }

        fn CallResult(comptime declaration: []const u8) type {
            return @typeInfo(@TypeOf(@field(Backends[0], declaration))).@"fn".return_type.?;
        }

        /// For a device whose capabilities say it shares, whose backend
        /// therefore declares the call.
        fn sharingCall(self: *Self, comptime declaration: []const u8, arguments: anytype) SharingResult(declaration) {
            switch (self.active) {
                .none => unreachable,
                inline else => |*backend| {
                    if (comptime !sharesWithinDevice(@TypeOf(backend.*))) unreachable;
                    return @call(.auto, @field(@TypeOf(backend.*), declaration), .{backend} ++ arguments);
                },
            }
        }

        fn SharingResult(comptime declaration: []const u8) type {
            for (Backends) |Backend| {
                if (sharesWithinDevice(Backend)) return @typeInfo(@TypeOf(@field(Backend, declaration))).@"fn".return_type.?;
            }
            return noreturn;
        }

        fn noteLoss(self: *Self, result: anytype) @TypeOf(result) {
            _ = result catch |err| {
                if (err == error.DeviceLost) self.device_lost = true;
                if (err == error.OutOfMemory) self.noteActiveDeviceReport();
            };
            return result;
        }

        fn noteActiveDeviceReport(self: *Self) void {
            switch (self.active) {
                .none => {},
                inline else => |*backend| self.noteDeviceReport(backend),
            }
        }

        fn noteDeviceReport(self: *Self, backend: anytype) void {
            if (comptime !@hasDecl(@TypeOf(backend.*), "zuiDeviceReport")) return;
            self.diagnostics.noteReport(backend.zuiDeviceReport());
        }
    };
}

fn backendTypes(comptime backends: anytype) []const type {
    const fields = @typeInfo(@TypeOf(backends)).@"struct".fields;
    if (fields.len == 0) @compileError("zui_gpu: Gpu names its backends, such as .{ zui_gpu.Recording(.{}) }, and got none");
    var types: [fields.len]type = undefined;
    for (fields, &types) |field, *Backend| {
        Backend.* = @field(backends, field.name);
        zui.checkGpu(Backend.*, contract);
    }
    const result = types;
    return &result;
}

fn sharesWithinDevice(comptime Backend: type) bool {
    return @hasDecl(Backend, "zui_sharing") and Backend.zui_sharing.contains(.within_device);
}

fn tenancyOf(comptime Backend: type) contract.TenancyKinds {
    return if (@hasDecl(Backend, "zui_tenancy")) Backend.zui_tenancy else .initEmpty();
}

fn adopts(comptime Backend: type, device: zui.AdoptedDevice) bool {
    if (comptime !tenancyOf(Backend).contains(.adopt)) return false;
    return device == @field(std.meta.Tag(zui.AdoptedDevice), @tagName(Backend.zui_api));
}

fn backendField(comptime index: usize) [:0]const u8 {
    return std.fmt.comptimePrint("backend_{d}", .{index});
}

fn ActiveBackend(comptime Backends: []const type) type {
    var names: [Backends.len + 1][]const u8 = undefined;
    var types: [Backends.len + 1]type = undefined;
    var values: [Backends.len + 1]u8 = undefined;
    names[0] = "none";
    types[0] = void;
    values[0] = 0;
    for (Backends, 1..) |Backend, index| {
        names[index] = backendField(index - 1);
        types[index] = Backend;
        values[index] = index;
    }
    const Tag = @Enum(u8, .exhaustive, &names, &values);
    return @Union(.auto, Tag, &names, &types, &@splat(.{}));
}

fn initialAttempts(comptime Backends: []const type) [Backends.len]Attempt {
    var attempts: [Backends.len]Attempt = undefined;
    for (Backends, &attempts) |Backend, *attempt| attempt.* = .{ .api = Backend.zui_api };
    return attempts;
}
