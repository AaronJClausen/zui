const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const vk = @import("vk.zig");
const Message = @import("message.zig").Message;

const Allocator = std.mem.Allocator;
const pipelines = zui_gpu.pipelines;
const Texture = zui_gpu.Texture;
const Buffer = zui_gpu.Buffer;
const Pipeline = zui_gpu.Pipeline;
const Swapchain = zui_gpu.Swapchain;
const PixelRegion = zui_gpu.PixelRegion;
const TextureFormat = zui_gpu.TextureFormat;

/// How long the backend waits for one of its own executes before the
/// device is taken as lost.
const frame_wait_nanoseconds = 5 * std.time.ns_per_s;
const max_texture_side = 16384;
const widest_row_bytes = max_texture_side * 16;
/// A multiple of every texel's size, as a copy between a buffer and an
/// image needs its buffer offset to be.
const staging_alignment = 16;
const required_version = vk.makeApiVersion(1, 3, 0);
const max_physical_devices = 16;
const max_queue_families = 32;
const max_layers = 64;
const max_extensions = 128;
const validation_layer = "VK_LAYER_KHRONOS_validation";
const debug_utils_extension = "VK_EXT_debug_utils";
const spirv_magic = 0x07230203;
const texture_set = pipelines.vulkan_bindings.texture_set;
const uniform_set = pipelines.vulkan_bindings.uniform_set;

/// Where the system's Vulkan loader is, or null where it is not opened
/// yet.
const library_name: ?[:0]const u8 = switch (builtin.os.tag) {
    .linux, .freebsd, .netbsd, .openbsd, .dragonfly => "libvulkan.so.1",
    else => null,
};

/// `std.DynLib` where there is a library to open; it does not compile
/// elsewhere.
const Library = if (library_name != null) std.DynLib else void;

const color_attributes = vertexAttributes(.color);
const extended_color_attributes = vertexAttributes(.extended_color);

/// zui's GPU backend on Vulkan 1.3, which opens the system's loader,
/// `libvulkan.so.1`, at run time and links nothing of it: every other
/// entry point comes through the `vkGetInstanceProcAddr` it finds there,
/// then `vkGetDeviceProcAddr`. It draws into textures of its own, and an
/// `offscreen` surface's swapchain is one; each pipeline is made from its
/// `spirv` code with dynamic rendering, through one pipeline layout of
/// the two descriptor sets `zui_gpu.pipelines.vulkan_bindings` names.
/// Every object it makes is held in a table reserved at start and freed
/// by `zuiStop`, and it waits only on its own timeline semaphore.
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu_vulkan.Vulkan, zui_gpu.Recording(.{}) }) = .{};
/// try gpu.start(gpa, .{ .pipelines = &.{zui_gpu.pipelines.primitives(.{})} });
/// ```
pub const Vulkan = struct {
    const Self = @This();

    pub const zui_api: zui_gpu.Api = .vulkan;
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    gpa: ?Allocator = null,
    device_state: enum { stopped, running, lost } = .stopped,
    loader: ?Loader = null,
    instance: ?vk.Instance = null,
    instance_functions: vk.InstanceFunctions = undefined,
    debug_utils: ?vk.DebugUtilsFunctions = null,
    messenger: vk.DebugUtilsMessenger = .null_handle,
    /// Where the validation layer's errors are counted; reserved at start
    /// only where the layer is enabled, so its address stays put.
    validation_log: ?*ValidationLog = null,
    physical_device: ?vk.PhysicalDevice = null,
    device: ?vk.Device = null,
    functions: vk.DeviceFunctions = undefined,
    queue: ?vk.Queue = null,
    queue_family: u32 = 0,
    memory_properties: vk.PhysicalDeviceMemoryProperties = undefined,
    /// Signalled with each execute's value, so a value reached is an
    /// execute finished.
    timeline: vk.Semaphore = .null_handle,
    sampler: vk.Sampler = .null_handle,
    set_layouts: [2]vk.DescriptorSetLayout = @splat(.null_handle),
    pipeline_layout: vk.PipelineLayout = .null_handle,
    /// A region of `slot_bytes` for each frame, written while it records.
    upload: ?MappedBuffer = null,
    readback: ?MappedBuffer = null,
    /// Zeros, at every texture slot and uniform range a draw leaves
    /// unbound.
    unbound_texture: ?ImageState = null,
    unbound_uniforms: ?BufferMemory = null,
    slot_bytes: u64 = 0,
    frames: []Frame = &.{},
    current_frame: usize = 0,
    /// What the current frame's command buffer holds while it records;
    /// null while it is not recording.
    recording: ?Recording = null,
    last_signaled: u64 = 0,
    textures: []?TextureObject = &.{},
    buffers: []?BufferObject = &.{},
    pipeline_objects: []?PipelineObject = &.{},
    swapchains: []?SwapchainObject = &.{},
    /// Objects destroyed while an execute that uses them may still run.
    retired: []Retired = &.{},
    retired_count: usize = 0,
    capacities: zui_gpu.Capacities = .{},
    staged_bytes: u32 = 0,
    largest_side: u32 = 0,
    sampled_formats: zui_gpu.TextureFormats = .initEmpty(),
    render_target_formats: zui_gpu.TextureFormats = .initEmpty(),
    adapter_name: [vk.max_physical_device_name_size]u8 = undefined,
    adapter_name_len: usize = 0,
    /// Why the last call that failed did, with the validation layer's
    /// errors where it is enabled.
    message: Message = .{},

    const Loader = struct {
        library: Library,
        get_instance_proc_addr: vk.GetInstanceProcAddr,
        global: vk.GlobalFunctions,
    };

    const ValidationLog = struct {
        error_count: u64 = 0,
        message: Message = .{},
    };

    const Frame = struct {
        command_pool: vk.CommandPool = .null_handle,
        command_buffer: ?vk.CommandBuffer = null,
        descriptor_pool: vk.DescriptorPool = .null_handle,
        submitted_value: u64 = 0,
    };

    const Recording = struct {
        pipeline: vk.Pipeline = .null_handle,
        textures: ?[zui_gpu.max_texture_bindings]?Texture = null,
        uniforms: ?[zui_gpu.max_uniform_bindings]?zui_gpu.BufferRange = null,
        upload_used: u64 = 0,
    };

    const BufferMemory = struct {
        buffer: vk.Buffer,
        memory: vk.DeviceMemory,
    };

    const MappedBuffer = struct {
        allocation: BufferMemory,
        bytes: [*]u8,
    };

    /// An image with the layout the commands recorded so far leave it in.
    const ImageState = struct {
        image: vk.Image,
        memory: vk.DeviceMemory,
        view: vk.ImageView,
        layout: vk.ImageLayout = .undefined,
        /// The timeline value of the last execute that uses it.
        last_use: u64 = 0,
    };

    const TextureObject = struct {
        description: zui_gpu.TextureDescription,
        state: ImageState,
    };

    const BufferObject = struct {
        description: zui_gpu.BufferDescription,
        allocation: BufferMemory,
        last_use: u64 = 0,
    };

    const PipelineObject = struct {
        pipeline: vk.Pipeline,
        stride: u32,
        target_format: TextureFormat,
    };

    const SwapchainObject = struct {
        description: zui_gpu.SwapchainDescription,
        image: ImageState,
        presented: u32 = 0,
    };

    const Retired = struct {
        image: ?ImageState = null,
        buffer: ?BufferMemory = null,
        last_use: u64,
    };

    const RenderTarget = struct {
        state: *ImageState,
        size: [2]u32,
        format: TextureFormat,
    };

    /// What a call to the device came to: memory it lacks, a lost
    /// device, or a refusal `message` says the reason for.
    const DeviceError = error{ OutOfMemory, DeviceLost, Refused };

    /// A memory barrier over every command before and after it, and the
    /// layout transitions gathered with it, recorded together.
    const Barriers = struct {
        backend: *Self,
        command_buffer: vk.CommandBuffer,
        pending: [16]vk.ImageMemoryBarrier2 = undefined,
        count: u32 = 0,

        fn transition(barriers: *Barriers, state: *ImageState, layout: vk.ImageLayout, use: u64) void {
            state.last_use = use;
            if (state.layout == layout) return;
            if (barriers.count == barriers.pending.len) barriers.flush();
            barriers.pending[barriers.count] = .{
                .srcStageMask = vk.pipeline_stage_2.all_commands,
                .srcAccessMask = vk.access_2.memory_write,
                .dstStageMask = vk.pipeline_stage_2.all_commands,
                .dstAccessMask = vk.access_2.memory_read | vk.access_2.memory_write,
                .oldLayout = state.layout,
                .newLayout = layout,
                .image = state.image,
            };
            barriers.count += 1;
            state.layout = layout;
        }

        fn flush(barriers: *Barriers) void {
            const every_command: vk.MemoryBarrier2 = .{
                .srcStageMask = vk.pipeline_stage_2.all_commands,
                .srcAccessMask = vk.access_2.memory_write,
                .dstStageMask = vk.pipeline_stage_2.all_commands,
                .dstAccessMask = vk.access_2.memory_read | vk.access_2.memory_write,
            };
            barriers.backend.functions.vkCmdPipelineBarrier2(barriers.command_buffer, &.{
                .memoryBarrierCount = 1,
                .pMemoryBarriers = (&every_command)[0..1],
                .imageMemoryBarrierCount = barriers.count,
                .pImageMemoryBarriers = &barriers.pending,
            });
            barriers.count = 0;
        }
    };

    /// Where `StartOptions.validation` finds `VK_LAYER_KHRONOS_validation`
    /// and `VK_EXT_debug_utils`, the instance is made with them and the
    /// layer's errors are read into `failureMessage()`; where it does not,
    /// the backend starts without them. `StartOptions.power` orders the
    /// physical devices of Vulkan 1.3; a device below it, or without
    /// dynamic rendering, synchronization2 or timeline semaphores, is
    /// passed over, and `error.FeatureMissing` says why where none is
    /// left.
    pub fn zuiStart(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        self.* = .{ .capacities = options.capacities };
        if (comptime library_name == null) {
            self.message.set("zui opens no Vulkan loader on this system yet", .{});
            return error.DriverMissing;
        } else {
            self.gpa = gpa;
            errdefer self.release();
            try self.startOnLinux(gpa, options);
            self.device_state = .running;
        }
    }

    fn startOnLinux(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        try self.openLoader();
        try self.makeInstance(gpa, options.validation);
        try self.pickPhysicalDevice(options.power);
        try self.makeDevice();
        try self.reserveTables(gpa);
        try startStep(self.makeFrames());
        try startStep(self.makeLayouts());
        try startStep(self.makeStagingBuffers());
        try startStep(self.makeUnboundResources());
    }

    fn startStep(made: DeviceError!void) zui_gpu.StartError!void {
        made catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.FeatureMissing,
        };
    }

    fn openLoader(self: *Self) zui_gpu.StartError!void {
        const name = library_name.?;
        var library = std.DynLib.openZ(name) catch {
            self.message.set("{s} is not there or does not load", .{name});
            return error.DriverMissing;
        };
        errdefer library.close();
        const get = library.lookup(vk.GetInstanceProcAddr, "vkGetInstanceProcAddr") orelse {
            self.message.set("{s} has no vkGetInstanceProcAddr", .{name});
            return error.DriverMissing;
        };
        var missing: []const u8 = "";
        const global = loadFunctions(vk.GlobalFunctions, ?vk.Instance, get, null, &missing) orelse {
            self.message.set("{s} has no {s}", .{ name, missing });
            return error.DriverMissing;
        };
        self.loader = .{ .library = library, .get_instance_proc_addr = get, .global = global };
        var version: u32 = 0;
        if (!global.vkEnumerateInstanceVersion(&version).succeeded() or version < required_version) {
            self.message.set("the Vulkan loader is {d}.{d}, and zui needs Vulkan 1.3", .{ vk.apiVersionMajor(version), vk.apiVersionMinor(version) });
            return error.FeatureMissing;
        }
    }

    fn makeInstance(self: *Self, gpa: Allocator, validation: bool) zui_gpu.StartError!void {
        const loader = &self.loader.?;
        const validated = validation and self.hasValidationLayer();
        const layers = [_][*:0]const u8{validation_layer};
        const extensions = [_][*:0]const u8{debug_utils_extension};
        const application: vk.ApplicationInfo = .{ .pEngineName = "zui", .apiVersion = required_version };
        var instance: ?vk.Instance = null;
        const result = loader.global.vkCreateInstance(&.{
            .pApplicationInfo = &application,
            .enabledLayerCount = if (validated) layers.len else 0,
            .ppEnabledLayerNames = &layers,
            .enabledExtensionCount = if (validated) extensions.len else 0,
            .ppEnabledExtensionNames = &extensions,
        }, null, &instance);
        if (!result.succeeded()) {
            if (result.isOutOfMemory()) return error.OutOfMemory;
            self.message.set("the Vulkan instance was refused ({f})", .{result});
            return error.DriverMissing;
        }
        var missing: []const u8 = "";
        self.instance_functions = loadFunctions(vk.InstanceFunctions, ?vk.Instance, loader.get_instance_proc_addr, instance, &missing) orelse {
            if (loader.get_instance_proc_addr(instance, "vkDestroyInstance")) |destroy| {
                const destroyInstance: @FieldType(vk.InstanceFunctions, "vkDestroyInstance") = @ptrCast(destroy);
                destroyInstance(instance.?, null);
            }
            self.message.set("the Vulkan instance has no {s}", .{missing});
            return error.DriverMissing;
        };
        self.instance = instance;
        if (validated) try self.listenToValidation(gpa);
    }

    fn hasValidationLayer(self: *Self) bool {
        const global = &self.loader.?.global;
        var layers: [max_layers]vk.LayerProperties = undefined;
        var layer_count: u32 = layers.len;
        if (!global.vkEnumerateInstanceLayerProperties(&layer_count, &layers).succeeded()) return false;
        const has_layer = for (layers[0..layer_count]) |*layer| {
            if (std.mem.eql(u8, vk.nameOf(&layer.layerName), validation_layer)) break true;
        } else false;
        if (!has_layer) return false;
        var extensions: [max_extensions]vk.ExtensionProperties = undefined;
        var extension_count: u32 = extensions.len;
        if (!global.vkEnumerateInstanceExtensionProperties(validation_layer, &extension_count, &extensions).succeeded()) return false;
        return for (extensions[0..extension_count]) |*extension| {
            if (std.mem.eql(u8, vk.nameOf(&extension.extensionName), debug_utils_extension)) break true;
        } else false;
    }

    fn listenToValidation(self: *Self, gpa: Allocator) zui_gpu.StartError!void {
        var missing: []const u8 = "";
        const debug_utils = loadFunctions(vk.DebugUtilsFunctions, ?vk.Instance, self.loader.?.get_instance_proc_addr, self.instance, &missing) orelse return;
        const log = try gpa.create(ValidationLog);
        log.* = .{};
        self.validation_log = log;
        self.debug_utils = debug_utils;
        _ = debug_utils.vkCreateDebugUtilsMessengerEXT(self.instance.?, &.{
            .messageSeverity = vk.debug_utils_message_severity.warning | vk.debug_utils_message_severity.@"error",
            .messageType = vk.debug_utils_message_type.general | vk.debug_utils_message_type.validation | vk.debug_utils_message_type.performance,
            .pfnUserCallback = &onValidationMessage,
            .pUserData = log,
        }, null, &self.messenger);
    }

    fn onValidationMessage(severity: vk.Flags, types: vk.Flags, data: *const vk.DebugUtilsMessengerCallbackData, user_data: ?*anyopaque) callconv(vk.call_convention) vk.Bool32 {
        _ = types;
        if (severity & vk.debug_utils_message_severity.@"error" == 0) return 0;
        const log: *ValidationLog = @ptrCast(@alignCast(user_data.?));
        log.error_count += 1;
        log.message.append("\n{s}", .{if (data.pMessage) |text| std.mem.span(text) else ""});
        return 0;
    }

    fn pickPhysicalDevice(self: *Self, power: zui_gpu.PowerPreference) zui_gpu.StartError!void {
        const functions = &self.instance_functions;
        var devices: [max_physical_devices]vk.PhysicalDevice = undefined;
        var count: u32 = devices.len;
        const result = functions.vkEnumeratePhysicalDevices(self.instance.?, &count, &devices);
        if (!result.succeeded()) {
            if (result.isOutOfMemory()) return error.OutOfMemory;
            self.message.set("the Vulkan instance lists no physical device ({f})", .{result});
            return error.NoSuitableAdapter;
        }
        if (count == 0) {
            self.message.set("the Vulkan instance has no physical device", .{});
            return error.NoSuitableAdapter;
        }
        self.message.set("no physical device has what zui needs:", .{});
        var best: ?struct { device: vk.PhysicalDevice, rank: u8 } = null;
        for (devices[0..count]) |device| {
            var properties: vk.PhysicalDeviceProperties = undefined;
            functions.vkGetPhysicalDeviceProperties(device, &properties);
            const name = vk.nameOf(&properties.deviceName);
            if (properties.apiVersion < required_version) {
                self.message.append("\n{s} is Vulkan {d}.{d}, and zui needs 1.3", .{ name, vk.apiVersionMajor(properties.apiVersion), vk.apiVersionMinor(properties.apiVersion) });
                continue;
            }
            if (missingFeature(functions, device)) |feature| {
                self.message.append("\n{s} has no {s}", .{ name, feature });
                continue;
            }
            if (graphicsQueueFamily(functions, device) == null) {
                self.message.append("\n{s} has no graphics queue", .{name});
                continue;
            }
            const device_rank = rank(properties.deviceType, power);
            if (best == null or device_rank < best.?.rank) best = .{ .device = device, .rank = device_rank };
        }
        const chosen = best orelse return error.FeatureMissing;
        self.message = .{};
        self.physical_device = chosen.device;
        var properties: vk.PhysicalDeviceProperties = undefined;
        functions.vkGetPhysicalDeviceProperties(chosen.device, &properties);
        const name = vk.nameOf(&properties.deviceName);
        @memcpy(self.adapter_name[0..name.len], name);
        self.adapter_name_len = name.len;
        self.largest_side = @min(properties.limits.maxImageDimension2D, max_texture_side);
        functions.vkGetPhysicalDeviceMemoryProperties(chosen.device, &self.memory_properties);
        for (std.enums.values(TextureFormat)) |format| {
            var format_properties: vk.FormatProperties = undefined;
            functions.vkGetPhysicalDeviceFormatProperties(chosen.device, vulkanFormat(format), &format_properties);
            const features = format_properties.optimalTilingFeatures;
            const copied = vk.format_feature.transfer_src | vk.format_feature.transfer_dst;
            const sampled = vk.format_feature.sampled_image | copied;
            const drawn_into = vk.format_feature.color_attachment | vk.format_feature.color_attachment_blend | copied;
            if (features & sampled == sampled) self.sampled_formats.insert(format);
            if (features & drawn_into == drawn_into) self.render_target_formats.insert(format);
        }
        if (!self.sampled_formats.contains(.rgba8_unorm) or !self.sampled_formats.contains(.rg8_unorm) or !self.render_target_formats.contains(.rgba8_unorm)) {
            self.message.set("{s} cannot sample rgba8_unorm and rg8_unorm and draw into rgba8_unorm", .{name});
            return error.FeatureMissing;
        }
    }

    fn missingFeature(functions: *const vk.InstanceFunctions, device: vk.PhysicalDevice) ?[]const u8 {
        var vulkan13: vk.PhysicalDeviceVulkan13Features = .{};
        var vulkan12: vk.PhysicalDeviceVulkan12Features = .{ .pNext = &vulkan13 };
        var features: vk.PhysicalDeviceFeatures2 = .{ .pNext = &vulkan12 };
        functions.vkGetPhysicalDeviceFeatures2(device, &features);
        if (vulkan13.dynamicRendering == 0) return "dynamic rendering";
        if (vulkan13.synchronization2 == 0) return "synchronization2";
        if (vulkan12.timelineSemaphore == 0) return "timeline semaphores";
        return null;
    }

    fn graphicsQueueFamily(functions: *const vk.InstanceFunctions, device: vk.PhysicalDevice) ?u32 {
        var families: [max_queue_families]vk.QueueFamilyProperties = undefined;
        var count: u32 = families.len;
        functions.vkGetPhysicalDeviceQueueFamilyProperties(device, &count, &families);
        for (families[0..count], 0..) |family, index| {
            if (family.queueFlags & vk.queue_graphics_bit != 0 and family.queueCount > 0) return @intCast(index);
        }
        return null;
    }

    /// Lower is chosen first; devices of one rank keep the order the
    /// loader lists them in.
    fn rank(kind: vk.PhysicalDeviceType, power: zui_gpu.PowerPreference) u8 {
        return switch (power) {
            .default => if (kind == .cpu) 1 else 0,
            .high_performance => switch (kind) {
                .discrete_gpu => 0,
                .integrated_gpu => 1,
                .virtual_gpu => 2,
                .cpu => 4,
                else => 3,
            },
            .low_power => switch (kind) {
                .integrated_gpu => 0,
                .discrete_gpu => 1,
                .virtual_gpu => 2,
                .cpu => 4,
                else => 3,
            },
        };
    }

    fn makeDevice(self: *Self) zui_gpu.StartError!void {
        const physical_device = self.physical_device.?;
        const family = graphicsQueueFamily(&self.instance_functions, physical_device).?;
        var vulkan13: vk.PhysicalDeviceVulkan13Features = .{ .synchronization2 = 1, .dynamicRendering = 1 };
        var vulkan12: vk.PhysicalDeviceVulkan12Features = .{ .pNext = &vulkan13, .timelineSemaphore = 1 };
        const priority = [_]f32{1};
        const queues = [_]vk.DeviceQueueCreateInfo{.{ .queueFamilyIndex = family, .queueCount = 1, .pQueuePriorities = &priority }};
        var device: ?vk.Device = null;
        const result = self.instance_functions.vkCreateDevice(physical_device, &.{
            .pNext = &vulkan12,
            .queueCreateInfoCount = queues.len,
            .pQueueCreateInfos = &queues,
        }, null, &device);
        if (!result.succeeded()) {
            if (result.isOutOfMemory()) return error.OutOfMemory;
            self.message.set("{s} made no device ({f})", .{ self.adapter_name[0..self.adapter_name_len], result });
            return if (result == .error_device_lost) error.DeviceLost else error.FeatureMissing;
        }
        var missing: []const u8 = "";
        self.functions = loadFunctions(vk.DeviceFunctions, vk.Device, self.instance_functions.vkGetDeviceProcAddr, device.?, &missing) orelse {
            if (self.instance_functions.vkGetDeviceProcAddr(device.?, "vkDestroyDevice")) |destroy| {
                const destroyDevice: @FieldType(vk.DeviceFunctions, "vkDestroyDevice") = @ptrCast(destroy);
                destroyDevice(device.?, null);
            }
            self.message.set("{s}'s device has no {s}", .{ self.adapter_name[0..self.adapter_name_len], missing });
            return error.DriverMissing;
        };
        self.device = device;
        self.queue_family = family;
        var queue: ?vk.Queue = null;
        self.functions.vkGetDeviceQueue(device.?, family, 0, &queue);
        self.queue = queue;
        try startStep(self.check(self.functions.vkCreateSemaphore(device.?, &.{
            .pNext = &vk.SemaphoreTypeCreateInfo{ .semaphoreType = .timeline },
        }, null, &self.timeline), "making the timeline semaphore"));
    }

    fn reserveTables(self: *Self, gpa: Allocator) Allocator.Error!void {
        const capacities = self.capacities;
        self.textures = try reserveTable(TextureObject, gpa, capacities.textures);
        self.buffers = try reserveTable(BufferObject, gpa, capacities.buffers);
        self.pipeline_objects = try reserveTable(PipelineObject, gpa, capacities.pipelines);
        self.swapchains = try reserveTable(SwapchainObject, gpa, capacities.swapchains);
        self.frames = try gpa.alloc(Frame, @max(1, capacities.frames_in_flight));
        @memset(self.frames, .{});
        self.retired = try gpa.alloc(Retired, @as(usize, capacities.textures) + capacities.buffers + capacities.swapchains + 1);
    }

    fn reserveTable(comptime Entry: type, gpa: Allocator, capacity: u32) Allocator.Error![]?Entry {
        const table = try gpa.alloc(?Entry, capacity);
        @memset(table, null);
        return table;
    }

    /// A command pool, its command buffer and a descriptor pool for each
    /// frame, the pool holding a set of each layout for every draw of an
    /// execute.
    fn makeFrames(self: *Self) DeviceError!void {
        const device = self.device.?;
        const draws = @max(1, self.capacities.draws);
        const pool_sizes = [_]vk.DescriptorPoolSize{
            .{ .type = .sampled_image, .descriptorCount = draws * zui_gpu.max_texture_bindings },
            .{ .type = .sampler, .descriptorCount = draws },
            .{ .type = .uniform_buffer, .descriptorCount = draws * zui_gpu.max_uniform_bindings },
        };
        for (self.frames) |*frame| {
            try self.check(self.functions.vkCreateCommandPool(device, &.{ .flags = vk.command_pool_create_transient_bit, .queueFamilyIndex = self.queue_family }, null, &frame.command_pool), "making a command pool");
            var command_buffers: [1]?vk.CommandBuffer = .{null};
            try self.check(self.functions.vkAllocateCommandBuffers(device, &.{ .commandPool = frame.command_pool, .commandBufferCount = 1 }, &command_buffers), "making a command buffer");
            frame.command_buffer = command_buffers[0];
            try self.check(self.functions.vkCreateDescriptorPool(device, &.{ .maxSets = 2 * draws, .poolSizeCount = pool_sizes.len, .pPoolSizes = &pool_sizes }, null, &frame.descriptor_pool), "making a descriptor pool");
        }
    }

    /// The one sampler, bilinear and clamped to the edge, immutable in the
    /// textures' set, and the one pipeline layout of both sets.
    fn makeLayouts(self: *Self) DeviceError!void {
        const device = self.device.?;
        try self.check(self.functions.vkCreateSampler(device, &.{
            .magFilter = .linear,
            .minFilter = .linear,
            .addressModeU = .clamp_to_edge,
            .addressModeV = .clamp_to_edge,
            .addressModeW = .clamp_to_edge,
        }, null, &self.sampler), "making the sampler");
        const stages = vk.shader_stage.vertex | vk.shader_stage.fragment;
        var texture_bindings: [zui_gpu.max_texture_bindings + 1]vk.DescriptorSetLayoutBinding = undefined;
        for (texture_bindings[0..zui_gpu.max_texture_bindings], 0..) |*binding, slot| binding.* = .{ .binding = @intCast(slot), .descriptorType = .sampled_image, .stageFlags = stages };
        texture_bindings[pipelines.vulkan_bindings.sampler_binding] = .{ .binding = pipelines.vulkan_bindings.sampler_binding, .descriptorType = .sampler, .stageFlags = stages, .pImmutableSamplers = (&self.sampler)[0..1] };
        var uniform_bindings: [zui_gpu.max_uniform_bindings]vk.DescriptorSetLayoutBinding = undefined;
        for (&uniform_bindings, 0..) |*binding, range| binding.* = .{ .binding = @intCast(range), .descriptorType = .uniform_buffer, .stageFlags = stages };
        try self.check(self.functions.vkCreateDescriptorSetLayout(device, &.{ .bindingCount = texture_bindings.len, .pBindings = &texture_bindings }, null, &self.set_layouts[texture_set]), "making the textures' set layout");
        try self.check(self.functions.vkCreateDescriptorSetLayout(device, &.{ .bindingCount = uniform_bindings.len, .pBindings = &uniform_bindings }, null, &self.set_layouts[uniform_set]), "making the uniforms' set layout");
        try self.check(self.functions.vkCreatePipelineLayout(device, &.{ .setLayoutCount = self.set_layouts.len, .pSetLayouts = &self.set_layouts }, null, &self.pipeline_layout), "making the pipeline layout");
    }

    fn makeStagingBuffers(self: *Self) DeviceError!void {
        self.slot_bytes = std.mem.alignForward(u64, @max(self.capacities.staging_bytes, widest_row_bytes), staging_alignment);
        const coherent = vk.memory_property.host_visible | vk.memory_property.host_coherent;
        self.upload = try self.makeMappedBuffer(self.slot_bytes * self.frames.len, vk.buffer_usage.transfer_src, coherent, 0);
        self.readback = try self.makeMappedBuffer(self.slot_bytes, vk.buffer_usage.transfer_dst, coherent, vk.memory_property.host_cached);
    }

    fn makeMappedBuffer(self: *Self, size: u64, usage: vk.Flags, required: vk.Flags, preferred: vk.Flags) DeviceError!MappedBuffer {
        const allocation = try self.makeBuffer(size, usage, required, preferred);
        var bytes: ?*anyopaque = null;
        self.check(self.functions.vkMapMemory(self.device.?, allocation.memory, 0, size, 0, &bytes), "mapping a staging buffer") catch |err| {
            self.destroyBuffer(allocation);
            return err;
        };
        return .{ .allocation = allocation, .bytes = @ptrCast(bytes.?) };
    }

    /// A 1 × 1 texture of transparent black and a range of uniforms of
    /// zeros, cleared once before anything else runs.
    fn makeUnboundResources(self: *Self) DeviceError!void {
        self.unbound_texture = try self.makeImage(.{ 1, 1 }, .rgba8_unorm, vk.image_usage.sampled | vk.image_usage.transfer_dst);
        self.unbound_uniforms = try self.makeBuffer(zui_gpu.max_uniform_range, vk.buffer_usage.uniform_buffer | vk.buffer_usage.transfer_dst, vk.memory_property.device_local, 0);
        const command_buffer = try self.record();
        const image = &self.unbound_texture.?;
        var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
        barriers.transition(image, .transfer_dst_optimal, self.pendingValue());
        barriers.flush();
        const transparent: vk.ClearColorValue = .{ .float32 = @splat(0) };
        const whole: vk.ImageSubresourceRange = .{};
        self.functions.vkCmdClearColorImage(command_buffer, image.image, .transfer_dst_optimal, &transparent, 1, (&whole)[0..1]);
        self.functions.vkCmdFillBuffer(command_buffer, self.unbound_uniforms.?.buffer, 0, zui_gpu.max_uniform_range, 0);
        barriers.transition(image, .shader_read_only_optimal, self.pendingValue());
        barriers.flush();
        try self.submit();
    }

    pub fn zuiStop(self: *Self) void {
        self.release();
    }

    /// Waits for its own executes, destroys everything and leaves the
    /// backend stopped, its message kept, so a start that failed says why
    /// and a second release does nothing.
    fn release(self: *Self) void {
        defer {
            const message = self.message;
            self.* = .{ .message = message };
        }
        const gpa = self.gpa orelse return;
        if (self.device) |device| {
            const functions = &self.functions;
            if (self.recording != null) {
                _ = functions.vkEndCommandBuffer(self.frames[self.current_frame].command_buffer.?);
                self.recording = null;
            }
            if (self.device_state == .running) self.waitFor(self.last_signaled) catch {};
            for (self.retired[0..self.retired_count]) |retired| self.destroyRetired(retired);
            for (self.textures) |held| if (held) |texture| self.destroyImage(texture.state);
            for (self.swapchains) |held| if (held) |swapchain| self.destroyImage(swapchain.image);
            for (self.buffers) |held| if (held) |buffer| self.destroyBuffer(buffer.allocation);
            for (self.pipeline_objects) |held| if (held) |pipeline| functions.vkDestroyPipeline(device, pipeline.pipeline, null);
            if (self.unbound_texture) |image| self.destroyImage(image);
            if (self.unbound_uniforms) |allocation| self.destroyBuffer(allocation);
            if (self.upload) |mapped| self.destroyBuffer(mapped.allocation);
            if (self.readback) |mapped| self.destroyBuffer(mapped.allocation);
            if (self.pipeline_layout != .null_handle) functions.vkDestroyPipelineLayout(device, self.pipeline_layout, null);
            for (self.set_layouts) |layout| if (layout != .null_handle) functions.vkDestroyDescriptorSetLayout(device, layout, null);
            if (self.sampler != .null_handle) functions.vkDestroySampler(device, self.sampler, null);
            for (self.frames) |frame| {
                if (frame.descriptor_pool != .null_handle) functions.vkDestroyDescriptorPool(device, frame.descriptor_pool, null);
                if (frame.command_pool != .null_handle) functions.vkDestroyCommandPool(device, frame.command_pool, null);
            }
            if (self.timeline != .null_handle) functions.vkDestroySemaphore(device, self.timeline, null);
            functions.vkDestroyDevice(device, null);
        }
        if (self.instance) |instance| {
            if (self.debug_utils) |debug_utils| {
                if (self.messenger != .null_handle) debug_utils.vkDestroyDebugUtilsMessengerEXT(instance, self.messenger, null);
            }
            self.instance_functions.vkDestroyInstance(instance, null);
        }
        if (Library != void) {
            if (self.loader) |*loader| loader.library.close();
        }
        if (self.validation_log) |log| gpa.destroy(log);
        gpa.free(self.textures);
        gpa.free(self.buffers);
        gpa.free(self.pipeline_objects);
        gpa.free(self.swapchains);
        gpa.free(self.frames);
        gpa.free(self.retired);
    }

    /// Why the last call that failed did: start's reason, a pipeline the
    /// device refused, or a lost device's. Valid until the next call.
    pub fn failureMessage(self: *const Self) []const u8 {
        return self.message.text();
    }

    /// The errors the validation layer has reported since the backend
    /// started with `StartOptions.validation`, or since the last call
    /// that failed; 0 without the layer.
    pub fn validationErrorCount(self: *Self) u64 {
        const log = self.validation_log orelse return 0;
        return log.error_count;
    }

    pub fn zuiCapabilities(self: *const Self) zui_gpu.Capabilities {
        std.debug.assert(self.device_state != .stopped);
        var output_formats: zui.OutputFormats = .initOne(.sdr);
        if (self.render_target_formats.contains(.rgba16_float)) output_formats.insert(.scrgb_fp16);
        return .{
            .api = zui_api,
            .adapter = self.adapter_name[0..self.adapter_name_len],
            .max_texture_side = self.largest_side,
            .sampled_formats = self.sampled_formats,
            .render_target_formats = self.render_target_formats,
            .output_formats = output_formats,
            .read_back = true,
        };
    }

    /// Each stage's SPIR-V is checked to be SPIR-V, 4-byte words starting
    /// with its magic number, before the device sees it.
    pub fn zuiCreatePipeline(self: *Self, pipeline: Pipeline, description: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void {
        try self.expectRunning();
        const index = @intFromEnum(pipeline);
        if (index >= self.pipeline_objects.len) violation("pipeline {d} is past its capacity of {d}", .{ index, self.pipeline_objects.len });
        const slot = &self.pipeline_objects[index];
        if (slot.* != null) violation("pipeline {d} is made twice", .{index});
        const code = description.codeFor(.spirv) orelse return error.ShaderMissing;
        const attributes: []const vk.VertexInputAttributeDescription = switch (description.instance_stride) {
            0 => &.{},
            pipelines.instanceStride(.color) => &color_attributes,
            pipelines.instanceStride(.extended_color) => &extended_color_attributes,
            else => {
                self.message.set("{s}: instances of {d} bytes are no primitive's", .{ description.name, description.instance_stride });
                return error.PipelineRejected;
            },
        };
        var entries: [2][64]u8 = undefined;
        const stage_codes = [2]zui_gpu.ShaderStage{ code.vertex, code.fragment };
        const stage_names = [2][]const u8{ "vertex", "fragment" };
        var modules: [2]vk.ShaderModule = @splat(.null_handle);
        defer for (modules) |module| if (module != .null_handle) self.functions.vkDestroyShaderModule(self.device.?, module, null);
        for (stage_codes, stage_names, &entries, &modules) |stage, stage_name, *entry, *module| {
            const words = spirvWords(stage.code) orelse {
                self.message.set("{s}: its {s} stage is not SPIR-V", .{ description.name, stage_name });
                return error.PipelineRejected;
            };
            if (stage.entry.len >= entry.len) {
                self.message.set("{s}: its {s} stage's entry point is longer than {d} bytes", .{ description.name, stage_name, entry.len - 1 });
                return error.PipelineRejected;
            }
            @memcpy(entry[0..stage.entry.len], stage.entry);
            entry[stage.entry.len] = 0;
            try self.pipelineCheck(self.functions.vkCreateShaderModule(self.device.?, &.{ .codeSize = stage.code.len, .pCode = words.ptr }, null, module), description.name);
        }
        const stages = [2]vk.PipelineShaderStageCreateInfo{
            .{ .stage = vk.shader_stage.vertex, .module = modules[0], .pName = @ptrCast(&entries[0]) },
            .{ .stage = vk.shader_stage.fragment, .module = modules[1], .pName = @ptrCast(&entries[1]) },
        };
        const instance_binding = [1]vk.VertexInputBindingDescription{.{ .binding = 0, .stride = description.instance_stride, .inputRate = .instance }};
        const vertex_input: vk.PipelineVertexInputStateCreateInfo = if (attributes.len == 0) .{} else .{
            .vertexBindingDescriptionCount = instance_binding.len,
            .pVertexBindingDescriptions = &instance_binding,
            .vertexAttributeDescriptionCount = @intCast(attributes.len),
            .pVertexAttributeDescriptions = attributes.ptr,
        };
        const blend = [1]vk.PipelineColorBlendAttachmentState{switch (description.blend) {
            .premultiplied_over => .{ .blendEnable = 1, .srcColorBlendFactor = .one, .dstColorBlendFactor = .one_minus_src_alpha, .srcAlphaBlendFactor = .one, .dstAlphaBlendFactor = .one_minus_src_alpha },
            .replace => .{ .blendEnable = 1, .srcColorBlendFactor = .zero, .dstColorBlendFactor = .one_minus_src_alpha, .srcAlphaBlendFactor = .zero, .dstAlphaBlendFactor = .one_minus_src_alpha },
        }};
        const dynamic_states = [_]vk.DynamicState{ .viewport, .scissor };
        const target_formats = [1]vk.Format{vulkanFormat(description.target_format)};
        const infos = [1]vk.GraphicsPipelineCreateInfo{.{
            .pNext = &vk.PipelineRenderingCreateInfo{ .colorAttachmentCount = target_formats.len, .pColorAttachmentFormats = &target_formats },
            .stageCount = stages.len,
            .pStages = &stages,
            .pVertexInputState = &vertex_input,
            .pInputAssemblyState = &.{ .topology = .triangle_strip },
            .pViewportState = &.{ .viewportCount = 1, .scissorCount = 1 },
            .pRasterizationState = &.{},
            .pMultisampleState = &.{},
            .pColorBlendState = &.{ .attachmentCount = blend.len, .pAttachments = &blend },
            .pDynamicState = &.{ .dynamicStateCount = dynamic_states.len, .pDynamicStates = &dynamic_states },
            .layout = self.pipeline_layout,
        }};
        var made: [1]vk.Pipeline = .{.null_handle};
        try self.pipelineCheck(self.functions.vkCreateGraphicsPipelines(self.device.?, .null_handle, infos.len, &infos, null, &made), description.name);
        slot.* = .{ .pipeline = made[0], .stride = description.instance_stride, .target_format = description.target_format };
    }

    fn pipelineCheck(self: *Self, result: vk.Result, name: []const u8) zui_gpu.PipelineError!void {
        if (result.succeeded()) return;
        if (result.isOutOfMemory()) return error.OutOfMemory;
        if (result == .error_device_lost) return self.lose("making a pipeline", result);
        self.message.set("{s}: the device refused it ({f})", .{ name, result });
        self.appendValidationMessages();
        return error.PipelineRejected;
    }

    pub fn zuiCreateTexture(self: *Self, texture: Texture, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const slot = self.textureSlot(texture);
        if (slot.* != null) violation("texture {d} is made twice", .{@intFromEnum(texture)});
        if (!self.zuiCapabilities().allows(description)) return error.Unsupported;
        var usage: vk.Flags = vk.image_usage.transfer_src | vk.image_usage.transfer_dst;
        if (description.uses.contains(.sampled)) usage |= vk.image_usage.sampled;
        if (description.uses.contains(.render_target)) usage |= vk.image_usage.color_attachment;
        const state = self.makeImage(description.size, description.format, usage) catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.Unsupported,
        };
        slot.* = .{ .description = description, .state = state };
    }

    /// The texels reach the texture in order with the executes around the
    /// write.
    pub fn zuiWriteTexture(self: *Self, texture: Texture, region: PixelRegion, texels: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const held = self.textureAt(texture);
        expectRegion(held.description.size, held.description.format, region, texels.len);
        try self.countStaged(texels.len);
        if (region.width == 0 or region.height == 0) return;
        const row_bytes = region.width * held.description.format.bytesPerTexel();
        var row: u32 = 0;
        while (row < region.height) {
            const command_buffer = try self.record();
            const recording = &self.recording.?;
            const start = std.mem.alignForward(u64, recording.upload_used, staging_alignment);
            const rows_fitting = if (start >= self.slot_bytes) 0 else (self.slot_bytes - start) / row_bytes;
            if (rows_fitting == 0) {
                try self.submit();
                continue;
            }
            const rows: u32 = @intCast(@min(region.height - row, rows_fitting));
            const offset = self.current_frame * self.slot_bytes + start;
            const upload = self.upload.?;
            const band_bytes = @as(usize, rows) * row_bytes;
            @memcpy(upload.bytes[offset..][0..band_bytes], texels[@as(usize, row) * row_bytes ..][0..band_bytes]);
            var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
            barriers.transition(&held.state, .transfer_dst_optimal, self.pendingValue());
            barriers.flush();
            const copy = [1]vk.BufferImageCopy{.{
                .bufferOffset = offset,
                .imageOffset = .{ .x = @intCast(region.x), .y = @intCast(region.y + row) },
                .imageExtent = .{ .width = region.width, .height = rows },
            }};
            self.functions.vkCmdCopyBufferToImage(command_buffer, upload.allocation.buffer, held.state.image, .transfer_dst_optimal, copy.len, &copy);
            recording.upload_used = start + band_bytes;
            row += rows;
        }
    }

    pub fn zuiDestroyTexture(self: *Self, texture: Texture) void {
        const held = self.textureAt(texture).*;
        self.textures[@intFromEnum(texture)] = null;
        self.retire(.{ .image = held.state, .last_use = held.state.last_use });
    }

    pub fn zuiCreateBuffer(self: *Self, buffer: Buffer, description: zui_gpu.BufferDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const index = @intFromEnum(buffer);
        if (index >= self.buffers.len) violation("buffer {d} is past its capacity of {d}", .{ index, self.buffers.len });
        const slot = &self.buffers[index];
        if (slot.* != null) violation("buffer {d} is made twice", .{index});
        if (description.size == 0) return error.Unsupported;
        // Every range of uniforms is bound max_uniform_range long, so one near the end must not reach past the buffer.
        const size: u64, const usage = switch (description.use) {
            .instances => .{ description.size, vk.buffer_usage.vertex_buffer },
            .uniforms => .{ std.mem.alignForward(u64, description.size, zui_gpu.uniform_alignment) + zui_gpu.max_uniform_range, vk.buffer_usage.uniform_buffer },
        };
        const allocation = self.makeBuffer(size, usage | vk.buffer_usage.transfer_dst, vk.memory_property.device_local, 0) catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.Unsupported,
        };
        slot.* = .{ .description = description, .allocation = allocation };
    }

    pub fn zuiWriteBuffer(self: *Self, buffer: Buffer, offset: u32, bytes: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const held = self.bufferAt(buffer);
        const size = held.description.size;
        if (offset > size or bytes.len > size - offset) violation("a write of {d} bytes at {d} into buffer {d} of {d}", .{ bytes.len, offset, @intFromEnum(buffer), size });
        try self.countStaged(bytes.len);
        var written: usize = 0;
        while (written < bytes.len) {
            const command_buffer = try self.record();
            const recording = &self.recording.?;
            const start = std.mem.alignForward(u64, recording.upload_used, staging_alignment);
            if (start >= self.slot_bytes) {
                try self.submit();
                continue;
            }
            const chunk: usize = @intCast(@min(bytes.len - written, self.slot_bytes - start));
            const upload = self.upload.?;
            const source_offset = self.current_frame * self.slot_bytes + start;
            @memcpy(upload.bytes[source_offset..][0..chunk], bytes[written..][0..chunk]);
            held.last_use = self.pendingValue();
            var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
            barriers.flush();
            const copy = [1]vk.BufferCopy{.{ .srcOffset = source_offset, .dstOffset = offset + written, .size = chunk }};
            self.functions.vkCmdCopyBuffer(command_buffer, upload.allocation.buffer, held.allocation.buffer, copy.len, &copy);
            recording.upload_used = start + chunk;
            written += chunk;
        }
    }

    pub fn zuiDestroyBuffer(self: *Self, buffer: Buffer) void {
        const held = self.bufferAt(buffer).*;
        self.buffers[@intFromEnum(buffer)] = null;
        self.retire(.{ .buffer = held.allocation, .last_use = held.last_use });
    }

    /// An `offscreen` surface's swapchain is a texture of its own, read
    /// with `readSwapchain`: `rgba8_unorm` for `sdr`, `rgba16_float` for
    /// `scrgb_fp16`. A window is not presented to yet.
    pub fn zuiCreateSwapchain(self: *Self, swapchain: Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const index = @intFromEnum(swapchain);
        if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
        const slot = &self.swapchains[index];
        if (slot.* != null) violation("swapchain {d} is made twice", .{index});
        switch (surface.kind()) {
            .offscreen => {},
            else => |kind| {
                self.message.set("a {t} surface is not one Vulkan presents to yet", .{kind});
                return error.SurfaceUnsupported;
            },
        }
        slot.* = .{ .description = description, .image = try self.makeSwapchainImage(description) };
    }

    fn makeSwapchainImage(self: *Self, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!ImageState {
        const format = swapchainTextureFormat(description.format);
        const texture: zui_gpu.TextureDescription = .{ .size = description.size, .format = format, .uses = .initMany(&.{ .render_target, .read_back }) };
        if (!self.zuiCapabilities().allows(texture)) {
            self.message.set("a swapchain of {d} × {d} in {t} is past what the device draws into", .{ description.size[0], description.size[1], format });
            return error.SurfaceUnsupported;
        }
        return self.makeImage(description.size, format, vk.image_usage.color_attachment | vk.image_usage.transfer_src | vk.image_usage.transfer_dst) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.SurfaceUnsupported,
        };
    }

    /// An `offscreen` swapchain's image is made again at `size`, the old
    /// one destroyed once its last execute has finished.
    pub fn zuiResizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        var description = held.description;
        description.size = size;
        const resized = try self.makeSwapchainImage(description);
        self.retire(.{ .image = held.image, .last_use = held.image.last_use });
        held.image = resized;
        held.description = description;
    }

    pub fn zuiDestroySwapchain(self: *Self, swapchain: Swapchain) void {
        const held = self.swapchainAt(swapchain).*;
        self.swapchains[@intFromEnum(swapchain)] = null;
        self.retire(.{ .image = held.image, .last_use = held.image.last_use });
    }

    /// An `offscreen` swapchain's image is drawn once its execute runs, so
    /// presenting it only counts it.
    pub fn zuiPresent(self: *Self, swapchain: Swapchain) zui_gpu.PresentError!void {
        try self.expectRunning();
        self.swapchainAt(swapchain).presented += 1;
    }

    pub fn presentedCount(self: *const Self, swapchain: Swapchain) u32 {
        return self.swapchainAt(swapchain).presented;
    }

    /// What was last drawn into `swapchain`'s image, as `zuiReadTexture`
    /// reads a texture.
    pub fn readSwapchain(self: *Self, swapchain: Swapchain, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        try self.readTexels(&held.image, held.description.size, swapchainTextureFormat(held.description.format), region, into);
    }

    /// Waits for every execute before it, through the backend's own
    /// timeline semaphore.
    pub fn zuiReadTexture(self: *Self, texture: Texture, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.textureAt(texture);
        if (!held.description.uses.contains(.read_back)) violation("texture {d} is read back without .read_back", .{@intFromEnum(texture)});
        try self.readTexels(&held.state, held.description.size, held.description.format, region, into);
    }

    /// Copied into the readback buffer as many rows at a time as it holds,
    /// each band waited for.
    fn readTexels(self: *Self, state: *ImageState, size: [2]u32, format: TextureFormat, region: PixelRegion, into: []u8) error{DeviceLost}!void {
        expectRegion(size, format, region, into.len);
        if (region.width == 0 or region.height == 0) return;
        const row_bytes = region.width * format.bytesPerTexel();
        const rows_per_band: u32 = @intCast(self.slot_bytes / row_bytes);
        const readback = self.readback.?;
        var row: u32 = 0;
        while (row < region.height) {
            const rows = @min(region.height - row, rows_per_band);
            const command_buffer = try self.record();
            var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
            barriers.transition(state, .transfer_src_optimal, self.pendingValue());
            barriers.flush();
            const copy = [1]vk.BufferImageCopy{.{
                .bufferOffset = 0,
                .imageOffset = .{ .x = @intCast(region.x), .y = @intCast(region.y + row) },
                .imageExtent = .{ .width = region.width, .height = rows },
            }};
            self.functions.vkCmdCopyImageToBuffer(command_buffer, state.image, .transfer_src_optimal, readback.allocation.buffer, copy.len, &copy);
            const to_host: vk.MemoryBarrier2 = .{
                .srcStageMask = vk.pipeline_stage_2.all_commands,
                .srcAccessMask = vk.access_2.memory_write,
                .dstStageMask = vk.pipeline_stage_2.host,
                .dstAccessMask = vk.access_2.host_read,
            };
            self.functions.vkCmdPipelineBarrier2(command_buffer, &.{ .memoryBarrierCount = 1, .pMemoryBarriers = (&to_host)[0..1] });
            try self.submit();
            try self.waitFor(self.last_signaled);
            const band_bytes = @as(usize, rows) * row_bytes;
            @memcpy(into[@as(usize, row) * row_bytes ..][0..band_bytes], readback.bytes[0..band_bytes]);
            row += rows;
        }
    }

    /// Records the passes after the writes before them, and submits them
    /// with a signal of the backend's timeline semaphore. The next execute
    /// past `Capacities.frames_in_flight` waits for the oldest, at most
    /// 5 s before the device is taken as lost.
    pub fn zuiExecute(self: *Self, passes: []const zui_gpu.Pass) zui_gpu.ExecuteError!void {
        try self.expectRunning();
        if (passes.len > self.capacities.passes) violation("an execute of {d} passes, past its capacity of {d}", .{ passes.len, self.capacities.passes });
        var draw_count: usize = 0;
        for (passes) |*pass| {
            if (pass.waits.len != 0 or pass.signals.len != 0) violation("a pass waits for or signals a fence, which a backend without zui_sharing has none of", .{});
            draw_count += pass.draws.len;
        }
        if (draw_count > self.capacities.draws) violation("an execute of {d} draws, past its capacity of {d}", .{ draw_count, self.capacities.draws });
        self.staged_bytes = 0;
        if (passes.len == 0 and self.recording == null) return;
        const command_buffer = try self.record();
        for (passes) |*pass| try self.recordPass(command_buffer, pass);
        try self.submit();
    }

    fn recordPass(self: *Self, command_buffer: vk.CommandBuffer, pass: *const zui_gpu.Pass) error{DeviceLost}!void {
        const use = self.pendingValue();
        const target = self.targetOf(pass.target);
        var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
        barriers.transition(target.state, .color_attachment_optimal, use);
        for (pass.draws) |*draw| {
            for (draw.textures) |bound| {
                const texture = bound orelse continue;
                const held = self.textureAt(texture);
                if (!held.description.uses.contains(.sampled)) violation("texture {d} is sampled without .sampled", .{@intFromEnum(texture)});
                if (&held.state == target.state) violation("texture {d} is sampled by the pass that draws into it", .{@intFromEnum(texture)});
                barriers.transition(&held.state, .shader_read_only_optimal, use);
            }
            for (draw.uniforms) |bound| {
                const range = bound orelse continue;
                self.expectRange(range, .uniforms).last_use = use;
            }
            if (draw.instances) |range| self.expectRange(range, .instances).last_use = use;
        }
        barriers.flush();
        const extent: vk.Extent2D = .{ .width = target.size[0], .height = target.size[1] };
        const attachments = [1]vk.RenderingAttachmentInfo{.{
            .imageView = target.state.view,
            .imageLayout = .color_attachment_optimal,
            .loadOp = switch (pass.load) {
                .keep => .load,
                .clear => .clear,
            },
            .storeOp = .store,
            .clearValue = .{ .color = .{ .float32 = switch (pass.load) {
                .keep => @splat(0),
                .clear => |color| color,
            } } },
        }};
        const functions = &self.functions;
        functions.vkCmdBeginRendering(command_buffer, &.{ .renderArea = .{ .extent = extent }, .colorAttachmentCount = attachments.len, .pColorAttachments = &attachments });
        const viewport = [1]vk.Viewport{.{ .width = @floatFromInt(extent.width), .height = @floatFromInt(extent.height) }};
        functions.vkCmdSetViewport(command_buffer, 0, viewport.len, &viewport);
        for (pass.draws) |*draw| try self.recordDraw(command_buffer, draw, &target);
        functions.vkCmdEndRendering(command_buffer);
    }

    fn recordDraw(self: *Self, command_buffer: vk.CommandBuffer, draw: *const zui_gpu.Draw, target: *const RenderTarget) error{DeviceLost}!void {
        const pipeline = self.pipelineAt(draw.pipeline);
        if (pipeline.target_format != target.format) violation("pipeline {d} draws {t} into a {t} target", .{ @intFromEnum(draw.pipeline), pipeline.target_format, target.format });
        const functions = &self.functions;
        const recording = &self.recording.?;
        if (recording.pipeline != pipeline.pipeline) {
            functions.vkCmdBindPipeline(command_buffer, .graphics, pipeline.pipeline);
            recording.pipeline = pipeline.pipeline;
        }
        const scissor = draw.scissor orelse PixelRegion.whole(target.size);
        if (!scissor.fitsIn(target.size)) violation("a scissor outside its target", .{});
        const rectangle = [1]vk.Rect2D{.{ .offset = .{ .x = @intCast(scissor.x), .y = @intCast(scissor.y) }, .extent = .{ .width = scissor.width, .height = scissor.height } }};
        functions.vkCmdSetScissor(command_buffer, 0, rectangle.len, &rectangle);
        if (recording.textures == null or !std.mem.eql(?Texture, &recording.textures.?, &draw.textures)) {
            try self.bindTextures(command_buffer, &draw.textures);
            recording.textures = draw.textures;
        }
        if (recording.uniforms == null or !sameRanges(&recording.uniforms.?, &draw.uniforms)) {
            try self.bindUniforms(command_buffer, &draw.uniforms);
            recording.uniforms = draw.uniforms;
        }
        if (pipeline.stride != 0) if (draw.instances) |range| {
            const held = self.expectRange(range, .instances);
            const buffers = [1]vk.Buffer{held.allocation.buffer};
            const offsets = [1]vk.DeviceSize{range.offset};
            functions.vkCmdBindVertexBuffers(command_buffer, 0, buffers.len, &buffers, &offsets);
        };
        functions.vkCmdDraw(command_buffer, draw.vertex_count, draw.instance_count, 0, 0);
    }

    fn bindTextures(self: *Self, command_buffer: vk.CommandBuffer, textures: *const [zui_gpu.max_texture_bindings]?Texture) error{DeviceLost}!void {
        const set = try self.allocateSet(texture_set);
        var images: [zui_gpu.max_texture_bindings]vk.DescriptorImageInfo = undefined;
        for (textures, &images) |bound, *image| {
            const state = if (bound) |texture| &self.textureAt(texture).state else &self.unbound_texture.?;
            image.* = .{ .imageView = state.view, .imageLayout = .shader_read_only_optimal };
        }
        const write = [1]vk.WriteDescriptorSet{.{ .dstSet = set, .dstBinding = 0, .descriptorCount = images.len, .descriptorType = .sampled_image, .pImageInfo = &images }};
        self.functions.vkUpdateDescriptorSets(self.device.?, write.len, &write, 0, null);
        self.functions.vkCmdBindDescriptorSets(command_buffer, .graphics, self.pipeline_layout, texture_set, 1, (&set)[0..1], 0, null);
    }

    fn bindUniforms(self: *Self, command_buffer: vk.CommandBuffer, uniforms: *const [zui_gpu.max_uniform_bindings]?zui_gpu.BufferRange) error{DeviceLost}!void {
        const set = try self.allocateSet(uniform_set);
        var ranges: [zui_gpu.max_uniform_bindings]vk.DescriptorBufferInfo = undefined;
        for (uniforms, &ranges) |bound, *range| {
            range.* = if (bound) |uniform_range| bound: {
                if (uniform_range.offset % zui_gpu.uniform_alignment != 0 or uniform_range.size > zui_gpu.max_uniform_range) violation("uniforms at {d}, {d} long", .{ uniform_range.offset, uniform_range.size });
                break :bound .{ .buffer = self.expectRange(uniform_range, .uniforms).allocation.buffer, .offset = uniform_range.offset, .range = zui_gpu.max_uniform_range };
            } else .{ .buffer = self.unbound_uniforms.?.buffer, .offset = 0, .range = zui_gpu.max_uniform_range };
        }
        const write = [1]vk.WriteDescriptorSet{.{ .dstSet = set, .dstBinding = 0, .descriptorCount = ranges.len, .descriptorType = .uniform_buffer, .pBufferInfo = &ranges }};
        self.functions.vkUpdateDescriptorSets(self.device.?, write.len, &write, 0, null);
        self.functions.vkCmdBindDescriptorSets(command_buffer, .graphics, self.pipeline_layout, uniform_set, 1, (&set)[0..1], 0, null);
    }

    /// A set from the current frame's pool, which holds two for every
    /// draw an execute may make.
    fn allocateSet(self: *Self, set_index: u32) error{DeviceLost}!vk.DescriptorSet {
        var set: [1]vk.DescriptorSet = .{.null_handle};
        const layout = [1]vk.DescriptorSetLayout{self.set_layouts[set_index]};
        try self.lostOnFailure(self.functions.vkAllocateDescriptorSets(self.device.?, &.{
            .descriptorPool = self.frames[self.current_frame].descriptor_pool,
            .descriptorSetCount = 1,
            .pSetLayouts = &layout,
        }, &set), "allocating a descriptor set");
        return set[0];
    }

    /// The current frame's command buffer, recording once that frame's
    /// last execute has finished.
    fn record(self: *Self) error{DeviceLost}!vk.CommandBuffer {
        const frame = &self.frames[self.current_frame];
        const command_buffer = frame.command_buffer.?;
        if (self.recording != null) return command_buffer;
        try self.waitFor(frame.submitted_value);
        self.destroyFinishedRetired();
        const device = self.device.?;
        try self.lostOnFailure(self.functions.vkResetCommandPool(device, frame.command_pool, 0), "resetting a command pool");
        try self.lostOnFailure(self.functions.vkResetDescriptorPool(device, frame.descriptor_pool, 0), "resetting a descriptor pool");
        try self.lostOnFailure(self.functions.vkBeginCommandBuffer(command_buffer, &.{ .flags = vk.command_buffer_usage_one_time_submit_bit }), "beginning a command buffer");
        self.recording = .{};
        return command_buffer;
    }

    /// Ends and submits what was recorded with a signal of the timeline
    /// semaphore, and moves to the next frame.
    fn submit(self: *Self) error{DeviceLost}!void {
        const frame = &self.frames[self.current_frame];
        self.recording = null;
        try self.lostOnFailure(self.functions.vkEndCommandBuffer(frame.command_buffer.?), "recording the commands");
        const value = self.pendingValue();
        const command_buffers = [1]vk.CommandBufferSubmitInfo{.{ .commandBuffer = frame.command_buffer.? }};
        const signals = [1]vk.SemaphoreSubmitInfo{.{ .semaphore = self.timeline, .value = value, .stageMask = vk.pipeline_stage_2.all_commands }};
        const submits = [1]vk.SubmitInfo2{.{
            .commandBufferInfoCount = command_buffers.len,
            .pCommandBufferInfos = &command_buffers,
            .signalSemaphoreInfoCount = signals.len,
            .pSignalSemaphoreInfos = &signals,
        }};
        try self.lostOnFailure(self.functions.vkQueueSubmit2(self.queue.?, submits.len, &submits, .null_handle), "submitting the commands");
        self.last_signaled = value;
        frame.submitted_value = value;
        self.current_frame = (self.current_frame + 1) % self.frames.len;
    }

    /// The value the commands now recorded signal.
    fn pendingValue(self: *const Self) u64 {
        return self.last_signaled + 1;
    }

    fn completedValue(self: *Self) error{DeviceLost}!u64 {
        var value: u64 = 0;
        try self.lostOnFailure(self.functions.vkGetSemaphoreCounterValue(self.device.?, self.timeline, &value), "reading the timeline semaphore");
        return value;
    }

    fn waitFor(self: *Self, value: u64) error{DeviceLost}!void {
        if (value == 0 or try self.completedValue() >= value) return;
        const semaphores = [1]vk.Semaphore{self.timeline};
        const values = [1]u64{value};
        const result = self.functions.vkWaitSemaphores(self.device.?, &.{ .semaphoreCount = 1, .pSemaphores = &semaphores, .pValues = &values }, frame_wait_nanoseconds);
        if (result == .timeout) {
            self.message.set("an execute did not finish within {d} s", .{frame_wait_nanoseconds / std.time.ns_per_s});
            self.device_state = .lost;
            return error.DeviceLost;
        }
        try self.lostOnFailure(result, "waiting for an execute");
    }

    /// Destroyed at once where no execute that may still run uses it, and
    /// otherwise once its last has finished.
    fn retire(self: *Self, retired: Retired) void {
        const finished = self.device_state != .running or (self.completedValue() catch std.math.maxInt(u64)) >= retired.last_use;
        if (finished) return self.destroyRetired(retired);
        if (self.retired_count == self.retired.len) self.drainRetired();
        if (self.device_state != .running) return self.destroyRetired(retired);
        self.retired[self.retired_count] = retired;
        self.retired_count += 1;
    }

    fn drainRetired(self: *Self) void {
        if (self.recording != null) self.submit() catch {};
        if (self.device_state == .running) self.waitFor(self.last_signaled) catch {};
        for (self.retired[0..self.retired_count]) |retired| self.destroyRetired(retired);
        self.retired_count = 0;
    }

    fn destroyFinishedRetired(self: *Self) void {
        const completed = self.completedValue() catch return;
        var kept: usize = 0;
        for (self.retired[0..self.retired_count]) |retired| {
            if (retired.last_use <= completed) {
                self.destroyRetired(retired);
            } else {
                self.retired[kept] = retired;
                kept += 1;
            }
        }
        self.retired_count = kept;
    }

    fn destroyRetired(self: *Self, retired: Retired) void {
        if (retired.image) |image| self.destroyImage(image);
        if (retired.buffer) |allocation| self.destroyBuffer(allocation);
    }

    fn makeImage(self: *Self, size: [2]u32, format: TextureFormat, usage: vk.Flags) DeviceError!ImageState {
        const device = self.device.?;
        const functions = &self.functions;
        var image: vk.Image = .null_handle;
        try self.check(functions.vkCreateImage(device, &.{
            .format = vulkanFormat(format),
            .extent = .{ .width = size[0], .height = size[1] },
            .usage = usage,
        }, null, &image), "making an image");
        errdefer functions.vkDestroyImage(device, image, null);
        var requirements: vk.MemoryRequirements = undefined;
        functions.vkGetImageMemoryRequirements(device, image, &requirements);
        const memory = try self.allocateMemory(requirements, vk.memory_property.device_local, 0);
        errdefer functions.vkFreeMemory(device, memory, null);
        try self.check(functions.vkBindImageMemory(device, image, memory, 0), "binding an image's memory");
        var view: vk.ImageView = .null_handle;
        try self.check(functions.vkCreateImageView(device, &.{ .image = image, .format = vulkanFormat(format) }, null, &view), "making an image's view");
        return .{ .image = image, .memory = memory, .view = view };
    }

    fn destroyImage(self: *Self, state: ImageState) void {
        const device = self.device.?;
        self.functions.vkDestroyImageView(device, state.view, null);
        self.functions.vkDestroyImage(device, state.image, null);
        self.functions.vkFreeMemory(device, state.memory, null);
    }

    fn makeBuffer(self: *Self, size: u64, usage: vk.Flags, required: vk.Flags, preferred: vk.Flags) DeviceError!BufferMemory {
        const device = self.device.?;
        const functions = &self.functions;
        var buffer: vk.Buffer = .null_handle;
        try self.check(functions.vkCreateBuffer(device, &.{ .size = size, .usage = usage }, null, &buffer), "making a buffer");
        errdefer functions.vkDestroyBuffer(device, buffer, null);
        var requirements: vk.MemoryRequirements = undefined;
        functions.vkGetBufferMemoryRequirements(device, buffer, &requirements);
        const memory = try self.allocateMemory(requirements, required, preferred);
        errdefer functions.vkFreeMemory(device, memory, null);
        try self.check(functions.vkBindBufferMemory(device, buffer, memory, 0), "binding a buffer's memory");
        return .{ .buffer = buffer, .memory = memory };
    }

    fn destroyBuffer(self: *Self, allocation: BufferMemory) void {
        self.functions.vkDestroyBuffer(self.device.?, allocation.buffer, null);
        self.functions.vkFreeMemory(self.device.?, allocation.memory, null);
    }

    /// Of the first memory type with every `required` and `preferred`
    /// property, or else the first with every `required` one.
    fn allocateMemory(self: *Self, requirements: vk.MemoryRequirements, required: vk.Flags, preferred: vk.Flags) DeviceError!vk.DeviceMemory {
        const type_index = self.memoryType(requirements.memoryTypeBits, required | preferred) orelse self.memoryType(requirements.memoryTypeBits, required) orelse {
            self.message.set("the device has no memory of the properties 0x{x} for a resource", .{required});
            return error.Refused;
        };
        var memory: vk.DeviceMemory = .null_handle;
        try self.check(self.functions.vkAllocateMemory(self.device.?, &.{ .allocationSize = requirements.size, .memoryTypeIndex = type_index }, null, &memory), "allocating memory");
        return memory;
    }

    fn memoryType(self: *const Self, allowed: u32, properties: vk.Flags) ?u32 {
        const memory = &self.memory_properties;
        for (memory.memoryTypes[0..memory.memoryTypeCount], 0..) |memory_type, index| {
            const allowed_here = allowed & (@as(u32, 1) << @intCast(index)) != 0;
            if (allowed_here and memory_type.propertyFlags & properties == properties) return @intCast(index);
        }
        return null;
    }

    fn check(self: *Self, result: vk.Result, comptime what: []const u8) DeviceError!void {
        if (result.succeeded()) return;
        if (result.isOutOfMemory()) return error.OutOfMemory;
        if (result == .error_device_lost) return self.lose(what, result);
        self.message.set(what ++ " failed ({f})", .{result});
        self.appendValidationMessages();
        return error.Refused;
    }

    fn lostOnFailure(self: *Self, result: vk.Result, comptime what: []const u8) error{DeviceLost}!void {
        if (!result.succeeded()) return self.lose(what, result);
    }

    fn lose(self: *Self, comptime what: []const u8, result: vk.Result) error{DeviceLost} {
        self.message.set(what ++ " failed ({f})", .{result});
        self.appendValidationMessages();
        self.device_state = .lost;
        return error.DeviceLost;
    }

    /// The validation layer's errors since the last, each on a line of its
    /// own.
    fn appendValidationMessages(self: *Self) void {
        const log = self.validation_log orelse return;
        self.message.append("{s}", .{log.message.text()});
        log.* = .{};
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
        if (index >= self.pipeline_objects.len) violation("pipeline {d} is past its capacity of {d}", .{ index, self.pipeline_objects.len });
        if (self.pipeline_objects[index]) |*held| return held;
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
                return .{ .state = &held.image, .size = held.description.size, .format = swapchainTextureFormat(held.description.format) };
            },
            .texture => |texture| {
                const held = self.textureAt(texture);
                if (!held.description.uses.contains(.render_target)) violation("texture {d} is drawn into without .render_target", .{@intFromEnum(texture)});
                return .{ .state = &held.state, .size = held.description.size, .format = held.description.format };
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
    fn expectRegion(size: [2]u32, format: TextureFormat, region: PixelRegion, byte_count: usize) void {
        if (!region.fitsIn(size)) violation("a region outside its texture", .{});
        if (byte_count != region.byteCount(format)) violation("{d} bytes for a region of {d}", .{ byte_count, region.byteCount(format) });
    }

    fn violation(comptime format: []const u8, arguments: anytype) noreturn {
        std.debug.panic("zui_gpu_vulkan.Vulkan: " ++ format ++ ", which the GPU contract forbids", arguments);
    }
};

/// Each field of `Table` found by `get` under its own name, or null with
/// `missing` naming the first that is not there.
fn loadFunctions(comptime Table: type, comptime Handle: type, get: anytype, handle: Handle, missing: *[]const u8) ?Table {
    var table: Table = undefined;
    inline for (@typeInfo(Table).@"struct".fields) |field| {
        const found = get(handle, field.name) orelse {
            missing.* = field.name;
            return null;
        };
        @field(table, field.name) = @ptrCast(found);
    }
    return table;
}

/// `code` as SPIR-V's words, or null where it is not whole words starting
/// with SPIR-V's magic number.
fn spirvWords(code: []const u8) ?[]const u32 {
    if (code.len < 20 or code.len % 4 != 0 or @intFromPtr(code.ptr) % 4 != 0) return null;
    const words: []const u32 = @alignCast(std.mem.bytesAsSlice(u32, code));
    if (words[0] != spirv_magic) return null;
    return words;
}

fn sameRanges(a: *const [zui_gpu.max_uniform_bindings]?zui_gpu.BufferRange, b: *const [zui_gpu.max_uniform_bindings]?zui_gpu.BufferRange) bool {
    for (a, b) |first, second| {
        if (first == null and second == null) continue;
        if (first == null or second == null) return false;
        if (first.?.buffer != second.?.buffer or first.?.offset != second.?.offset) return false;
    }
    return true;
}

fn swapchainTextureFormat(format: zui.OutputFormat) TextureFormat {
    return switch (format) {
        .sdr => .rgba8_unorm,
        .scrgb_fp16 => .rgba16_float,
    };
}

fn vulkanFormat(format: TextureFormat) vk.Format {
    return switch (format) {
        .rgba8_unorm => .r8g8b8a8_unorm,
        .rg8_unorm => .r8g8_unorm,
        .rgba16_float => .r16g16b16a16_sfloat,
        .rgba32_float => .r32g32b32a32_sfloat,
    };
}

fn vertexAttributes(comptime colors: pipelines.Colors) [pipelines.instanceAttributes(colors).len]vk.VertexInputAttributeDescription {
    const attributes = pipelines.instanceAttributes(colors);
    var descriptions: [attributes.len]vk.VertexInputAttributeDescription = undefined;
    for (attributes, &descriptions) |attribute, *description| description.* = .{
        .location = attribute.location,
        .binding = 0,
        .format = switch (attribute.format) {
            .uint8x4 => .r8g8b8a8_uint,
            .uint16x2 => .r16g16_uint,
            .uint16x4 => .r16g16b16a16_uint,
            .unorm8x4 => .r8g8b8a8_unorm,
            .float16x4 => .r16g16b16a16_sfloat,
            .float32x4 => .r32g32b32a32_sfloat,
        },
        .offset = attribute.offset,
    };
    return descriptions;
}

test "SPIR-V is whole words starting with its magic number" {
    const valid align(4) = [_]u8{ 0x03, 0x02, 0x23, 0x07 } ++ [_]u8{0} ** 16;
    try std.testing.expect(spirvWords(&valid) != null);
    try std.testing.expect(spirvWords(valid[0..19]) == null);
    const text align(4) = "SPIR-V, but not, again".*;
    try std.testing.expect(spirvWords(text[0..20]) == null);
}
