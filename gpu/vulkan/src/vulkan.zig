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
const surface_extension = "VK_KHR_surface";
const wayland_surface_extension = "VK_KHR_wayland_surface";
const xlib_surface_extension = "VK_KHR_xlib_surface";
const win32_surface_extension = "VK_KHR_win32_surface";
const swapchain_colorspace_extension = "VK_EXT_swapchain_colorspace";
const swapchain_extension = "VK_KHR_swapchain";
const max_swapchain_images = 8;
const max_surface_formats = 64;
const max_present_modes = 16;
/// Windows whose acquired images one submit may wait for.
const max_pending_acquires = 4;
/// The backend's timeline, and a window's image made presentable.
const own_signal_count = 2;
const spirv_magic = 0x07230203;
const texture_set = pipelines.vulkan_bindings.texture_set;
const uniform_set = pipelines.vulkan_bindings.uniform_set;

const is_windows = builtin.os.tag == .windows;

/// Where the system's Vulkan loader is, or null where it is not opened
/// yet.
const library_name: ?[:0]const u8 = switch (builtin.os.tag) {
    .linux, .freebsd, .netbsd, .openbsd, .dragonfly => "libvulkan.so.1",
    .windows => "vulkan-1.dll",
    else => null,
};

/// `std.DynLib` where it opens libraries, `System32Library` on Windows,
/// where it does not, and void where there is no library to open.
const Library = if (is_windows) System32Library else if (library_name != null) std.DynLib else void;

/// A library of Windows' own directory, never one planted beside the
/// program or in its working directory, opened as `std.DynLib` opens one.
const System32Library = struct {
    module: *anyopaque,

    const search_system32 = 0x800;

    fn openZ(name: [*:0]const u8) error{FileNotFound}!System32Library {
        return .{ .module = kernel32.LoadLibraryExA(name, null, search_system32) orelse return error.FileNotFound };
    }

    fn lookup(library: *System32Library, comptime T: type, name: [:0]const u8) ?T {
        return @ptrCast(@alignCast(kernel32.GetProcAddress(library.module, name) orelse return null));
    }

    fn close(library: *System32Library) void {
        _ = kernel32.FreeLibrary(library.module);
    }
};

const kernel32 = if (is_windows) struct {
    extern "kernel32" fn LoadLibraryExA(name: [*:0]const u8, reserved: ?*anyopaque, flags: u32) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetProcAddress(module: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
    extern "kernel32" fn FreeLibrary(module: *anyopaque) callconv(.winapi) i32;
    extern "kernel32" fn GetModuleHandleW(name: ?[*:0]const u16) callconv(.winapi) ?*anyopaque;
} else struct {};

const color_attributes = vertexAttributes(.color);
const extended_color_attributes = vertexAttributes(.extended_color);

/// zui's GPU backend on Vulkan 1.3, which opens the system's loader,
/// `libvulkan.so.1` or Windows' `vulkan-1.dll`, at run time and links
/// nothing of it: every other entry point comes through the
/// `vkGetInstanceProcAddr` it finds there, then `vkGetDeviceProcAddr`. It
/// draws into textures of its own: an `offscreen` surface's swapchain is
/// one, and a Wayland, X11 or Win32 window's swapchain presents copies of
/// one, through `VK_KHR_wayland_surface`, `VK_KHR_xlib_surface` or
/// `VK_KHR_win32_surface` where the loader offers them; each pipeline is
/// made from its `spirv` code with dynamic rendering, through one pipeline
/// layout of the two descriptor sets `zui_gpu.pipelines.vulkan_bindings` names.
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
    pub const zui_surfaces: zui.SurfaceKinds = if (is_windows) .initMany(&.{ .offscreen, .win32 }) else .initMany(&.{ .offscreen, .wayland, .x11 });

    pub const zui_sharing: zui_gpu.SharingKinds = .initOne(.within_device);

    gpa: ?Allocator = null,
    device_state: enum { stopped, running, lost } = .stopped,
    loader: ?Loader = null,
    instance: ?vk.Instance = null,
    instance_functions: vk.InstanceFunctions = undefined,
    debug_utils: ?vk.DebugUtilsFunctions = null,
    surface_functions: ?vk.SurfaceFunctions = null,
    wayland_surface_functions: ?vk.WaylandSurfaceFunctions = null,
    xlib_surface_functions: ?vk.XlibSurfaceFunctions = null,
    win32_surface_functions: ?vk.Win32SurfaceFunctions = null,
    /// Whether the instance has `VK_EXT_swapchain_colorspace`, which an
    /// scRGB window needs.
    extended_color_space: bool = false,
    swapchain_functions: ?vk.SwapchainFunctions = null,
    messenger: vk.DebugUtilsMessenger = .null_handle,
    /// Where the validation layer's errors are counted; reserved at start
    /// only where the layer is enabled, so its address stays put.
    validation_log: ?*ValidationLog = null,
    physical_device: ?vk.PhysicalDevice = null,
    device: ?vk.Device = null,
    functions: vk.DeviceFunctions = undefined,
    queue: ?vk.Queue = null,
    queue_family: u32 = 0,
    /// What streams' producers submit to: a second queue of the family, or
    /// the backend's own, guarded, where the family has one. Null unless
    /// the start asked to share.
    producer_queue: ?vk.Queue = null,
    /// Its address stays put while a producer holds the lock it is.
    queue_guard: ?*QueueGuard = null,
    fences: []?FenceObject = &.{},
    /// The fences the next submit waits for and signals.
    fence_waits: []vk.SemaphoreSubmitInfo = &.{},
    fence_wait_count: usize = 0,
    fence_signals: []vk.SemaphoreSubmitInfo = &.{},
    fence_signal_count: usize = 0,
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
    /// The acquired window images the next submit waits for.
    pending_acquires: [max_pending_acquires]*AcquireSemaphore = undefined,
    pending_acquire_count: usize = 0,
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

    const FenceObject = struct {
        semaphore: vk.Semaphore,
        /// The timeline value of the last submit that uses it.
        last_use: u64 = 0,
    };

    /// Held only around a submit or a present.
    const QueueGuard = struct {
        locked: std.atomic.Value(bool) = .init(false),

        fn lock(context: *anyopaque) void {
            const guard: *QueueGuard = @ptrCast(@alignCast(context));
            while (guard.locked.swap(true, .acquire)) std.Thread.yield() catch std.atomic.spinLoopHint();
        }

        fn unlock(context: *anyopaque) void {
            const guard: *QueueGuard = @ptrCast(@alignCast(context));
            guard.locked.store(false, .release);
        }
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
        /// What its passes draw into; a window's image is a copy of it.
        image: ImageState,
        window: ?WindowSwapchain = null,
        presented: u32 = 0,
    };

    /// A window's surface and its swapchain. An image is acquired by the
    /// first pass that targets the swapchain, and waited for by the
    /// submit that copies the drawn image into it.
    const WindowSwapchain = struct {
        surface: vk.SurfaceKHR,
        surface_format: vk.SurfaceFormatKHR = undefined,
        /// Null while the window has no area.
        swapchain: vk.SwapchainKHR = .null_handle,
        extent: vk.Extent2D = .{ .width = 0, .height = 0 },
        /// Whether its images may be copied from, so the window is read
        /// back from them.
        readable: bool = false,
        images: [max_swapchain_images]ImageState = undefined,
        /// Signalled by the submit that leaves an image, by its index,
        /// ready to present.
        presentable: [max_swapchain_images]vk.Semaphore = @splat(.null_handle),
        acquire_semaphores: [max_swapchain_images + 1]AcquireSemaphore = @splat(.{}),
        next_acquire_semaphore: usize = 0,
        acquired: ?AcquiredImage = null,
        condition: enum { current, out_of_date, lost } = .current,
    };

    const AcquireSemaphore = struct {
        semaphore: vk.Semaphore = .null_handle,
        /// The timeline value of the last submit that waited for it.
        waited_by: u64 = 0,
    };

    const AcquiredImage = struct {
        index: u32,
        semaphore: *AcquireSemaphore,
        waited: bool = false,
    };

    const Retired = struct {
        image: ?ImageState = null,
        buffer: ?BufferMemory = null,
        semaphore: vk.Semaphore = .null_handle,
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
            try self.startThroughLoader(gpa, options);
            self.device_state = .running;
        }
    }

    fn startThroughLoader(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        try self.openLoader();
        try self.makeInstance(gpa, options.validation);
        try self.pickPhysicalDevice(options.power);
        const shares = options.sharing.contains(.within_device);
        try self.makeDevice(gpa, shares);
        try self.reserveTables(gpa, shares);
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
        var library = Library.openZ(name) catch {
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
        const offered = self.offeredWindowExtensions();
        const wanted = [_]struct { bool, [*:0]const u8 }{
            .{ validated, debug_utils_extension },
            .{ offered.surface, surface_extension },
            .{ offered.surface and offered.wayland, wayland_surface_extension },
            .{ offered.surface and offered.xlib, xlib_surface_extension },
            .{ offered.surface and offered.win32, win32_surface_extension },
            .{ offered.surface and offered.swapchain_colorspace, swapchain_colorspace_extension },
        };
        var extensions: [wanted.len][*:0]const u8 = undefined;
        var extension_count: u32 = 0;
        for (wanted) |extension| if (extension[0]) {
            extensions[extension_count] = extension[1];
            extension_count += 1;
        };
        const application: vk.ApplicationInfo = .{ .pEngineName = "zui", .apiVersion = required_version };
        var instance: ?vk.Instance = null;
        const result = loader.global.vkCreateInstance(&.{
            .pApplicationInfo = &application,
            .enabledLayerCount = if (validated) layers.len else 0,
            .ppEnabledLayerNames = &layers,
            .enabledExtensionCount = extension_count,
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
                const destroyInstance: @FieldType(vk.InstanceFunctions, "vkDestroyInstance") = @ptrCast(@alignCast(destroy));
                destroyInstance(instance.?, null);
            }
            self.message.set("the Vulkan instance has no {s}", .{missing});
            return error.DriverMissing;
        };
        self.instance = instance;
        if (validated) try self.listenToValidation(gpa);
        if (offered.surface) self.loadWindowFunctions(offered);
    }

    const WindowExtensions = struct {
        surface: bool = false,
        wayland: bool = false,
        xlib: bool = false,
        win32: bool = false,
        swapchain_colorspace: bool = false,
    };

    fn offeredWindowExtensions(self: *Self) WindowExtensions {
        var extensions: [max_extensions]vk.ExtensionProperties = undefined;
        var count: u32 = extensions.len;
        if (!self.loader.?.global.vkEnumerateInstanceExtensionProperties(null, &count, &extensions).succeeded()) return .{};
        const listed = extensions[0..count];
        return .{
            .surface = hasExtension(listed, surface_extension),
            .wayland = hasExtension(listed, wayland_surface_extension),
            .xlib = hasExtension(listed, xlib_surface_extension),
            .win32 = hasExtension(listed, win32_surface_extension),
            .swapchain_colorspace = hasExtension(listed, swapchain_colorspace_extension),
        };
    }

    /// A table whose entry points the instance lacks is left null, and
    /// the windows that need it are refused.
    fn loadWindowFunctions(self: *Self, offered: WindowExtensions) void {
        const get = self.loader.?.get_instance_proc_addr;
        var missing: []const u8 = "";
        self.surface_functions = loadFunctions(vk.SurfaceFunctions, ?vk.Instance, get, self.instance, &missing) orelse return;
        if (offered.wayland) self.wayland_surface_functions = loadFunctions(vk.WaylandSurfaceFunctions, ?vk.Instance, get, self.instance, &missing);
        if (offered.xlib) self.xlib_surface_functions = loadFunctions(vk.XlibSurfaceFunctions, ?vk.Instance, get, self.instance, &missing);
        if (offered.win32) self.win32_surface_functions = loadFunctions(vk.Win32SurfaceFunctions, ?vk.Instance, get, self.instance, &missing);
        self.extended_color_space = offered.swapchain_colorspace;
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
        return hasExtension(extensions[0..extension_count], debug_utils_extension);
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

    fn queueCount(functions: *const vk.InstanceFunctions, device: vk.PhysicalDevice, family: u32) u32 {
        var families: [max_queue_families]vk.QueueFamilyProperties = undefined;
        var count: u32 = families.len;
        functions.vkGetPhysicalDeviceQueueFamilyProperties(device, &count, &families);
        return families[family].queueCount;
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

    fn makeDevice(self: *Self, gpa: Allocator, shares: bool) zui_gpu.StartError!void {
        const physical_device = self.physical_device.?;
        const presents = self.surface_functions != null and try self.deviceOffers(gpa, physical_device, swapchain_extension);
        const device_extensions = [_][*:0]const u8{swapchain_extension};
        const family = graphicsQueueFamily(&self.instance_functions, physical_device).?;
        var vulkan13: vk.PhysicalDeviceVulkan13Features = .{ .synchronization2 = 1, .dynamicRendering = 1 };
        var vulkan12: vk.PhysicalDeviceVulkan12Features = .{ .pNext = &vulkan13, .timelineSemaphore = 1 };
        const has_producer_queue = shares and queueCount(&self.instance_functions, physical_device, family) > 1;
        const own_and_producer_priorities = [_]f32{ 1, 0.5 };
        const queues = [_]vk.DeviceQueueCreateInfo{.{ .queueFamilyIndex = family, .queueCount = if (has_producer_queue) 2 else 1, .pQueuePriorities = &own_and_producer_priorities }};
        var device: ?vk.Device = null;
        const result = self.instance_functions.vkCreateDevice(physical_device, &.{
            .pNext = &vulkan12,
            .queueCreateInfoCount = queues.len,
            .pQueueCreateInfos = &queues,
            .enabledExtensionCount = if (presents) device_extensions.len else 0,
            .ppEnabledExtensionNames = &device_extensions,
        }, null, &device);
        if (!result.succeeded()) {
            if (result.isOutOfMemory()) return error.OutOfMemory;
            self.message.set("{s} made no device ({f})", .{ self.adapter_name[0..self.adapter_name_len], result });
            return if (result == .error_device_lost) error.DeviceLost else error.FeatureMissing;
        }
        var missing: []const u8 = "";
        self.functions = loadFunctions(vk.DeviceFunctions, vk.Device, self.instance_functions.vkGetDeviceProcAddr, device.?, &missing) orelse {
            if (self.instance_functions.vkGetDeviceProcAddr(device.?, "vkDestroyDevice")) |destroy| {
                const destroyDevice: @FieldType(vk.DeviceFunctions, "vkDestroyDevice") = @ptrCast(@alignCast(destroy));
                destroyDevice(device.?, null);
            }
            self.message.set("{s}'s device has no {s}", .{ self.adapter_name[0..self.adapter_name_len], missing });
            return error.DriverMissing;
        };
        self.device = device;
        self.queue_family = family;
        if (presents) self.swapchain_functions = loadFunctions(vk.SwapchainFunctions, vk.Device, self.instance_functions.vkGetDeviceProcAddr, device.?, &missing);
        var queue: ?vk.Queue = null;
        self.functions.vkGetDeviceQueue(device.?, family, 0, &queue);
        self.queue = queue;
        if (has_producer_queue) {
            self.functions.vkGetDeviceQueue(device.?, family, 1, &self.producer_queue);
        } else if (shares) {
            self.queue_guard = try gpa.create(QueueGuard);
            self.queue_guard.?.* = .{};
            self.producer_queue = queue;
        }
        try startStep(self.check(self.functions.vkCreateSemaphore(device.?, &.{
            .pNext = &vk.SemaphoreTypeCreateInfo{ .semaphoreType = .timeline },
        }, null, &self.timeline), "making the timeline semaphore"));
    }

    /// Listed into memory of `gpa`'s, freed before it returns: a device
    /// may offer hundreds of extensions.
    fn deviceOffers(self: *Self, gpa: Allocator, physical_device: vk.PhysicalDevice, name: []const u8) Allocator.Error!bool {
        const enumerate = self.instance_functions.vkEnumerateDeviceExtensionProperties;
        var count: u32 = 0;
        if (!enumerate(physical_device, null, &count, null).succeeded()) return false;
        const extensions = try gpa.alloc(vk.ExtensionProperties, count);
        defer gpa.free(extensions);
        if (!enumerate(physical_device, null, &count, extensions.ptr).succeeded()) return false;
        return hasExtension(extensions[0..@min(count, extensions.len)], name);
    }

    fn reserveTables(self: *Self, gpa: Allocator, shares: bool) Allocator.Error!void {
        const capacities = self.capacities;
        self.textures = try reserveTable(TextureObject, gpa, capacities.textures);
        self.buffers = try reserveTable(BufferObject, gpa, capacities.buffers);
        self.pipeline_objects = try reserveTable(PipelineObject, gpa, capacities.pipelines);
        self.swapchains = try reserveTable(SwapchainObject, gpa, capacities.swapchains);
        self.frames = try gpa.alloc(Frame, @max(1, capacities.frames_in_flight));
        @memset(self.frames, .{});
        const fence_count = if (shares) capacities.fences else 0;
        self.fences = try reserveTable(FenceObject, gpa, fence_count);
        self.fence_waits = try gpa.alloc(vk.SemaphoreSubmitInfo, if (shares) fence_count + max_pending_acquires else 0);
        self.fence_signals = try gpa.alloc(vk.SemaphoreSubmitInfo, if (shares) fence_count + own_signal_count else 0);
        self.retired = try gpa.alloc(Retired, @as(usize, capacities.textures) + capacities.buffers + capacities.swapchains + fence_count + 1);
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
            if (self.device_state == .running) {
                for (self.swapchains) |*held| if (held.*) |*swapchain| if (swapchain.window) |*window| self.settleWindow(window) catch {};
            }
            if (self.recording != null) {
                _ = functions.vkEndCommandBuffer(self.frames[self.current_frame].command_buffer.?);
                self.recording = null;
            }
            if (self.device_state == .running) self.waitFor(self.last_signaled) catch {};
            for (self.retired[0..self.retired_count]) |retired| self.destroyRetired(retired);
            for (self.textures) |held| if (held) |texture| self.destroyImage(texture.state);
            for (self.swapchains) |*held| if (held.*) |*swapchain| {
                if (swapchain.window) |*window| self.destroyWindowSwapchain(window);
                self.destroyImage(swapchain.image);
            };
            for (self.buffers) |held| if (held) |buffer| self.destroyBuffer(buffer.allocation);
            for (self.fences) |held| if (held) |fence| functions.vkDestroySemaphore(device, fence.semaphore, null);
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
        gpa.free(self.fences);
        gpa.free(self.fence_waits);
        gpa.free(self.fence_signals);
        if (self.queue_guard) |guard| gpa.destroy(guard);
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
            .sharing = if (self.producer_queue != null) .initOne(.within_device) else .initEmpty(),
        };
    }

    pub fn zuiCreateFence(self: *Self, fence: zui_gpu.Fence) zui_gpu.ResourceError!void {
        try self.expectRunning();
        if (self.producer_queue == null) return error.Unsupported;
        const slot = self.fenceSlot(fence);
        if (slot.* != null) violation("fence {d} is made twice", .{@intFromEnum(fence)});
        var semaphore: vk.Semaphore = .null_handle;
        self.check(self.functions.vkCreateSemaphore(self.device.?, &.{
            .pNext = &vk.SemaphoreTypeCreateInfo{ .semaphoreType = .timeline },
        }, null, &semaphore), "making a fence's timeline semaphore") catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.Unsupported,
        };
        slot.* = .{ .semaphore = semaphore };
    }

    pub fn zuiDestroyFence(self: *Self, fence: zui_gpu.Fence) void {
        const held = self.fenceAt(fence).*;
        self.fenceSlot(fence).* = null;
        self.retire(.{ .semaphore = held.semaphore, .last_use = held.last_use });
    }

    pub fn zuiFenceCompleted(self: *Self, fence: zui_gpu.Fence) u64 {
        var value: u64 = 0;
        const result = self.functions.vkGetSemaphoreCounterValue(self.device.?, self.fenceAt(fence).semaphore, &value);
        return if (result.succeeded()) value else 0;
    }

    pub fn zuiNativeDevice(self: *Self) zui_gpu.NativeDevice {
        return .{ .vulkan = .{
            .get_instance_proc_addr = @intFromPtr(self.loader.?.get_instance_proc_addr),
            .instance = @intFromPtr(self.instance.?),
            .physical_device = @intFromPtr(self.physical_device.?),
            .device = @intFromPtr(self.device.?),
            .queue_family = self.queue_family,
            .queue = @intFromPtr(self.producer_queue.?),
            .queue_lock = if (self.queue_guard) |guard| .{ .context = guard, .lock = QueueGuard.lock, .unlock = QueueGuard.unlock } else null,
        } };
    }

    pub fn zuiNativeTexture(self: *Self, texture: Texture) zui_gpu.NativeTexture {
        return .{ .texture = @intFromEnum(self.textureAt(texture).state.image) };
    }

    pub fn zuiNativeFence(self: *Self, fence: zui_gpu.Fence) u64 {
        return @intFromEnum(self.fenceAt(fence).semaphore);
    }

    pub fn zuiProducerFinished(self: *Self, signal: zui_gpu.FenceValue, _: u64) bool {
        return self.zuiFenceCompleted(signal.fence) >= signal.value;
    }

    fn fenceSlot(self: *const Self, fence: zui_gpu.Fence) *?FenceObject {
        const index = @intFromEnum(fence);
        if (index >= self.fences.len) violation("fence {d} is past its capacity of {d}", .{ index, self.fences.len });
        return &self.fences[index];
    }

    fn fenceAt(self: *const Self, fence: zui_gpu.Fence) *FenceObject {
        if (self.fenceSlot(fence).*) |*held| return held;
        violation("fence {d} was not made", .{@intFromEnum(fence)});
    }

    /// Adds `value` to what the next submit waits for or signals, the
    /// highest of each fence kept.
    fn gatherFence(self: *Self, gathered: []vk.SemaphoreSubmitInfo, count: *usize, value: zui_gpu.FenceValue) void {
        const held = self.fenceAt(value.fence);
        held.last_use = self.pendingValue();
        for (gathered[0..count.*]) |*info| if (info.semaphore == held.semaphore) {
            info.value = @max(info.value, value.value);
            return;
        };
        gathered[count.*] = .{ .semaphore = held.semaphore, .value = value.value, .stageMask = vk.pipeline_stage_2.all_commands };
        count.* += 1;
    }

    fn lockQueue(self: *Self) void {
        if (self.queue_guard) |guard| QueueGuard.lock(guard);
    }

    fn unlockQueue(self: *Self) void {
        if (self.queue_guard) |guard| QueueGuard.unlock(guard);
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
        if (description.uses.contains(.render_target) or description.uses.contains(.drawn_into)) usage |= vk.image_usage.color_attachment;
        const state = self.makeImage(description.size, description.format, usage) catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.Unsupported,
        };
        slot.* = .{ .description = description, .state = state };
        if (description.uses.contains(.drawn_into)) self.makeSampleableNow(&slot.*.?.state) catch |err| {
            self.destroyImage(state);
            slot.* = null;
            return err;
        };
    }

    /// A producer on another queue is lent the image in the layout it must
    /// leave it in, so the change is over before it may start.
    fn makeSampleableNow(self: *Self, state: *ImageState) error{DeviceLost}!void {
        var barriers: Barriers = .{ .backend = self, .command_buffer = try self.record() };
        barriers.transition(state, .shader_read_only_optimal, self.pendingValue());
        barriers.flush();
        try self.submit();
        try self.waitFor(self.last_signaled);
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
    /// `scrgb_fp16`. A Wayland, X11 or Win32 window's swapchain draws into such
    /// a texture too, copied into the window's image when it is presented:
    /// `rgba8` or `bgra8` in sRGB for `sdr`, and `rgba16_float` in
    /// extended linear sRGB for `scrgb_fp16`, where the window offers it.
    /// A window whose format, alpha or queue does not fit is refused,
    /// `failureMessage()` saying why.
    pub fn zuiCreateSwapchain(self: *Self, swapchain: Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const index = @intFromEnum(swapchain);
        if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
        const slot = &self.swapchains[index];
        if (slot.* != null) violation("swapchain {d} is made twice", .{index});
        if (!zui_surfaces.contains(surface.kind())) {
            self.message.set("a {t} surface is not one Vulkan presents to", .{surface.kind()});
            return error.SurfaceUnsupported;
        }
        const native_window = surface.nativeWindow();
        slot.* = .{ .description = description, .image = try self.makeSwapchainImage(description) };
        const window = native_window orelse return;
        self.makeWindowSwapchain(&slot.*.?, window) catch |err| {
            self.destroyImage(slot.*.?.image);
            slot.* = null;
            return err;
        };
    }

    fn makeSwapchainImage(self: *Self, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!ImageState {
        const format = swapchainTextureFormat(description.format);
        const texture: zui_gpu.TextureDescription = .{ .size = description.size, .format = format, .uses = .initMany(&.{ .render_target, .read_back }) };
        if (!self.zuiCapabilities().allows(texture)) {
            self.message.set("a swapchain of {d} × {d} in {t} is past what the device draws into", .{ description.size[0], description.size[1], format });
            return error.SurfaceUnsupported;
        }
        return swapchainStep(self.makeImage(description.size, format, vk.image_usage.color_attachment | vk.image_usage.transfer_src | vk.image_usage.transfer_dst));
    }

    fn swapchainStep(made: anytype) zui_gpu.SwapchainError!@typeInfo(@TypeOf(made)).error_union.payload {
        return made catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.SurfaceUnsupported,
        };
    }

    fn makeWindowSwapchain(self: *Self, held: *SwapchainObject, native_window: zui.Surface.NativeWindow) zui_gpu.SwapchainError!void {
        const surface_functions = self.surface_functions orelse {
            self.message.set("the Vulkan loader offers no " ++ surface_extension, .{});
            return error.SurfaceUnsupported;
        };
        if (self.swapchain_functions == null) {
            self.message.set("{s} offers no " ++ swapchain_extension, .{self.adapter_name[0..self.adapter_name_len]});
            return error.SurfaceUnsupported;
        }
        held.window = .{ .surface = try self.makeSurface(native_window) };
        const window = &held.window.?;
        errdefer {
            self.destroyWindowSwapchain(window);
            held.window = null;
        }
        var supported: vk.Bool32 = 0;
        try self.surfaceCheck(surface_functions.vkGetPhysicalDeviceSurfaceSupportKHR(self.physical_device.?, self.queue_family, window.surface, &supported), "asking whether the queue presents to a window");
        if (supported == 0) {
            self.message.set("{s}'s graphics queue does not present to this {t} window", .{ self.adapter_name[0..self.adapter_name_len], native_window });
            return error.SurfaceUnsupported;
        }
        window.surface_format = try self.chooseSurfaceFormat(window.surface, held.description.format);
        const device = self.device.?;
        for (&window.presentable) |*semaphore| try swapchainStep(self.check(self.functions.vkCreateSemaphore(device, &.{}, null, semaphore), "making a semaphore"));
        for (&window.acquire_semaphores) |*acquire| try swapchainStep(self.check(self.functions.vkCreateSemaphore(device, &.{}, null, &acquire.semaphore), "making a semaphore"));
        try self.buildWindowSwapchain(window, held.description);
    }

    fn makeSurface(self: *Self, native_window: zui.Surface.NativeWindow) zui_gpu.SwapchainError!vk.SurfaceKHR {
        var surface: vk.SurfaceKHR = .null_handle;
        const result = switch (native_window) {
            .wayland => |wayland| made: {
                const functions = self.wayland_surface_functions orelse {
                    self.message.set("the Vulkan loader offers no " ++ wayland_surface_extension, .{});
                    return error.SurfaceUnsupported;
                };
                break :made functions.vkCreateWaylandSurfaceKHR(self.instance.?, &.{ .display = wayland.display, .surface = wayland.surface }, null, &surface);
            },
            .x11 => |x11| made: {
                const functions = self.xlib_surface_functions orelse {
                    self.message.set("the Vulkan loader offers no " ++ xlib_surface_extension, .{});
                    return error.SurfaceUnsupported;
                };
                break :made functions.vkCreateXlibSurfaceKHR(self.instance.?, &.{ .dpy = x11.display, .window = @intCast(x11.window) }, null, &surface);
            },
            .win32 => |win32| made: {
                if (!is_windows) unreachable;
                const functions = self.win32_surface_functions orelse {
                    self.message.set("the Vulkan loader offers no " ++ win32_surface_extension, .{});
                    return error.SurfaceUnsupported;
                };
                const program = kernel32.GetModuleHandleW(null).?;
                break :made functions.vkCreateWin32SurfaceKHR(self.instance.?, &.{ .hinstance = program, .hwnd = win32.hwnd }, null, &surface);
            },
            .cocoa, .web => unreachable,
        };
        try self.surfaceCheck(result, "making a window's surface");
        return surface;
    }

    /// The first the window offers of the formats `output` is drawn in
    /// that the device copies into it: the drawn format itself, or one a
    /// blit converts it to.
    fn chooseSurfaceFormat(self: *Self, surface: vk.SurfaceKHR, output: zui.OutputFormat) zui_gpu.SwapchainError!vk.SurfaceFormatKHR {
        var offered: [max_surface_formats]vk.SurfaceFormatKHR = undefined;
        var count: u32 = offered.len;
        try self.surfaceCheck(self.surface_functions.?.vkGetPhysicalDeviceSurfaceFormatsKHR(self.physical_device.?, surface, &count, &offered), "listing a window's formats");
        const drawn = vulkanFormat(swapchainTextureFormat(output));
        const wanted: []const vk.SurfaceFormatKHR = switch (output) {
            .sdr => &.{ .{ .format = .r8g8b8a8_unorm, .colorSpace = .srgb_nonlinear }, .{ .format = .b8g8r8a8_unorm, .colorSpace = .srgb_nonlinear } },
            .scrgb_fp16 => if (self.extended_color_space) &.{.{ .format = .r16g16b16a16_sfloat, .colorSpace = .extended_srgb_linear_ext }} else &.{},
        };
        for (wanted) |candidate| {
            const is_offered = for (offered[0..count]) |format| {
                if (format.format == candidate.format and format.colorSpace == candidate.colorSpace) break true;
            } else false;
            if (is_offered and self.copiesInto(drawn, candidate.format)) return candidate;
        }
        switch (output) {
            .sdr => self.message.set("the window offers no rgba8 or bgra8 format in sRGB that {s} copies into", .{self.adapter_name[0..self.adapter_name_len]}),
            .scrgb_fp16 => self.message.set("the window offers no rgba16_float format in extended linear sRGB{s}", .{if (self.extended_color_space) "" else ", as the Vulkan loader offers no " ++ swapchain_colorspace_extension}),
        }
        return error.SurfaceUnsupported;
    }

    fn copiesInto(self: *Self, source: vk.Format, destination: vk.Format) bool {
        if (source == destination) return true;
        const functions = &self.instance_functions;
        var source_properties: vk.FormatProperties = undefined;
        var destination_properties: vk.FormatProperties = undefined;
        functions.vkGetPhysicalDeviceFormatProperties(self.physical_device.?, source, &source_properties);
        functions.vkGetPhysicalDeviceFormatProperties(self.physical_device.?, destination, &destination_properties);
        return source_properties.optimalTilingFeatures & vk.format_feature.blit_src != 0 and destination_properties.optimalTilingFeatures & vk.format_feature.blit_dst != 0;
    }

    /// Made at the window's size where the window has one, and otherwise
    /// at `description.size` within the sizes it takes, retiring the
    /// swapchain before it, whose images no execute may still use. The
    /// host's frame clock paces presents, so mailbox is chosen where it is
    /// offered, which never blocks, and FIFO elsewhere.
    fn buildWindowSwapchain(self: *Self, window: *WindowSwapchain, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        const device = self.device.?;
        const swapchain_functions = &self.swapchain_functions.?;
        var capabilities: vk.SurfaceCapabilitiesKHR = undefined;
        try self.surfaceCheck(self.surface_functions.?.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(self.physical_device.?, window.surface, &capabilities), "reading a window's capabilities");
        const retired = window.swapchain;
        defer if (retired != .null_handle) swapchain_functions.vkDestroySwapchainKHR(device, retired, null);
        window.swapchain = .null_handle;
        window.acquired = null;
        window.condition = .current;
        window.extent = if (capabilities.currentExtent.width == vk.SurfaceCapabilitiesKHR.special_extent) .{
            .width = std.math.clamp(description.size[0], capabilities.minImageExtent.width, capabilities.maxImageExtent.width),
            .height = std.math.clamp(description.size[1], capabilities.minImageExtent.height, capabilities.maxImageExtent.height),
        } else capabilities.currentExtent;
        if (window.extent.width == 0 or window.extent.height == 0) return;
        if (capabilities.supportedUsageFlags & vk.image_usage.transfer_dst == 0) {
            self.message.set("the window's images cannot be copied into", .{});
            return error.SurfaceUnsupported;
        }
        window.readable = capabilities.supportedUsageFlags & vk.image_usage.transfer_src != 0;
        const alpha = compositeAlpha(capabilities.supportedCompositeAlpha, description.transparent) orelse {
            self.message.set("the window's compositor takes neither opaque nor premultiplied alpha", .{});
            return error.SurfaceUnsupported;
        };
        if (capabilities.minImageCount > max_swapchain_images) {
            self.message.set("the window's swapchain needs {d} images, and zui holds {d}", .{ capabilities.minImageCount, max_swapchain_images });
            return error.SurfaceUnsupported;
        }
        var image_count = @min(capabilities.minImageCount + 1, max_swapchain_images);
        if (capabilities.maxImageCount != 0) image_count = @min(image_count, capabilities.maxImageCount);
        try self.surfaceCheck(swapchain_functions.vkCreateSwapchainKHR(device, &.{
            .surface = window.surface,
            .minImageCount = image_count,
            .imageFormat = window.surface_format.format,
            .imageColorSpace = window.surface_format.colorSpace,
            .imageExtent = window.extent,
            .imageUsage = vk.image_usage.transfer_dst | if (window.readable) vk.image_usage.transfer_src else 0,
            .preTransform = capabilities.currentTransform,
            .compositeAlpha = alpha,
            .presentMode = try self.choosePresentMode(window.surface),
            .oldSwapchain = retired,
        }, null, &window.swapchain), "making a window's swapchain");
        var images: [max_swapchain_images]vk.Image = undefined;
        var listed_count: u32 = images.len;
        const listed = swapchain_functions.vkGetSwapchainImagesKHR(device, window.swapchain, &listed_count, &images);
        if (listed == .incomplete) {
            self.message.set("the window's swapchain has more than {d} images", .{max_swapchain_images});
            return error.SurfaceUnsupported;
        }
        try self.surfaceCheck(listed, "listing a window's images");
        for (images[0..listed_count], window.images[0..listed_count]) |image, *state| state.* = .{ .image = image, .memory = .null_handle, .view = .null_handle };
    }

    fn choosePresentMode(self: *Self, surface: vk.SurfaceKHR) zui_gpu.SwapchainError!vk.PresentModeKHR {
        var modes: [max_present_modes]vk.PresentModeKHR = undefined;
        var count: u32 = modes.len;
        try self.surfaceCheck(self.surface_functions.?.vkGetPhysicalDeviceSurfacePresentModesKHR(self.physical_device.?, surface, &count, &modes), "listing a window's present modes");
        return if (std.mem.indexOfScalar(vk.PresentModeKHR, modes[0..count], .mailbox) != null) .mailbox else .fifo;
    }

    /// A transparent window its compositor cannot blend by alpha, such
    /// as an X11 window of a 24-bit visual, is presented opaque.
    fn compositeAlpha(supported: vk.Flags, transparent: bool) ?vk.Flags {
        const alpha = vk.composite_alpha;
        const preferred: []const vk.Flags = if (transparent) &.{ alpha.pre_multiplied, alpha.inherit, alpha.@"opaque" } else &.{ alpha.@"opaque", alpha.inherit, alpha.pre_multiplied };
        for (preferred) |mode| if (supported & mode != 0) return mode;
        return null;
    }

    fn surfaceCheck(self: *Self, result: vk.Result, comptime what: []const u8) zui_gpu.SwapchainError!void {
        if (result.succeeded()) return;
        if (result.isOutOfMemory()) return error.OutOfMemory;
        if (result == .error_device_lost) return self.lose(what, result);
        self.message.set(what ++ " failed ({f})", .{result});
        self.appendValidationMessages();
        return if (result == .error_surface_lost_khr) error.SurfaceLost else error.SurfaceUnsupported;
    }

    /// NVIDIA's driver reports a Win32 window destroyed as out of date at
    /// the present, and only the surface's capabilities as lost.
    fn isSurfaceGone(self: *Self, window: *const WindowSwapchain) bool {
        var capabilities: vk.SurfaceCapabilitiesKHR = undefined;
        return self.surface_functions.?.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(self.physical_device.?, window.surface, &capabilities) == .error_surface_lost_khr;
    }

    fn markLost(self: *Self, window: *WindowSwapchain) void {
        self.message.set("the swapchain's window is gone", .{});
        window.condition = .lost;
    }

    /// The window's next image, where none is acquired yet; one the
    /// window does not give within 5 s, or gives out of date, leaves the
    /// swapchain out of date until it is resized.
    fn acquireImage(self: *Self, window: *WindowSwapchain) error{DeviceLost}!void {
        if (window.acquired != null or window.condition != .current or window.swapchain == .null_handle) return;
        const acquire = &window.acquire_semaphores[window.next_acquire_semaphore];
        try self.waitFor(acquire.waited_by);
        var image_index: u32 = 0;
        const result = self.swapchain_functions.?.vkAcquireNextImageKHR(self.device.?, window.swapchain, frame_wait_nanoseconds, acquire.semaphore, .null_handle, &image_index);
        switch (result) {
            .success, .suboptimal_khr => {},
            .error_out_of_date_khr, .timeout, .not_ready => {
                if (self.isSurfaceGone(window)) return self.markLost(window);
                self.message.set("acquiring a window's image failed ({f})", .{result});
                window.condition = .out_of_date;
                return;
            },
            .error_surface_lost_khr => return self.markLost(window),
            else => return self.lose("acquiring a window's image", result),
        }
        window.next_acquire_semaphore = (window.next_acquire_semaphore + 1) % window.acquire_semaphores.len;
        window.images[image_index].layout = .undefined;
        window.acquired = .{ .index = image_index, .semaphore = acquire };
    }

    /// Records the copy of the drawn image into the acquired one, which
    /// the next submit waits for.
    fn recordCopyIntoWindow(self: *Self, held: *SwapchainObject, window: *WindowSwapchain) error{DeviceLost}!*ImageState {
        const acquired = &window.acquired.?;
        try self.waitInNextSubmit(acquired);
        const command_buffer = try self.record();
        const destination = &window.images[acquired.index];
        const use = self.pendingValue();
        var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
        barriers.transition(&held.image, .transfer_src_optimal, use);
        barriers.transition(destination, .transfer_dst_optimal, use);
        barriers.flush();
        const extent: vk.Extent3D = .{ .width = @min(held.description.size[0], window.extent.width), .height = @min(held.description.size[1], window.extent.height) };
        if (window.surface_format.format == vulkanFormat(swapchainTextureFormat(held.description.format))) {
            const region = [1]vk.ImageCopy{.{ .extent = extent }};
            self.functions.vkCmdCopyImage(command_buffer, held.image.image, .transfer_src_optimal, destination.image, .transfer_dst_optimal, region.len, &region);
        } else {
            const corners: [2]vk.Offset3D = .{ .{}, .{ .x = @intCast(extent.width), .y = @intCast(extent.height), .z = 1 } };
            const region = [1]vk.ImageBlit{.{ .srcOffsets = corners, .dstOffsets = corners }};
            self.functions.vkCmdBlitImage(command_buffer, held.image.image, .transfer_src_optimal, destination.image, .transfer_dst_optimal, region.len, &region, .nearest);
        }
        return destination;
    }

    fn waitInNextSubmit(self: *Self, acquired: *AcquiredImage) error{DeviceLost}!void {
        if (acquired.waited) return;
        if (self.pending_acquire_count == self.pending_acquires.len) try self.submit();
        _ = try self.record();
        self.pending_acquires[self.pending_acquire_count] = acquired.semaphore;
        self.pending_acquire_count += 1;
        acquired.waited = true;
    }

    /// Leaves no image acquired and no execute using the window's
    /// images, so its swapchain may be made again or destroyed.
    fn settleWindow(self: *Self, window: *WindowSwapchain) error{DeviceLost}!void {
        if (window.acquired) |*acquired| try self.waitInNextSubmit(acquired);
        window.acquired = null;
        if (self.recording != null) try self.submit();
        try self.waitFor(self.last_signaled);
    }

    fn destroyWindowSwapchain(self: *Self, window: *WindowSwapchain) void {
        const device = self.device.?;
        if (window.swapchain != .null_handle) self.swapchain_functions.?.vkDestroySwapchainKHR(device, window.swapchain, null);
        for (window.presentable) |semaphore| if (semaphore != .null_handle) self.functions.vkDestroySemaphore(device, semaphore, null);
        for (window.acquire_semaphores) |acquire| if (acquire.semaphore != .null_handle) self.functions.vkDestroySemaphore(device, acquire.semaphore, null);
        self.surface_functions.?.vkDestroySurfaceKHR(self.instance.?, window.surface, null);
    }

    /// The image is made again at `size`, the old one destroyed once its
    /// last execute has finished; a window's swapchain is made again once
    /// every execute that uses its images has.
    pub fn zuiResizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        if (held.window) |*window| if (window.condition == .lost) return error.SurfaceLost;
        var description = held.description;
        description.size = size;
        const resized = try self.makeSwapchainImage(description);
        self.retire(.{ .image = held.image, .last_use = held.image.last_use });
        held.image = resized;
        held.description = description;
        if (held.window) |*window| {
            try self.settleWindow(window);
            try self.buildWindowSwapchain(window, description);
        }
    }

    pub fn zuiDestroySwapchain(self: *Self, swapchain: Swapchain) void {
        const held = self.swapchainAt(swapchain);
        if (held.window) |*window| {
            if (self.device_state == .running) self.settleWindow(window) catch {};
            self.destroyWindowSwapchain(window);
        }
        const image = held.image;
        self.swapchains[@intFromEnum(swapchain)] = null;
        self.retire(.{ .image = image, .last_use = image.last_use });
    }

    /// An `offscreen` swapchain's image is drawn once its execute runs, so
    /// presenting it only counts it. A window's acquired image is drawn,
    /// copied from the swapchain's own, and queued to present once that
    /// submit has run, its wait the API's own; a window with no area
    /// presents nothing. A swapchain the window no longer fits is
    /// `error.OutOfDate` until it is resized, and one whose window is gone
    /// `error.SurfaceLost`; neither presents.
    pub fn zuiPresent(self: *Self, swapchain: Swapchain) zui_gpu.PresentError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        if (held.window) |*window| try self.presentWindow(held, window);
        held.presented += 1;
    }

    fn presentWindow(self: *Self, held: *SwapchainObject, window: *WindowSwapchain) zui_gpu.PresentError!void {
        try self.acquireImage(window);
        switch (window.condition) {
            .current => {},
            .out_of_date => return error.OutOfDate,
            .lost => return error.SurfaceLost,
        }
        if (window.swapchain == .null_handle) return;
        const image = try self.recordCopyIntoWindow(held, window);
        const index = window.acquired.?.index;
        var barriers: Barriers = .{ .backend = self, .command_buffer = try self.record() };
        barriers.transition(image, .present_src_khr, self.pendingValue());
        barriers.flush();
        try self.submitSignalling(window.presentable[index]);
        window.acquired = null;
        self.lockQueue();
        const result = self.swapchain_functions.?.vkQueuePresentKHR(self.queue.?, &.{
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = (&window.presentable[index])[0..1],
            .swapchainCount = 1,
            .pSwapchains = (&window.swapchain)[0..1],
            .pImageIndices = (&index)[0..1],
        });
        self.unlockQueue();
        switch (result) {
            .success, .suboptimal_khr => {},
            .error_out_of_date_khr => {
                if (self.isSurfaceGone(window)) {
                    self.markLost(window);
                    return error.SurfaceLost;
                }
                self.message.set("the window no longer fits its swapchain", .{});
                window.condition = .out_of_date;
                return error.OutOfDate;
            },
            .error_surface_lost_khr => {
                self.markLost(window);
                return error.SurfaceLost;
            },
            else => return self.lose("presenting a window's image", result),
        }
    }

    pub fn presentedCount(self: *const Self, swapchain: Swapchain) u32 {
        return self.swapchainAt(swapchain).presented;
    }

    /// What was last drawn into `swapchain`'s image, as `zuiReadTexture`
    /// reads a texture. A window's is copied into its acquired image and
    /// read from there, before it is presented, where its images may be
    /// read and are the swapchain's size.
    pub fn readSwapchain(self: *Self, swapchain: Swapchain, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        const format = swapchainTextureFormat(held.description.format);
        if (held.window) |*window| if (window.readable and window.extent.width == held.description.size[0] and window.extent.height == held.description.size[1]) {
            try self.acquireImage(window);
            if (window.acquired != null) {
                const image = try self.recordCopyIntoWindow(held, window);
                try self.readTexels(image, held.description.size, format, region, into);
                if (window.surface_format.format == .b8g8r8a8_unorm) {
                    for (std.mem.bytesAsSlice([4]u8, into)) |*texel| std.mem.swap(u8, &texel[0], &texel[2]);
                }
                return;
            }
        };
        try self.readTexels(&held.image, held.description.size, format, region, into);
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
            draw_count += pass.draws.len;
        }
        if (draw_count > self.capacities.draws) violation("an execute of {d} draws, past its capacity of {d}", .{ draw_count, self.capacities.draws });
        self.staged_bytes = 0;
        if (passes.len == 0 and self.recording == null) return;
        const command_buffer = try self.record();
        for (passes) |*pass| {
            try self.recordPass(command_buffer, pass);
            for (pass.waits) |wait| self.gatherFence(self.fence_waits, &self.fence_wait_count, wait);
            for (pass.signals) |signal| self.gatherFence(self.fence_signals, &self.fence_signal_count, signal);
        }
        try self.submit();
    }

    fn recordPass(self: *Self, command_buffer: vk.CommandBuffer, pass: *const zui_gpu.Pass) error{DeviceLost}!void {
        switch (pass.target) {
            .swapchain => |swapchain| if (self.swapchainAt(swapchain).window) |*window| try self.acquireImage(window),
            .texture => {},
        }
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

    fn submit(self: *Self) error{DeviceLost}!void {
        return self.submitSignalling(null);
    }

    /// Ends and submits what was recorded, after the window images it
    /// copies into are acquired, with a signal of the timeline semaphore
    /// and of `presentable` where there is one, and moves to the next
    /// frame.
    fn submitSignalling(self: *Self, presentable: ?vk.Semaphore) error{DeviceLost}!void {
        const frame = &self.frames[self.current_frame];
        self.recording = null;
        try self.lostOnFailure(self.functions.vkEndCommandBuffer(frame.command_buffer.?), "recording the commands");
        const value = self.pendingValue();
        const command_buffers = [1]vk.CommandBufferSubmitInfo{.{ .commandBuffer = frame.command_buffer.? }};
        const acquires = self.pending_acquires[0..self.pending_acquire_count];
        const own_signals: usize = if (presentable != null) own_signal_count else own_signal_count - 1;
        var waits_without_fences: [max_pending_acquires]vk.SemaphoreSubmitInfo = undefined;
        const waits: []vk.SemaphoreSubmitInfo = if (self.fence_wait_count == 0) &waits_without_fences else self.fence_waits;
        for (acquires, waits[self.fence_wait_count..][0..acquires.len]) |acquire, *wait| wait.* = .{ .semaphore = acquire.semaphore, .value = 0, .stageMask = vk.pipeline_stage_2.all_commands };
        var signals_without_fences: [own_signal_count]vk.SemaphoreSubmitInfo = undefined;
        const signals: []vk.SemaphoreSubmitInfo = if (self.fence_signal_count == 0) &signals_without_fences else self.fence_signals;
        signals[self.fence_signal_count] = .{ .semaphore = self.timeline, .value = value, .stageMask = vk.pipeline_stage_2.all_commands };
        if (presentable) |semaphore| signals[self.fence_signal_count + 1] = .{ .semaphore = semaphore, .value = 0, .stageMask = vk.pipeline_stage_2.all_commands };
        const submits = [1]vk.SubmitInfo2{.{
            .waitSemaphoreInfoCount = @intCast(self.fence_wait_count + acquires.len),
            .pWaitSemaphoreInfos = waits.ptr,
            .commandBufferInfoCount = command_buffers.len,
            .pCommandBufferInfos = &command_buffers,
            .signalSemaphoreInfoCount = @intCast(self.fence_signal_count + own_signals),
            .pSignalSemaphoreInfos = signals.ptr,
        }};
        self.fence_wait_count = 0;
        self.fence_signal_count = 0;
        self.lockQueue();
        const submitted = self.functions.vkQueueSubmit2(self.queue.?, submits.len, &submits, .null_handle);
        self.unlockQueue();
        try self.lostOnFailure(submitted, "submitting the commands");
        for (acquires) |acquire| acquire.waited_by = value;
        self.pending_acquire_count = 0;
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
        if (retired.semaphore != .null_handle) self.functions.vkDestroySemaphore(self.device.?, retired.semaphore, null);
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
pub fn loadFunctions(comptime Table: type, comptime Handle: type, get: anytype, handle: Handle, missing: *[]const u8) ?Table {
    var table: Table = undefined;
    inline for (@typeInfo(Table).@"struct".fields) |field| {
        const found = get(handle, field.name) orelse {
            missing.* = field.name;
            return null;
        };
        @field(table, field.name) = @ptrCast(@alignCast(found));
    }
    return table;
}

fn hasExtension(extensions: []const vk.ExtensionProperties, name: []const u8) bool {
    return for (extensions) |*extension| {
        if (std.mem.eql(u8, vk.nameOf(&extension.extensionName), name)) break true;
    } else false;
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
