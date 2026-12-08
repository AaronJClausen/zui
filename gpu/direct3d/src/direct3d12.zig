const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const d3d12 = @import("d3d12.zig");
const Message = @import("message.zig").Message;

const Allocator = std.mem.Allocator;
const pipelines = zui_gpu.pipelines;
const Texture = zui_gpu.Texture;
const Buffer = zui_gpu.Buffer;
const Pipeline = zui_gpu.Pipeline;
const Swapchain = zui_gpu.Swapchain;
const PixelRegion = zui_gpu.PixelRegion;
const resource_state = d3d12.resource_state;

/// How long the backend waits for one of its own executes before the
/// device is taken as lost.
const frame_wait_milliseconds = 5000;
const max_texture_side = 16384;
const row_pitch_alignment = 256;
const placement_alignment = 512;
const widest_row_pitch = max_texture_side * 16;
const max_shader_visible_descriptors = 1_000_000;
const textures_parameter = 0;
const window_buffer_count = 2;
const first_uniforms_parameter = 1;
/// Set to "warp" to skip the hardware adapters and draw on WARP, the
/// software rasterizer every Windows has.
pub const forced_adapter_variable = "ZUI_DIRECT3D12_ADAPTER";

const color_inputs = inputElements(.color);
const extended_color_inputs = inputElements(.extended_color);

/// zui's GPU backend on Direct3D 12, which loads `d3d12.dll` and
/// `dxgi.dll` at run time and links nothing of either. It draws into
/// textures of its own, and an `offscreen` surface's swapchain is one; a
/// `win32` window's is shown through DirectComposition, `dcomp.dll` also
/// loaded at run time;
/// each pipeline is made from its `hlsl` code, DXBC compiled ahead of
/// time, through one root signature laid out as
/// `zui_gpu.pipelines.direct3d_registers` says. Every object it makes is
/// held in a table reserved at start and freed by `zuiStop`, and it waits
/// only on its own fence.
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu_direct3d.Direct3D12, zui_gpu.Recording(.{}) }) = .{};
/// try gpu.start(gpa, .{ .pipelines = &.{zui_gpu.pipelines.primitives(.{})} });
/// ```
pub const Direct3D12 = struct {
    const Self = @This();

    pub const zui_api: zui_gpu.Api = .direct3d12;
    pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .offscreen, .win32 });

    pub const zui_sharing: zui_gpu.SharingKinds = .initOne(.within_device);

    gpa: ?Allocator = null,
    device_state: enum { stopped, running, lost } = .stopped,
    library: ?d3d12.Library = null,
    window_library: ?d3d12.WindowLibrary = null,
    factory: ?*d3d12.Factory6 = null,
    device: ?*d3d12.Device = null,
    info_queue: ?*d3d12.InfoQueue = null,
    queue: ?*d3d12.CommandQueue = null,
    /// A direct queue for streams' producers; null unless the start asked
    /// to share.
    producer_queue: ?*d3d12.CommandQueue = null,
    shared_fences: []?FenceObject = &.{},
    fence: ?*d3d12.Fence = null,
    fence_event: ?d3d12.Event = null,
    command_list: ?*d3d12.GraphicsCommandList = null,
    root_signature: ?*d3d12.RootSignature = null,
    heaps: DescriptorHeaps = .{},
    /// A region of `slot_bytes` for each frame, written while it records.
    upload: ?MappedBuffer = null,
    readback: ?MappedBuffer = null,
    /// Zeros, at every uniform range a draw leaves unbound.
    unbound_uniforms: ?*d3d12.Resource = null,
    unbound_uniforms_address: u64 = 0,
    slot_bytes: u64 = 0,
    frames: []Frame = &.{},
    current_frame: usize = 0,
    /// What the command list holds while it records into the current
    /// frame; null while it is closed.
    recording: ?Recording = null,
    last_signaled: u64 = 0,
    textures: []?TextureObject = &.{},
    buffers: []?BufferObject = &.{},
    pipeline_states: []?PipelineObject = &.{},
    swapchains: []?SwapchainObject = &.{},
    /// Resources destroyed while an execute that uses them may still run.
    retired: []Retired = &.{},
    retired_count: usize = 0,
    capacities: zui_gpu.Capacities = .{},
    staged_bytes: u32 = 0,
    adapter_name: [128 * 3]u8 = undefined,
    adapter_name_len: usize = 0,
    /// Why the last call that failed did, with the debug layer's messages
    /// where validation found it installed.
    message: Message = .{},

    const FenceObject = struct {
        fence: *d3d12.Fence,
        /// The backend's fence value of the last execute that uses it.
        last_use: u64 = 0,
    };

    const Frame = struct {
        allocator: ?*d3d12.CommandAllocator = null,
        submitted_value: u64 = 0,
    };

    const Recording = struct {
        pipeline: ?*d3d12.PipelineState = null,
        table: ?TextureTable = null,
        tables_used: u32 = 0,
        upload_used: u64 = 0,
    };

    const TextureTable = struct {
        textures: [zui_gpu.max_texture_bindings]?Texture,
        handle: d3d12.GpuDescriptorHandle,
    };

    const MappedBuffer = struct {
        resource: *d3d12.Resource,
        bytes: [*]u8,
    };

    const DescriptorHeaps = struct {
        render_targets: ?*d3d12.DescriptorHeap = null,
        views: ?*d3d12.DescriptorHeap = null,
        shader_visible: ?*d3d12.DescriptorHeap = null,
        render_target_start: d3d12.CpuDescriptorHandle = .{ .ptr = 0 },
        view_start: d3d12.CpuDescriptorHandle = .{ .ptr = 0 },
        shader_visible_cpu_start: d3d12.CpuDescriptorHandle = .{ .ptr = 0 },
        shader_visible_gpu_start: d3d12.GpuDescriptorHandle = .{ .ptr = 0 },
        render_target_increment: u32 = 0,
        view_increment: u32 = 0,
        tables_per_frame: u32 = 0,
        /// The view of no texture, at each slot a draw leaves unbound.
        null_view: u32 = 0,

        fn renderTarget(heaps: *const DescriptorHeaps, descriptor: u32) d3d12.CpuDescriptorHandle {
            return heaps.render_target_start.offset(descriptor, heaps.render_target_increment);
        }

        fn view(heaps: *const DescriptorHeaps, descriptor: u32) d3d12.CpuDescriptorHandle {
            return heaps.view_start.offset(descriptor, heaps.view_increment);
        }
    };

    /// A resource with the state the commands recorded so far leave it
    /// in.
    const Tracked = struct {
        resource: *d3d12.Resource,
        state: d3d12.ResourceStates = resource_state.common,
        written_since_barrier: bool = false,
        /// The fence value of the last execute that uses it.
        last_use: u64 = 0,
    };

    const TextureObject = struct {
        description: zui_gpu.TextureDescription,
        tracked: Tracked,
        /// Its views' index in the view and render target heaps.
        descriptor: u32,
    };

    const BufferObject = struct {
        description: zui_gpu.BufferDescription,
        tracked: Tracked,
        address: u64,
    };

    const PipelineObject = struct {
        state: *d3d12.PipelineState,
        stride: u32,
        target_format: zui_gpu.TextureFormat,
    };

    const SwapchainObject = struct {
        description: zui_gpu.SwapchainDescription,
        images: SwapchainImages,
        presented: u32 = 0,
    };

    const SwapchainImages = union(enum) {
        offscreen: TextureObject,
        window: WindowSwapchain,
    };

    /// Its parts are null only while it is made, or, for its buffers,
    /// while they are resized.
    const WindowSwapchain = struct {
        window: d3d12.Handle,
        swapchain: ?*d3d12.SwapChain3 = null,
        composition: ?*d3d12.CompositionDevice = null,
        target: ?*d3d12.CompositionTarget = null,
        visual: ?*d3d12.CompositionVisual = null,
        buffers: [window_buffer_count]?Tracked = @splat(null),
        /// Its first buffer's view in the render target heap.
        first_descriptor: u32,
        /// The window's client size when the swapchain was made or last
        /// resized.
        client_size: [2]u32,

        fn currentIndex(window: *const WindowSwapchain) u32 {
            return window.swapchain.?.currentBackBufferIndex();
        }

        fn currentBuffer(window: *WindowSwapchain) *Tracked {
            return &window.buffers[window.currentIndex()].?;
        }

        fn release(window: *WindowSwapchain) void {
            if (window.visual) |visual| d3d12.release(visual);
            if (window.target) |target| d3d12.release(target);
            if (window.composition) |composition| d3d12.release(composition);
            for (window.buffers) |held| if (held) |buffer| d3d12.release(buffer.resource);
            if (window.swapchain) |swapchain| d3d12.release(swapchain);
        }
    };

    const Retired = struct {
        object: *d3d12.Unknown,
        last_use: u64,
    };

    const RenderTarget = struct {
        tracked: *Tracked,
        size: [2]u32,
        format: zui_gpu.TextureFormat,
        view: d3d12.CpuDescriptorHandle,
    };

    /// Transitions gathered and recorded together.
    const Barriers = struct {
        list: *d3d12.GraphicsCommandList,
        pending: [16]d3d12.ResourceBarrier = undefined,
        count: usize = 0,

        fn add(barriers: *Barriers, barrier: d3d12.ResourceBarrier) void {
            if (barriers.count == barriers.pending.len) barriers.flush();
            barriers.pending[barriers.count] = barrier;
            barriers.count += 1;
        }

        fn flush(barriers: *Barriers) void {
            barriers.list.resourceBarrier(barriers.pending[0..barriers.count]);
            barriers.count = 0;
        }

        fn transition(barriers: *Barriers, tracked: *Tracked, after: d3d12.ResourceStates, use: u64) void {
            tracked.last_use = use;
            if (tracked.state == after) return;
            barriers.add(.transition(tracked.resource, tracked.state, after));
            tracked.state = after;
            tracked.written_since_barrier = false;
        }

        fn prepareWrite(barriers: *Barriers, tracked: *Tracked, use: u64) void {
            if (tracked.state == resource_state.copy_dest and tracked.written_since_barrier) {
                // Two copies into one resource with no barrier between may land in either order.
                barriers.add(.transition(tracked.resource, resource_state.copy_dest, resource_state.common));
                barriers.add(.transition(tracked.resource, resource_state.common, resource_state.copy_dest));
            } else barriers.transition(tracked, resource_state.copy_dest, use);
            tracked.written_since_barrier = true;
            tracked.last_use = use;
        }
    };

    /// Where `StartOptions.validation` finds the debug layer installed, it
    /// is enabled for the process and its messages are read into
    /// `failureMessage()`; where it is not, the backend starts without it.
    /// `StartOptions.power` orders the hardware adapters; WARP is started
    /// where none makes a device at feature level 11_0, or where the
    /// environment variable `forced_adapter_variable` is "warp".
    pub fn zuiStart(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        self.* = .{ .capacities = options.capacities };
        if (!d3d12.is_windows) {
            self.message.set("Direct3D 12 is Windows' own", .{});
            return error.DriverMissing;
        } else {
            self.gpa = gpa;
            errdefer self.release();
            try self.startOnWindows(gpa, options);
            self.device_state = .running;
        }
    }

    fn startOnWindows(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        var missing: d3d12.Library.Missing = undefined;
        self.library = d3d12.Library.load(&missing) orelse {
            switch (missing) {
                .library => |name| self.message.set("{s} did not load", .{name}),
                .entry_point => |name| self.message.set("the system's Direct3D 12 has no {s}", .{name}),
            }
            return error.DriverMissing;
        };
        if (options.validation) self.enableDebugLayer();
        try self.makeDevice(options.power, options.validation);
        if (options.validation) {
            var info_queue: ?*d3d12.InfoQueue = null;
            if (d3d12.succeeded(self.device.?.queryInfoQueue(&info_queue))) self.info_queue = info_queue;
        }
        const shares = options.sharing.contains(.within_device);
        try self.reserveTables(gpa, shares);
        try self.makeQueue();
        if (shares) try self.startCheck(self.device.?.createCommandQueue(.{}, &self.producer_queue), "making the producers' command queue");
        try self.makeRootSignature();
        try self.makeDescriptorHeaps();
        try self.makeStagingBuffers();
    }

    fn enableDebugLayer(self: *Self) void {
        var debug: ?*d3d12.Debug = null;
        if (!d3d12.succeeded(self.library.?.getDebugInterface(&d3d12.Debug.iid, @ptrCast(&debug)))) return;
        debug.?.enableDebugLayer();
        d3d12.release(debug.?);
    }

    fn makeDevice(self: *Self, power: zui_gpu.PowerPreference, validation: bool) zui_gpu.StartError!void {
        const library = &self.library.?;
        var factory: ?*d3d12.Factory6 = null;
        var result = library.createFactory2(if (validation) d3d12.create_factory_debug else 0, &d3d12.Factory6.iid, @ptrCast(&factory));
        if (!d3d12.succeeded(result) and validation) result = library.createFactory2(0, &d3d12.Factory6.iid, @ptrCast(&factory));
        if (!d3d12.succeeded(result)) {
            self.message.set("DXGI 1.6 did not start (0x{x:0>8})", .{d3d12.bitsOf(result)});
            return error.DriverMissing;
        }
        self.factory = factory;
        if (!d3d12.environmentIs(forced_adapter_variable, "warp")) {
            const preference: d3d12.GpuPreference = switch (power) {
                .default => .unspecified,
                .low_power => .minimum_power,
                .high_performance => .high_performance,
            };
            var index: u32 = 0;
            while (true) : (index += 1) {
                var adapter: ?*d3d12.Adapter1 = null;
                if (!d3d12.succeeded(factory.?.enumAdapterByGpuPreference(index, preference, &adapter))) break;
                defer d3d12.release(adapter.?);
                const description = adapter.?.description() orelse continue;
                if (description.Flags & d3d12.adapter_flag_software != 0) continue;
                if (self.makeDeviceOn(adapter.?, &description)) return;
            }
        }
        var warp: ?*d3d12.Adapter1 = null;
        if (d3d12.succeeded(factory.?.enumWarpAdapter(&warp))) {
            defer d3d12.release(warp.?);
            if (warp.?.description()) |description| {
                if (self.makeDeviceOn(warp.?, &description)) return;
            }
        }
        self.message.set("no adapter, WARP among them, makes a Direct3D 12 device at feature level 11_0", .{});
        return error.NoSuitableAdapter;
    }

    fn makeDeviceOn(self: *Self, adapter: *d3d12.Adapter1, description: *const d3d12.AdapterDesc1) bool {
        var device: ?*d3d12.Device = null;
        if (!d3d12.succeeded(self.library.?.createDevice(adapter, d3d12.feature_level_11_0, &d3d12.Device.iid, @ptrCast(&device)))) return false;
        self.device = device;
        self.adapter_name_len = std.unicode.utf16LeToUtf8(&self.adapter_name, std.mem.sliceTo(&description.Description, 0)) catch 0;
        return true;
    }

    fn reserveTables(self: *Self, gpa: Allocator, shares: bool) Allocator.Error!void {
        const capacities = self.capacities;
        self.textures = try reserveTable(TextureObject, gpa, capacities.textures);
        self.buffers = try reserveTable(BufferObject, gpa, capacities.buffers);
        self.pipeline_states = try reserveTable(PipelineObject, gpa, capacities.pipelines);
        self.swapchains = try reserveTable(SwapchainObject, gpa, capacities.swapchains);
        self.frames = try gpa.alloc(Frame, @max(1, capacities.frames_in_flight));
        @memset(self.frames, .{});
        self.shared_fences = try reserveTable(FenceObject, gpa, if (shares) capacities.fences else 0);
        self.retired = try gpa.alloc(Retired, @as(usize, capacities.textures) + capacities.buffers + self.shared_fences.len + @as(usize, capacities.swapchains) * (window_buffer_count + 1) + 1);
    }

    fn reserveTable(comptime Entry: type, gpa: Allocator, capacity: u32) Allocator.Error![]?Entry {
        const table = try gpa.alloc(?Entry, capacity);
        @memset(table, null);
        return table;
    }

    fn makeQueue(self: *Self) zui_gpu.StartError!void {
        const device = self.device.?;
        try self.startCheck(device.createCommandQueue(.{}, &self.queue), "making the command queue");
        try self.startCheck(device.createFence(&self.fence), "making the fence");
        self.fence_event = d3d12.Event.create() orelse return error.OutOfMemory;
        for (self.frames) |*frame| try self.startCheck(device.createCommandAllocator(&frame.allocator), "making a command allocator");
        try self.startCheck(device.createCommandList(self.frames[0].allocator.?, &self.command_list), "making the command list");
        try self.startCheck(self.command_list.?.close(), "closing the command list");
    }

    fn makeRootSignature(self: *Self) zui_gpu.StartError!void {
        const space = pipelines.direct3d_registers.space;
        const texture_ranges = [1]d3d12.DescriptorRange{.{ .RangeType = d3d12.descriptor_range_type_srv, .NumDescriptors = zui_gpu.max_texture_bindings, .BaseShaderRegister = 0, .RegisterSpace = space }};
        var parameters: [1 + zui_gpu.max_uniform_bindings]d3d12.RootParameter = undefined;
        parameters[textures_parameter] = .{ .ParameterType = d3d12.root_parameter_type_descriptor_table, .parameter = .{ .DescriptorTable = .{ .NumDescriptorRanges = 1, .pDescriptorRanges = &texture_ranges } } };
        for (0..zui_gpu.max_uniform_bindings) |range| {
            parameters[first_uniforms_parameter + range] = .{ .ParameterType = d3d12.root_parameter_type_cbv, .parameter = .{ .Descriptor = .{ .ShaderRegister = @intCast(range), .RegisterSpace = space } } };
        }
        const clamp = d3d12.texture_address_mode_clamp;
        const samplers = [1]d3d12.StaticSamplerDesc{.{ .Filter = d3d12.filter_min_mag_mip_linear, .AddressU = clamp, .AddressV = clamp, .AddressW = clamp, .ShaderRegister = pipelines.direct3d_registers.sampler, .RegisterSpace = space }};
        const description: d3d12.RootSignatureDesc = .{
            .NumParameters = parameters.len,
            .pParameters = &parameters,
            .NumStaticSamplers = samplers.len,
            .pStaticSamplers = &samplers,
            .Flags = d3d12.root_signature_flag_allow_input_assembler_input_layout,
        };
        var serialized: ?*d3d12.Blob = null;
        var errors: ?*d3d12.Blob = null;
        const result = self.library.?.serializeRootSignature(&description, d3d12.root_signature_version_1, &serialized, &errors);
        defer if (errors) |blob| d3d12.release(blob);
        if (!d3d12.succeeded(result)) {
            self.message.set("the root signature does not serialize (0x{x:0>8}): {s}", .{ d3d12.bitsOf(result), if (errors) |blob| blob.bytes() else "" });
            return error.FeatureMissing;
        }
        defer d3d12.release(serialized.?);
        try self.startCheck(self.device.?.createRootSignature(serialized.?.bytes(), &self.root_signature), "making the root signature");
    }

    fn makeDescriptorHeaps(self: *Self) zui_gpu.StartError!void {
        const device = self.device.?;
        const heaps = &self.heaps;
        const render_targets = @as(u64, self.capacities.textures) + @as(u64, self.capacities.swapchains) * window_buffer_count;
        if (render_targets > std.math.maxInt(u32)) {
            self.message.set("{d} textures and {d} swapchains of {d} buffers each need {d} render target views, past a heap's", .{ self.capacities.textures, self.capacities.swapchains, window_buffer_count, render_targets });
            return error.FeatureMissing;
        }
        heaps.tables_per_frame = @max(1, self.capacities.draws);
        const shader_visible = @as(u64, self.frames.len) * heaps.tables_per_frame * zui_gpu.max_texture_bindings;
        if (shader_visible > max_shader_visible_descriptors) {
            self.message.set("{d} draws in each of {d} frames bind {d} texture views, past the {d} a shader-visible heap holds", .{ heaps.tables_per_frame, self.frames.len, shader_visible, max_shader_visible_descriptors });
            return error.FeatureMissing;
        }
        try self.startCheck(device.createDescriptorHeap(.{ .Type = .rtv, .NumDescriptors = @max(1, @as(u32, @intCast(render_targets))) }, &heaps.render_targets), "making the render target heap");
        try self.startCheck(device.createDescriptorHeap(.{ .Type = .cbv_srv_uav, .NumDescriptors = self.capacities.textures + 1 }, &heaps.views), "making the view heap");
        try self.startCheck(device.createDescriptorHeap(.{ .Type = .cbv_srv_uav, .NumDescriptors = @intCast(shader_visible), .Flags = d3d12.descriptor_heap_flag_shader_visible }, &heaps.shader_visible), "making the shader-visible heap");
        heaps.render_target_increment = device.descriptorIncrement(.rtv);
        heaps.view_increment = device.descriptorIncrement(.cbv_srv_uav);
        heaps.render_target_start = heaps.render_targets.?.cpuStart();
        heaps.view_start = heaps.views.?.cpuStart();
        heaps.shader_visible_cpu_start = heaps.shader_visible.?.cpuStart();
        heaps.shader_visible_gpu_start = heaps.shader_visible.?.gpuStart();
        heaps.null_view = self.capacities.textures;
        const null_view: d3d12.ShaderResourceViewDesc = .{ .Format = .r8g8b8a8_unorm };
        device.createShaderResourceView(null, &null_view, heaps.view(heaps.null_view));
    }

    fn makeStagingBuffers(self: *Self) zui_gpu.StartError!void {
        const device = self.device.?;
        self.slot_bytes = std.mem.alignForward(u64, @max(self.capacities.staging_bytes, widest_row_pitch), placement_alignment);
        self.upload = try self.makeMappedBuffer(.upload, self.slot_bytes * self.frames.len, resource_state.generic_read, .{ .Begin = 0, .End = 0 });
        self.readback = try self.makeMappedBuffer(.readback, self.slot_bytes, resource_state.copy_dest, null);
        try self.startCheck(device.createCommittedResource(.default, .buffer(zui_gpu.max_uniform_range), resource_state.common, &self.unbound_uniforms), "making the unbound uniforms");
        self.unbound_uniforms_address = self.unbound_uniforms.?.gpuAddress();
    }

    fn makeMappedBuffer(self: *Self, heap: d3d12.HeapType, size: u64, initial_state: d3d12.ResourceStates, read: ?d3d12.Range) zui_gpu.StartError!MappedBuffer {
        var resource: ?*d3d12.Resource = null;
        try self.startCheck(self.device.?.createCommittedResource(heap, .buffer(size), initial_state, &resource), "making a staging buffer");
        var bytes: ?[*]u8 = null;
        const result = resource.?.map(read, &bytes);
        if (!d3d12.succeeded(result)) {
            d3d12.release(resource.?);
            try self.startCheck(result, "mapping a staging buffer");
        }
        return .{ .resource = resource.?, .bytes = bytes.? };
    }

    fn startCheck(self: *Self, result: d3d12.HRESULT, comptime what: []const u8) zui_gpu.StartError!void {
        if (d3d12.succeeded(result)) return;
        if (result == d3d12.E_OUTOFMEMORY) return error.OutOfMemory;
        self.message.set(what ++ " failed (0x{x:0>8})", .{d3d12.bitsOf(result)});
        self.appendDriverMessages();
        return if (d3d12.isDeviceRemoval(result)) error.DeviceLost else error.FeatureMissing;
    }

    pub fn zuiStop(self: *Self) void {
        self.release();
    }

    /// Waits for its own executes, frees everything and leaves the backend
    /// stopped, its message kept, so a start that failed says why and a
    /// second release does nothing.
    fn release(self: *Self) void {
        defer {
            const message = self.message;
            self.* = .{ .message = message };
        }
        const gpa = self.gpa orelse return;
        if (self.recording != null) {
            _ = self.command_list.?.close();
            self.recording = null;
        }
        if (self.device_state == .running) self.waitFor(self.last_signaled) catch {};
        for (self.retired[0..self.retired_count]) |retired| d3d12.release(retired.object);
        for (self.textures) |held| if (held) |texture| d3d12.release(texture.tracked.resource);
        for (self.swapchains) |*held| if (held.*) |*swapchain| switch (swapchain.images) {
            .offscreen => |image| d3d12.release(image.tracked.resource),
            .window => |*window| window.release(),
        };
        for (self.buffers) |held| if (held) |buffer| d3d12.release(buffer.tracked.resource);
        for (self.pipeline_states) |held| if (held) |pipeline| d3d12.release(pipeline.state);
        if (self.unbound_uniforms) |resource| d3d12.release(resource);
        if (self.upload) |mapped| d3d12.release(mapped.resource);
        if (self.readback) |mapped| d3d12.release(mapped.resource);
        if (self.heaps.shader_visible) |heap| d3d12.release(heap);
        if (self.heaps.views) |heap| d3d12.release(heap);
        if (self.heaps.render_targets) |heap| d3d12.release(heap);
        if (self.root_signature) |signature| d3d12.release(signature);
        if (self.command_list) |list| d3d12.release(list);
        for (self.frames) |frame| if (frame.allocator) |allocator| d3d12.release(allocator);
        for (self.shared_fences) |held| if (held) |shared| d3d12.release(shared.fence);
        if (self.fence) |fence| d3d12.release(fence);
        if (self.fence_event) |event| event.destroy();
        if (self.producer_queue) |queue| d3d12.release(queue);
        if (self.queue) |queue| d3d12.release(queue);
        if (self.info_queue) |info_queue| d3d12.release(info_queue);
        if (self.device) |device| d3d12.release(device);
        if (self.factory) |factory| d3d12.release(factory);
        if (self.window_library) |*library| library.unload();
        if (self.library) |*library| library.unload();
        gpa.free(self.textures);
        gpa.free(self.buffers);
        gpa.free(self.pipeline_states);
        gpa.free(self.swapchains);
        gpa.free(self.frames);
        gpa.free(self.retired);
        gpa.free(self.shared_fences);
    }

    /// Why the last call that failed did: start's reason, a pipeline the
    /// device refused, or a lost device's. Valid until the next call.
    pub fn failureMessage(self: *const Self) []const u8 {
        return self.message.text();
    }

    /// The errors the debug layer has reported since the backend started
    /// with `StartOptions.validation`, or since the last call that failed;
    /// 0 without the layer.
    pub fn validationErrorCount(self: *Self) u64 {
        const info_queue = self.info_queue orelse return 0;
        var storage: [4096]u8 align(@alignOf(d3d12.Message)) = undefined;
        var errors: u64 = 0;
        for (0..info_queue.storedCount()) |index| {
            const message = info_queue.message(index, &storage) orelse continue;
            if (message.Severity <= d3d12.message_severity_error) errors += 1;
        }
        return errors;
    }

    pub fn zuiCapabilities(self: *const Self) zui_gpu.Capabilities {
        std.debug.assert(self.device_state != .stopped);
        return .{
            .api = zui_api,
            .adapter = self.adapter_name[0..self.adapter_name_len],
            .max_texture_side = max_texture_side,
            .sampled_formats = .initFull(),
            .render_target_formats = .initFull(),
            .output_formats = .initFull(),
            .read_back = true,
            .sharing = if (self.producer_queue != null) .initOne(.within_device) else .initEmpty(),
        };
    }

    pub fn zuiCreateFence(self: *Self, fence: zui_gpu.Fence) zui_gpu.ResourceError!void {
        try self.expectRunning();
        if (self.producer_queue == null) return error.Unsupported;
        const slot = self.fenceSlot(fence);
        if (slot.* != null) violation("fence {d} is made twice", .{@intFromEnum(fence)});
        var made: ?*d3d12.Fence = null;
        try self.resourceCheck(self.device.?.createFence(&made));
        slot.* = .{ .fence = made.? };
    }

    pub fn zuiDestroyFence(self: *Self, fence: zui_gpu.Fence) void {
        const held = self.fenceAt(fence).*;
        self.fenceSlot(fence).* = null;
        self.retireObject(d3d12.Unknown.of(held.fence), held.last_use);
    }

    pub fn zuiFenceCompleted(self: *Self, fence: zui_gpu.Fence) u64 {
        return self.fenceAt(fence).fence.completedValue();
    }

    pub fn zuiNativeDevice(self: *Self) zui_gpu.NativeDevice {
        return .{ .direct3d12 = .{ .device = @intFromPtr(self.device.?), .queue = @intFromPtr(self.producer_queue.?) } };
    }

    pub fn zuiNativeTexture(self: *Self, texture: Texture) zui_gpu.NativeTexture {
        return .{ .texture = @intFromPtr(self.textureAt(texture).tracked.resource) };
    }

    pub fn zuiNativeFence(self: *Self, fence: zui_gpu.Fence) u64 {
        return @intFromPtr(self.fenceAt(fence).fence);
    }

    pub fn zuiProducerFinished(self: *Self, signal: zui_gpu.FenceValue, _: u64) bool {
        return self.zuiFenceCompleted(signal.fence) >= signal.value;
    }

    fn fenceSlot(self: *const Self, fence: zui_gpu.Fence) *?FenceObject {
        const index = @intFromEnum(fence);
        if (index >= self.shared_fences.len) violation("fence {d} is past its capacity of {d}", .{ index, self.shared_fences.len });
        return &self.shared_fences[index];
    }

    fn fenceAt(self: *const Self, fence: zui_gpu.Fence) *FenceObject {
        if (self.fenceSlot(fence).*) |*held| return held;
        violation("fence {d} was not made", .{@intFromEnum(fence)});
    }

    pub fn zuiCreatePipeline(self: *Self, pipeline: Pipeline, description: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void {
        try self.expectRunning();
        const index = @intFromEnum(pipeline);
        if (index >= self.pipeline_states.len) violation("pipeline {d} is past its capacity of {d}", .{ index, self.pipeline_states.len });
        const slot = &self.pipeline_states[index];
        if (slot.* != null) violation("pipeline {d} is made twice", .{index});
        const code = description.codeFor(.hlsl) orelse return error.ShaderMissing;
        const inputs: []const d3d12.InputElementDesc = switch (description.instance_stride) {
            0 => &.{},
            pipelines.instanceStride(.color) => &color_inputs,
            pipelines.instanceStride(.extended_color) => &extended_color_inputs,
            else => {
                self.message.set("{s}: instances of {d} bytes are no primitive's", .{ description.name, description.instance_stride });
                return error.PipelineRejected;
            },
        };
        var blend_state: d3d12.BlendDesc = .{};
        blend_state.RenderTarget[0] = switch (description.blend) {
            .premultiplied_over => .{ .BlendEnable = 1, .SrcBlend = .one, .DestBlend = .inv_src_alpha, .SrcBlendAlpha = .one, .DestBlendAlpha = .inv_src_alpha },
            .replace => .{ .BlendEnable = 1, .SrcBlend = .zero, .DestBlend = .inv_src_alpha, .SrcBlendAlpha = .zero, .DestBlendAlpha = .inv_src_alpha },
        };
        var target_formats: [8]d3d12.Format = @splat(.unknown);
        target_formats[0] = dxgiFormat(description.target_format);
        const state_description: d3d12.GraphicsPipelineStateDesc = .{
            .pRootSignature = self.root_signature.?,
            .VS = .of(code.vertex.code),
            .PS = .of(code.fragment.code),
            .BlendState = blend_state,
            .InputLayout = .{ .pInputElementDescs = if (inputs.len == 0) null else inputs.ptr, .NumElements = @intCast(inputs.len) },
            .RTVFormats = target_formats,
        };
        var state: ?*d3d12.PipelineState = null;
        const result = self.device.?.createGraphicsPipelineState(&state_description, &state);
        if (!d3d12.succeeded(result)) {
            if (result == d3d12.E_OUTOFMEMORY) return error.OutOfMemory;
            if (d3d12.isDeviceRemoval(result)) return self.lose("making a pipeline", result);
            self.message.set("{s}: the device refused it (0x{x:0>8})", .{ description.name, d3d12.bitsOf(result) });
            self.appendDriverMessages();
            return error.PipelineRejected;
        }
        slot.* = .{ .state = state.?, .stride = description.instance_stride, .target_format = description.target_format };
    }

    pub fn zuiCreateTexture(self: *Self, texture: Texture, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const slot = self.textureSlot(texture);
        if (slot.* != null) violation("texture {d} is made twice", .{@intFromEnum(texture)});
        if (!self.zuiCapabilities().allows(description)) return error.Unsupported;
        slot.* = try self.makeTexture(description, @intFromEnum(texture));
    }

    fn makeTexture(self: *Self, description: zui_gpu.TextureDescription, descriptor: u32) zui_gpu.ResourceError!TextureObject {
        const device = self.device.?;
        const is_drawn_into = description.uses.contains(.render_target) or description.uses.contains(.drawn_into);
        const flags: u32 = if (is_drawn_into) d3d12.resource_flag_allow_render_target else 0;
        var resource: ?*d3d12.Resource = null;
        try self.resourceCheck(device.createCommittedResource(.default, .texture(description.size, dxgiFormat(description.format), flags), resource_state.common, &resource));
        if (description.uses.contains(.sampled)) device.createShaderResourceView(resource.?, null, self.heaps.view(descriptor));
        if (description.uses.contains(.render_target)) device.createRenderTargetView(resource.?, self.heaps.renderTarget(descriptor));
        return .{ .description = description, .tracked = .{ .resource = resource.? }, .descriptor = descriptor };
    }

    fn resourceCheck(self: *Self, result: d3d12.HRESULT) zui_gpu.ResourceError!void {
        if (d3d12.succeeded(result)) return;
        if (result == d3d12.E_OUTOFMEMORY) return error.OutOfMemory;
        if (d3d12.isDeviceRemoval(result)) return self.lose("making a resource", result);
        self.message.set("the device made no resource (0x{x:0>8})", .{d3d12.bitsOf(result)});
        self.appendDriverMessages();
        return error.Unsupported;
    }

    /// The texels reach the texture in order with the executes around the
    /// write.
    pub fn zuiWriteTexture(self: *Self, texture: Texture, region: PixelRegion, texels: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const held = self.textureAt(texture);
        expectRegion(held.description.size, held.description.format, region, texels.len);
        try self.countStaged(texels.len);
        if (region.width == 0 or region.height == 0) return;
        const format = held.description.format;
        const row_bytes = region.width * format.bytesPerTexel();
        const row_pitch = std.mem.alignForward(u32, row_bytes, row_pitch_alignment);
        var row: u32 = 0;
        while (row < region.height) {
            const list = try self.record();
            const recording = &self.recording.?;
            const start = std.mem.alignForward(u64, recording.upload_used, placement_alignment);
            const rows_fitting = if (start >= self.slot_bytes) 0 else (self.slot_bytes - start) / row_pitch;
            if (rows_fitting == 0) {
                try self.submit();
                continue;
            }
            const rows: u32 = @intCast(@min(region.height - row, rows_fitting));
            const offset = self.current_frame * self.slot_bytes + start;
            const upload = self.upload.?;
            for (0..rows) |band_row| {
                @memcpy(upload.bytes[offset + band_row * row_pitch ..][0..row_bytes], texels[(row + band_row) * row_bytes ..][0..row_bytes]);
            }
            var barriers: Barriers = .{ .list = list };
            barriers.prepareWrite(&held.tracked, self.pendingValue());
            barriers.flush();
            const footprint: d3d12.PlacedSubresourceFootprint = .{ .Offset = offset, .Footprint = .{ .Format = dxgiFormat(format), .Width = region.width, .Height = rows, .RowPitch = row_pitch } };
            list.copyTextureRegion(.subresource(held.tracked.resource), region.x, region.y + row, .placed(upload.resource, footprint), null);
            recording.upload_used = start + @as(u64, rows) * row_pitch;
            row += rows;
        }
    }

    pub fn zuiDestroyTexture(self: *Self, texture: Texture) void {
        const held = self.textureAt(texture).*;
        self.textures[@intFromEnum(texture)] = null;
        self.retire(held.tracked);
    }

    pub fn zuiCreateBuffer(self: *Self, buffer: Buffer, description: zui_gpu.BufferDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const index = @intFromEnum(buffer);
        if (index >= self.buffers.len) violation("buffer {d} is past its capacity of {d}", .{ index, self.buffers.len });
        const slot = &self.buffers[index];
        if (slot.* != null) violation("buffer {d} is made twice", .{index});
        if (description.size == 0) return error.Unsupported;
        // A constant buffer is read as far as its block reaches, past the range bound, and a read past the resource is undefined.
        const size: u64 = switch (description.use) {
            .instances => description.size,
            .uniforms => std.mem.alignForward(u64, description.size, zui_gpu.uniform_alignment) + zui_gpu.max_uniform_range,
        };
        var resource: ?*d3d12.Resource = null;
        try self.resourceCheck(self.device.?.createCommittedResource(.default, .buffer(size), resource_state.common, &resource));
        slot.* = .{ .description = description, .tracked = .{ .resource = resource.? }, .address = resource.?.gpuAddress() };
    }

    pub fn zuiWriteBuffer(self: *Self, buffer: Buffer, offset: u32, bytes: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const held = self.bufferAt(buffer);
        const size = held.description.size;
        if (offset > size or bytes.len > size - offset) violation("a write of {d} bytes at {d} into buffer {d} of {d}", .{ bytes.len, offset, @intFromEnum(buffer), size });
        try self.countStaged(bytes.len);
        var written: usize = 0;
        while (written < bytes.len) {
            const list = try self.record();
            const recording = &self.recording.?;
            const start = std.mem.alignForward(u64, recording.upload_used, 16);
            if (start >= self.slot_bytes) {
                try self.submit();
                continue;
            }
            const chunk: usize = @intCast(@min(bytes.len - written, self.slot_bytes - start));
            const upload = self.upload.?;
            const source_offset = self.current_frame * self.slot_bytes + start;
            @memcpy(upload.bytes[source_offset..][0..chunk], bytes[written..][0..chunk]);
            var barriers: Barriers = .{ .list = list };
            barriers.prepareWrite(&held.tracked, self.pendingValue());
            barriers.flush();
            list.copyBufferRegion(held.tracked.resource, offset + written, upload.resource, source_offset, chunk);
            recording.upload_used = start + chunk;
            written += chunk;
        }
    }

    pub fn zuiDestroyBuffer(self: *Self, buffer: Buffer) void {
        const held = self.bufferAt(buffer).*;
        self.buffers[@intFromEnum(buffer)] = null;
        self.retire(held.tracked);
    }

    /// An `offscreen` surface's swapchain is a texture of its own, read
    /// with `readSwapchain`. A `win32` window's is a flip-model swapchain
    /// of `window_buffer_count` buffers on the backend's queue, shown
    /// through a DirectComposition visual, which keeps its alpha where it is
    /// `transparent`; `dcomp.dll` and `user32.dll` are opened with the
    /// first. An `sdr` swapchain is `rgba8_unorm`, a `scrgb_fp16` one
    /// `rgba16_float` in linear scRGB.
    pub fn zuiCreateSwapchain(self: *Self, swapchain: Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const index = @intFromEnum(swapchain);
        if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
        const slot = &self.swapchains[index];
        if (slot.* != null) violation("swapchain {d} is made twice", .{index});
        const images: SwapchainImages = switch (surface.kind()) {
            .offscreen => .{ .offscreen = try self.makeSwapchainImage(description, index) },
            .win32 => .{ .window = try self.makeWindowSwapchain(surface.path.native_window.win32.hwnd, description, index) },
            else => |kind| {
                self.message.set("a {t} surface is not one Direct3D 12 presents to", .{kind});
                return error.SurfaceUnsupported;
            },
        };
        slot.* = .{ .description = description, .images = images };
    }

    fn makeSwapchainImage(self: *Self, description: zui_gpu.SwapchainDescription, index: usize) zui_gpu.SwapchainError!TextureObject {
        const texture: zui_gpu.TextureDescription = .{ .size = description.size, .format = swapchainTextureFormat(description.format), .uses = .initMany(&.{ .render_target, .read_back }) };
        if (!self.zuiCapabilities().allows(texture)) {
            self.message.set("a swapchain of {d} × {d} is past the largest texture", .{ description.size[0], description.size[1] });
            return error.SurfaceUnsupported;
        }
        return self.makeTexture(texture, self.firstSwapchainDescriptor(index)) catch |err| switch (err) {
            error.Unsupported => error.SurfaceUnsupported,
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
        };
    }

    fn firstSwapchainDescriptor(self: *const Self, index: usize) u32 {
        return @intCast(self.textures.len + index * window_buffer_count);
    }

    fn makeWindowSwapchain(self: *Self, window: d3d12.Handle, description: zui_gpu.SwapchainDescription, index: usize) zui_gpu.SwapchainError!WindowSwapchain {
        const library = try self.windowLibrary();
        try self.expectWindow(window);
        try self.expectWindowSize(description.size);
        var made: WindowSwapchain = .{ .window = window, .first_descriptor = self.firstSwapchainDescriptor(index), .client_size = library.clientSize(window) orelse .{ 0, 0 } };
        errdefer made.release();
        const swapchain_description: d3d12.SwapChainDesc1 = .{
            .Width = description.size[0],
            .Height = description.size[1],
            .Format = dxgiFormat(swapchainTextureFormat(description.format)),
            .BufferCount = window_buffer_count,
            .AlphaMode = if (description.transparent) .premultiplied else .ignore,
        };
        var first_interface: ?*d3d12.SwapChain3 = null;
        try self.swapchainCheck(self.factory.?.createSwapChainForComposition(self.queue.?, &swapchain_description, &first_interface), "making a window's swapchain");
        defer d3d12.release(first_interface.?);
        try self.swapchainCheck(first_interface.?.queryThird(&made.swapchain), "asking a window's swapchain for IDXGISwapChain3");
        const swapchain = made.swapchain.?;
        if (description.format == .scrgb_fp16) try self.swapchainCheck(swapchain.setColorSpace(.rgb_full_g10_none_p709), "setting a window's swapchain to scRGB");
        try self.swapchainCheck(library.createDevice(&made.composition), "making a DirectComposition device");
        const composition = made.composition.?;
        const targeted = composition.createTargetForWindow(window, &made.target);
        if (!d3d12.succeeded(targeted)) try self.expectWindow(window);
        try self.swapchainCheck(targeted, "making the window a DirectComposition target");
        try self.swapchainCheck(composition.createVisual(&made.visual), "making a DirectComposition visual");
        try self.swapchainCheck(made.visual.?.setContent(swapchain), "showing a swapchain in a DirectComposition visual");
        try self.swapchainCheck(made.target.?.setRoot(made.visual.?), "showing a DirectComposition visual in the window");
        try self.swapchainCheck(composition.commit(), "committing the window's DirectComposition");
        try self.takeBuffers(&made);
        return made;
    }

    /// DirectComposition and user32, opened with the first window's
    /// swapchain and kept until `zuiStop`.
    fn windowLibrary(self: *Self) error{SurfaceUnsupported}!*const d3d12.WindowLibrary {
        if (self.window_library == null) {
            var missing: d3d12.Library.Missing = undefined;
            self.window_library = d3d12.WindowLibrary.load(&missing) orelse {
                switch (missing) {
                    .library => |name| self.message.set("{s} did not load, so no window's swapchain is made", .{name}),
                    .entry_point => |name| self.message.set("the system has no {s}, so no window's swapchain is made", .{name}),
                }
                return error.SurfaceUnsupported;
            };
        }
        return &self.window_library.?;
    }

    fn expectWindow(self: *Self, window: d3d12.Handle) error{SurfaceLost}!void {
        if (self.window_library.?.windowExists(window)) return;
        self.message.set("the swapchain's window is gone", .{});
        return error.SurfaceLost;
    }

    fn expectWindowSize(self: *Self, size: [2]u32) error{SurfaceUnsupported}!void {
        if (size[0] != 0 and size[1] != 0 and size[0] <= max_texture_side and size[1] <= max_texture_side) return;
        self.message.set("a window's swapchain of {d} × {d} is empty or past the largest texture", .{ size[0], size[1] });
        return error.SurfaceUnsupported;
    }

    /// Each buffer of the swapchain, with its render target view.
    fn takeBuffers(self: *Self, window: *WindowSwapchain) zui_gpu.SwapchainError!void {
        for (&window.buffers, 0..) |*held, buffer| {
            var resource: ?*d3d12.Resource = null;
            try self.swapchainCheck(window.swapchain.?.buffer(@intCast(buffer), &resource), "taking a window's swapchain's buffer");
            held.* = .{ .resource = resource.? };
            self.device.?.createRenderTargetView(resource.?, self.heaps.renderTarget(window.first_descriptor + @as(u32, @intCast(buffer))));
        }
    }

    fn swapchainCheck(self: *Self, result: d3d12.HRESULT, comptime what: []const u8) zui_gpu.SwapchainError!void {
        if (d3d12.succeeded(result)) return;
        if (d3d12.isDeviceRemoval(result)) return self.lose(what, result);
        self.message.set(what ++ " failed (0x{x:0>8})", .{d3d12.bitsOf(result)});
        self.appendDriverMessages();
        return if (result == d3d12.E_OUTOFMEMORY) error.OutOfMemory else error.SurfaceUnsupported;
    }

    /// An `offscreen` swapchain's image is made again at `size`. A
    /// window's waits for its own buffers' last executes and presents
    /// alone, never for the queue to empty, and resizes its buffers; one
    /// DXGI refuses keeps its old size and is still drawn into, saying why.
    pub fn zuiResizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        switch (held.images) {
            .offscreen => |*image| {
                var description = held.description;
                description.size = size;
                const resized = try self.makeSwapchainImage(description, @intFromEnum(swapchain));
                self.retire(image.tracked);
                image.* = resized;
            },
            .window => |*window| try self.resizeWindow(window, held.description.format, size),
        }
        held.description.size = size;
    }

    fn resizeWindow(self: *Self, window: *WindowSwapchain, output: zui.OutputFormat, size: [2]u32) zui_gpu.SwapchainError!void {
        try self.expectWindow(window.window);
        try self.expectWindowSize(size);
        if (self.recording != null) try self.submit();
        var last_use: u64 = 0;
        for (window.buffers) |held| last_use = @max(last_use, held.?.last_use);
        try self.waitFor(last_use);
        for (&window.buffers) |*held| {
            d3d12.release(held.*.?.resource);
            held.* = null;
        }
        const result = window.swapchain.?.resizeBuffers(size, dxgiFormat(swapchainTextureFormat(output)));
        if (d3d12.isDeviceRemoval(result)) return self.lose("resizing a window's swapchain", result);
        if (!d3d12.succeeded(result)) {
            self.message.set("resizing a window's swapchain to {d} × {d} failed (0x{x:0>8})", .{ size[0], size[1], d3d12.bitsOf(result) });
            self.appendDriverMessages();
        }
        self.takeBuffers(window) catch {
            self.device_state = .lost;
            return error.DeviceLost;
        };
        if (!d3d12.succeeded(result)) return if (result == d3d12.E_OUTOFMEMORY) error.OutOfMemory else error.SurfaceUnsupported;
        window.client_size = self.window_library.?.clientSize(window.window) orelse .{ 0, 0 };
    }

    /// Released once the last execute or present that uses it has finished.
    pub fn zuiDestroySwapchain(self: *Self, swapchain: Swapchain) void {
        const held = self.swapchainAt(swapchain).*;
        self.swapchains[@intFromEnum(swapchain)] = null;
        switch (held.images) {
            .offscreen => |image| self.retire(image.tracked),
            .window => |window| {
                d3d12.release(window.visual.?);
                d3d12.release(window.target.?);
                d3d12.release(window.composition.?);
                var last_use: u64 = 0;
                for (window.buffers) |held_buffer| if (held_buffer) |buffer| {
                    last_use = @max(last_use, buffer.last_use);
                    self.retire(buffer);
                };
                self.retireObject(d3d12.Unknown.of(window.swapchain.?), last_use);
            },
        }
    }

    /// An `offscreen` swapchain's image is drawn once its execute runs, so
    /// presenting it only counts it. A window's current buffer is presented
    /// at the display's next refresh; then the window's size is compared
    /// with its size when the swapchain was made or last resized, and
    /// `error.OutOfDate` returned where it changed. A window that is gone
    /// is `error.SurfaceLost`, and nothing is presented.
    pub fn zuiPresent(self: *Self, swapchain: Swapchain) zui_gpu.PresentError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        switch (held.images) {
            .offscreen => held.presented += 1,
            .window => |*window| {
                try self.expectWindow(window.window);
                try self.presentWindow(window);
                held.presented += 1;
                const client_size = self.window_library.?.clientSize(window.window) orelse {
                    self.message.set("the swapchain's window is gone", .{});
                    return error.SurfaceLost;
                };
                if (!std.mem.eql(u32, &client_size, &window.client_size)) {
                    self.message.set("the window is {d} × {d}, and was {d} × {d} when its swapchain was made or resized", .{ client_size[0], client_size[1], window.client_size[0], window.client_size[1] });
                    return error.OutOfDate;
                }
            },
        }
    }

    /// The current buffer back in the state a present takes, presented
    /// with the display's refresh, and the fence signalled after it, so a
    /// resize waits for this present alone.
    fn presentWindow(self: *Self, window: *WindowSwapchain) error{DeviceLost}!void {
        const tracked = window.currentBuffer();
        if (self.recording != null or tracked.state != resource_state.common) {
            const list = try self.record();
            var barriers: Barriers = .{ .list = list };
            barriers.transition(tracked, resource_state.common, self.pendingValue());
            barriers.flush();
            try self.submit();
        }
        try self.check(window.swapchain.?.present(1), "presenting a window's swapchain");
        const value = self.pendingValue();
        try self.check(self.queue.?.signal(self.fence.?, value), "signalling the fence after a present");
        self.last_signaled = value;
        tracked.last_use = value;
    }

    pub fn presentedCount(self: *const Self, swapchain: Swapchain) u32 {
        return self.swapchainAt(swapchain).presented;
    }

    /// What was last drawn into `swapchain`'s image, or a window's
    /// current buffer before it is presented, as `zuiReadTexture` reads a
    /// texture.
    pub fn readSwapchain(self: *Self, swapchain: Swapchain, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        const tracked = switch (held.images) {
            .offscreen => |*image| &image.tracked,
            .window => |*window| window.currentBuffer(),
        };
        try self.readTexels(tracked, held.description.size, swapchainTextureFormat(held.description.format), region, into);
    }

    /// Waits for every execute before it, through the backend's own fence.
    pub fn zuiReadTexture(self: *Self, texture: Texture, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.textureAt(texture);
        if (!held.description.uses.contains(.read_back)) violation("texture {d} is read back without .read_back", .{@intFromEnum(texture)});
        try self.readTexels(&held.tracked, held.description.size, held.description.format, region, into);
    }

    /// Copied into the readback buffer as many rows at a time as it holds,
    /// each band waited for.
    fn readTexels(self: *Self, tracked: *Tracked, size: [2]u32, format: zui_gpu.TextureFormat, region: PixelRegion, into: []u8) error{DeviceLost}!void {
        expectRegion(size, format, region, into.len);
        if (region.width == 0 or region.height == 0) return;
        const row_bytes = region.width * format.bytesPerTexel();
        const row_pitch = std.mem.alignForward(u32, row_bytes, row_pitch_alignment);
        const rows_per_band: u32 = @intCast(self.slot_bytes / row_pitch);
        const readback = self.readback.?;
        var row: u32 = 0;
        while (row < region.height) {
            const rows = @min(region.height - row, rows_per_band);
            const list = try self.record();
            var barriers: Barriers = .{ .list = list };
            barriers.transition(tracked, resource_state.copy_source, self.pendingValue());
            barriers.flush();
            const footprint: d3d12.PlacedSubresourceFootprint = .{ .Offset = 0, .Footprint = .{ .Format = dxgiFormat(format), .Width = region.width, .Height = rows, .RowPitch = row_pitch } };
            const band: d3d12.Box = .{ .left = region.x, .top = region.y + row, .right = region.x + region.width, .bottom = region.y + row + rows };
            list.copyTextureRegion(.placed(readback.resource, footprint), 0, 0, .subresource(tracked.resource), band);
            try self.submit();
            try self.waitFor(self.last_signaled);
            for (0..rows) |band_row| {
                @memcpy(into[(row + band_row) * row_bytes ..][0..row_bytes], readback.bytes[band_row * row_pitch ..][0..row_bytes]);
            }
            row += rows;
        }
    }

    /// Records the passes after the writes before them, and submits them
    /// with a signal of the backend's fence. The next execute past
    /// `Capacities.frames_in_flight` waits for the oldest, at most 5 s
    /// before the device is taken as lost.
    pub fn zuiExecute(self: *Self, passes: []const zui_gpu.Pass) zui_gpu.ExecuteError!void {
        try self.expectRunning();
        if (passes.len > self.capacities.passes) violation("an execute of {d} passes, past its capacity of {d}", .{ passes.len, self.capacities.passes });
        var draw_count: usize = 0;
        for (passes) |*pass| {
            draw_count += pass.draws.len;
        }
        if (draw_count > self.capacities.draws) violation("an execute of {d} draws, past its capacity of {d}", .{ draw_count, self.capacities.draws });
        self.staged_bytes = 0;
        if (passes.len == 0 and self.recording == null) return;
        const list = try self.record();
        for (passes) |*pass| self.recordPass(list, pass);
        self.returnToProducers(list, passes);
        try self.submitPasses(passes);
    }

    /// A producer on another queue takes each texture it draws into from
    /// the common state.
    fn returnToProducers(self: *Self, list: *d3d12.GraphicsCommandList, passes: []const zui_gpu.Pass) void {
        if (self.producer_queue == null) return;
        var barriers: Barriers = .{ .list = list };
        for (passes) |*pass| for (pass.draws) |*draw| for (draw.textures) |bound| {
            const held = self.textureAt(bound orelse continue);
            if (held.description.uses.contains(.drawn_into)) barriers.transition(&held.tracked, resource_state.common, self.pendingValue());
        };
        barriers.flush();
    }

    fn recordPass(self: *Self, list: *d3d12.GraphicsCommandList, pass: *const zui_gpu.Pass) void {
        const use = self.pendingValue();
        const target = self.targetOf(pass.target);
        var barriers: Barriers = .{ .list = list };
        barriers.transition(target.tracked, resource_state.render_target, use);
        for (pass.draws) |*draw| {
            for (draw.textures) |bound| {
                const texture = bound orelse continue;
                const held = self.textureAt(texture);
                if (!held.description.uses.contains(.sampled)) violation("texture {d} is sampled without .sampled", .{@intFromEnum(texture)});
                if (&held.tracked == target.tracked) violation("texture {d} is sampled by the pass that draws into it", .{@intFromEnum(texture)});
                barriers.transition(&held.tracked, resource_state.shader_resource, use);
            }
            for (draw.uniforms) |bound| {
                const range = bound orelse continue;
                barriers.transition(&self.expectRange(range, .uniforms).tracked, resource_state.vertex_and_constant_buffer, use);
            }
            if (draw.instances) |range| barriers.transition(&self.expectRange(range, .instances).tracked, resource_state.vertex_and_constant_buffer, use);
        }
        barriers.flush();
        list.setRenderTarget(target.view);
        list.setViewport(.{ .Width = @floatFromInt(target.size[0]), .Height = @floatFromInt(target.size[1]) });
        switch (pass.load) {
            .keep => {},
            .clear => |color| list.clearRenderTargetView(target.view, color),
        }
        for (pass.draws) |*draw| self.recordDraw(list, draw, &target);
    }

    fn recordDraw(self: *Self, list: *d3d12.GraphicsCommandList, draw: *const zui_gpu.Draw, target: *const RenderTarget) void {
        const pipeline = self.pipelineAt(draw.pipeline);
        if (pipeline.target_format != target.format) violation("pipeline {d} draws {t} into a {t} target", .{ @intFromEnum(draw.pipeline), pipeline.target_format, target.format });
        const recording = &self.recording.?;
        if (recording.pipeline != pipeline.state) {
            list.setPipelineState(pipeline.state);
            recording.pipeline = pipeline.state;
        }
        const scissor = draw.scissor orelse PixelRegion.whole(target.size);
        if (!scissor.fitsIn(target.size)) violation("a scissor outside its target", .{});
        list.setScissorRect(.{ .left = @intCast(scissor.x), .top = @intCast(scissor.y), .right = @intCast(scissor.x + scissor.width), .bottom = @intCast(scissor.y + scissor.height) });
        list.setGraphicsRootDescriptorTable(textures_parameter, self.textureTable(&draw.textures));
        for (draw.uniforms, 0..) |bound, binding| {
            const address = if (bound) |range| address: {
                if (range.offset % zui_gpu.uniform_alignment != 0 or range.size > zui_gpu.max_uniform_range) violation("uniforms at {d}, {d} long", .{ range.offset, range.size });
                break :address self.expectRange(range, .uniforms).address + range.offset;
            } else self.unbound_uniforms_address;
            list.setGraphicsRootConstantBufferView(@intCast(first_uniforms_parameter + binding), address);
        }
        if (pipeline.stride != 0) if (draw.instances) |range| {
            const held = self.expectRange(range, .instances);
            list.setVertexBuffer(.{ .BufferLocation = held.address + range.offset, .SizeInBytes = range.size, .StrideInBytes = pipeline.stride });
        };
        list.drawInstanced(draw.vertex_count, draw.instance_count);
    }

    /// The textures' views copied into the current frame's part of the
    /// shader-visible heap, or the last draw's where they are the same.
    fn textureTable(self: *Self, textures: *const [zui_gpu.max_texture_bindings]?Texture) d3d12.GpuDescriptorHandle {
        const recording = &self.recording.?;
        if (recording.table) |table| {
            if (std.mem.eql(?Texture, &table.textures, textures)) return table.handle;
        }
        const heaps = &self.heaps;
        std.debug.assert(recording.tables_used < heaps.tables_per_frame);
        const first = (self.current_frame * heaps.tables_per_frame + recording.tables_used) * zui_gpu.max_texture_bindings;
        for (textures, 0..) |bound, slot| {
            const source = if (bound) |texture| self.textureAt(texture).descriptor else heaps.null_view;
            self.device.?.copyDescriptor(heaps.shader_visible_cpu_start.offset(first + slot, heaps.view_increment), heaps.view(source));
        }
        recording.tables_used += 1;
        const handle = heaps.shader_visible_gpu_start.offset(first, heaps.view_increment);
        recording.table = .{ .textures = textures.*, .handle = handle };
        return handle;
    }

    /// The command list, recording into the current frame once that
    /// frame's last execute has finished.
    fn record(self: *Self) error{DeviceLost}!*d3d12.GraphicsCommandList {
        const list = self.command_list.?;
        if (self.recording != null) return list;
        const frame = &self.frames[self.current_frame];
        try self.waitFor(frame.submitted_value);
        self.releaseFinishedRetired();
        try self.check(frame.allocator.?.reset(), "resetting a command allocator");
        try self.check(list.reset(frame.allocator.?), "resetting the command list");
        list.setDescriptorHeap(self.heaps.shader_visible.?);
        list.setGraphicsRootSignature(self.root_signature.?);
        list.setPrimitiveTopology(d3d12.primitive_topology_triangle_strip);
        self.recording = .{};
        return list;
    }

    /// Closes and executes what was recorded, signals the fence and moves
    /// to the next frame. Buffers return to the common state at the end
    /// of an execute.
    fn submit(self: *Self) error{DeviceLost}!void {
        return self.submitPasses(&.{});
    }

    /// `submit`, after the fence values `passes` wait for, and signalling
    /// theirs.
    fn submitPasses(self: *Self, passes: []const zui_gpu.Pass) error{DeviceLost}!void {
        const list = self.command_list.?;
        const queue = self.queue.?;
        self.recording = null;
        try self.check(list.close(), "recording the commands");
        const value = self.pendingValue();
        for (passes) |*pass| for (pass.waits) |wait| {
            const held = self.fenceAt(wait.fence);
            held.last_use = value;
            try self.check(queue.wait(held.fence, wait.value), "waiting for a fence");
        };
        queue.execute(list);
        for (passes) |*pass| for (pass.signals) |signal| {
            const held = self.fenceAt(signal.fence);
            held.last_use = value;
            try self.check(queue.signal(held.fence, signal.value), "signalling a shared fence");
        };
        try self.check(self.queue.?.signal(self.fence.?, value), "signalling the fence");
        self.last_signaled = value;
        self.frames[self.current_frame].submitted_value = value;
        self.current_frame = (self.current_frame + 1) % self.frames.len;
        for (self.buffers) |*held| if (held.*) |*buffer| {
            buffer.tracked.state = resource_state.common;
            buffer.tracked.written_since_barrier = false;
        };
    }

    /// The value the commands now recorded signal.
    fn pendingValue(self: *const Self) u64 {
        return self.last_signaled + 1;
    }

    fn waitFor(self: *Self, value: u64) error{DeviceLost}!void {
        if (value == 0) return;
        const fence = self.fence.?;
        const removed = std.math.maxInt(u64);
        const completed = fence.completedValue();
        if (completed == removed) return self.lose("waiting for an execute", self.device.?.removedReason());
        if (completed >= value) return;
        try self.check(fence.setEventOnCompletion(value, self.fence_event.?.handle), "waiting for an execute");
        if (!self.fence_event.?.wait(frame_wait_milliseconds)) {
            self.message.set("an execute did not finish within {d} s", .{frame_wait_milliseconds / std.time.ms_per_s});
            self.device_state = .lost;
            return error.DeviceLost;
        }
        if (fence.completedValue() == removed) return self.lose("waiting for an execute", self.device.?.removedReason());
    }

    /// Released at once where no execute that may still run uses it, and
    /// otherwise once its last has finished.
    fn retire(self: *Self, tracked: Tracked) void {
        self.retireObject(d3d12.Unknown.of(tracked.resource), tracked.last_use);
    }

    fn retireObject(self: *Self, object: *d3d12.Unknown, last_use: u64) void {
        if (self.device_state != .running or last_use <= self.fence.?.completedValue()) {
            d3d12.release(object);
            return;
        }
        if (self.retired_count == self.retired.len) self.drainRetired();
        if (self.device_state != .running) {
            d3d12.release(object);
            return;
        }
        self.retired[self.retired_count] = .{ .object = object, .last_use = last_use };
        self.retired_count += 1;
    }

    fn drainRetired(self: *Self) void {
        if (self.recording != null) self.submit() catch {};
        if (self.device_state == .running) self.waitFor(self.last_signaled) catch {};
        for (self.retired[0..self.retired_count]) |retired| d3d12.release(retired.object);
        self.retired_count = 0;
    }

    fn releaseFinishedRetired(self: *Self) void {
        const completed = self.fence.?.completedValue();
        var kept: usize = 0;
        for (self.retired[0..self.retired_count]) |retired| {
            if (retired.last_use <= completed) {
                d3d12.release(retired.object);
            } else {
                self.retired[kept] = retired;
                kept += 1;
            }
        }
        self.retired_count = kept;
    }

    fn check(self: *Self, result: d3d12.HRESULT, comptime what: []const u8) error{DeviceLost}!void {
        if (!d3d12.succeeded(result)) return self.lose(what, result);
    }

    fn lose(self: *Self, comptime what: []const u8, result: d3d12.HRESULT) error{DeviceLost} {
        self.message.set(what ++ " failed (0x{x:0>8})", .{d3d12.bitsOf(result)});
        if (self.device) |device| {
            const reason = device.removedReason();
            if (!d3d12.succeeded(reason)) self.message.append("; the device was removed (0x{x:0>8})", .{d3d12.bitsOf(reason)});
        }
        self.appendDriverMessages();
        self.device_state = .lost;
        return error.DeviceLost;
    }

    /// The debug layer's messages since the last, each on a line of its
    /// own.
    fn appendDriverMessages(self: *Self) void {
        const info_queue = self.info_queue orelse return;
        var storage: [4096]u8 align(@alignOf(d3d12.Message)) = undefined;
        for (0..info_queue.storedCount()) |index| {
            const message = info_queue.message(index, &storage) orelse continue;
            self.message.append("\n{s}", .{std.mem.trimEnd(u8, message.pDescription[0..message.DescriptionByteLength], "\x00")});
        }
        info_queue.clear();
    }

    fn expectRunning(self: *Self) error{DeviceLost}!void {
        switch (self.device_state) {
            .running => {},
            .lost => return error.DeviceLost,
            .stopped => violation("called before zuiStart", .{}),
        }
    }

    fn countStaged(self: *Self, byte_count: usize) error{StagingFull}!void {
        if (byte_count > self.capacities.staging_bytes - self.staged_bytes) return error.StagingFull;
        self.staged_bytes += @intCast(byte_count);
    }

    fn textureSlot(self: *const Self, texture: Texture) *?TextureObject {
        const index = @intFromEnum(texture);
        if (index >= self.textures.len) violation("texture {d} is past its capacity of {d}", .{ index, self.textures.len });
        return &self.textures[index];
    }

    fn textureAt(self: *const Self, texture: Texture) *TextureObject {
        if (self.textureSlot(texture).*) |*held| return held;
        violation("texture {d} was not made", .{@intFromEnum(texture)});
    }

    fn bufferAt(self: *const Self, buffer: Buffer) *BufferObject {
        const index = @intFromEnum(buffer);
        if (index >= self.buffers.len) violation("buffer {d} is past its capacity of {d}", .{ index, self.buffers.len });
        if (self.buffers[index]) |*held| return held;
        violation("buffer {d} was not made", .{index});
    }

    fn pipelineAt(self: *const Self, pipeline: Pipeline) *const PipelineObject {
        const index = @intFromEnum(pipeline);
        if (index >= self.pipeline_states.len) violation("pipeline {d} is past its capacity of {d}", .{ index, self.pipeline_states.len });
        if (self.pipeline_states[index]) |*held| return held;
        violation("pipeline {d} was not made", .{index});
    }

    fn swapchainAt(self: *const Self, swapchain: Swapchain) *SwapchainObject {
        const index = @intFromEnum(swapchain);
        if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
        if (self.swapchains[index]) |*held| return held;
        violation("swapchain {d} was not made", .{index});
    }

    fn targetOf(self: *const Self, target: zui_gpu.Target) RenderTarget {
        switch (target) {
            .swapchain => |swapchain| {
                const held = self.swapchainAt(swapchain);
                const size = held.description.size;
                const format = swapchainTextureFormat(held.description.format);
                return switch (held.images) {
                    .offscreen => |*image| .{ .tracked = &image.tracked, .size = size, .format = format, .view = self.heaps.renderTarget(image.descriptor) },
                    .window => |*window| .{ .tracked = window.currentBuffer(), .size = size, .format = format, .view = self.heaps.renderTarget(window.first_descriptor + window.currentIndex()) },
                };
            },
            .texture => |texture| {
                const held = self.textureAt(texture);
                if (!held.description.uses.contains(.render_target)) violation("texture {d} is drawn into without .render_target", .{@intFromEnum(texture)});
                return .{ .tracked = &held.tracked, .size = held.description.size, .format = held.description.format, .view = self.heaps.renderTarget(held.descriptor) };
            },
        }
    }

    fn expectRange(self: *const Self, range: zui_gpu.BufferRange, use: zui_gpu.BufferUse) *BufferObject {
        const held = self.bufferAt(range.buffer);
        if (held.description.use != use) violation("buffer {d} holds {t}, not {t}", .{ @intFromEnum(range.buffer), held.description.use, use });
        const size = held.description.size;
        if (range.offset > size or range.size > size - range.offset) violation("a range past buffer {d}", .{@intFromEnum(range.buffer)});
        return held;
    }

    /// A region within the texture, with exactly its texels' bytes.
    fn expectRegion(size: [2]u32, format: zui_gpu.TextureFormat, region: PixelRegion, byte_count: usize) void {
        if (!region.fitsIn(size)) violation("a region outside its texture", .{});
        if (byte_count != region.byteCount(format)) violation("{d} bytes for a region of {d}", .{ byte_count, region.byteCount(format) });
    }

    fn violation(comptime format: []const u8, arguments: anytype) noreturn {
        std.debug.panic("zui_gpu_direct3d.Direct3D12: " ++ format ++ ", which the GPU contract forbids", arguments);
    }
};

fn swapchainTextureFormat(format: zui.OutputFormat) zui_gpu.TextureFormat {
    return switch (format) {
        .sdr => .rgba8_unorm,
        .scrgb_fp16 => .rgba16_float,
    };
}

fn dxgiFormat(format: zui_gpu.TextureFormat) d3d12.Format {
    return switch (format) {
        .rgba8_unorm => .r8g8b8a8_unorm,
        .rg8_unorm => .r8g8_unorm,
        .rgba16_float => .r16g16b16a16_float,
        .rgba32_float => .r32g32b32a32_float,
    };
}

fn inputElements(comptime colors: pipelines.Colors) [pipelines.instanceAttributes(colors).len]d3d12.InputElementDesc {
    const attributes = pipelines.instanceAttributes(colors);
    var elements: [attributes.len]d3d12.InputElementDesc = undefined;
    for (attributes, &elements) |attribute, *element| element.* = .{
        .SemanticName = pipelines.direct3d_registers.instance_semantic,
        .SemanticIndex = attribute.location,
        .Format = switch (attribute.format) {
            .uint8x4 => .r8g8b8a8_uint,
            .uint16x2 => .r16g16_uint,
            .uint16x4 => .r16g16b16a16_uint,
            .unorm8x4 => .r8g8b8a8_unorm,
            .float16x4 => .r16g16b16a16_float,
            .float32x4 => .r32g32b32a32_float,
        },
        .AlignedByteOffset = attribute.offset,
    };
    return elements;
}
