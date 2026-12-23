const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const vk = @import("vk.zig");
const Message = zui_gpu.Message;
const dynamic_loader = @import("dynamic_loader.zig");

const Allocator = std.mem.Allocator;
const pipelines = zui_gpu.pipelines;
const Texture = zui_gpu.Texture;
const Buffer = zui_gpu.Buffer;
const Pipeline = zui_gpu.Pipeline;
const Swapchain = zui_gpu.Swapchain;
const PixelRegion = zui_gpu.PixelRegion;
const TextureFormat = zui_gpu.TextureFormat;

const longest_wait_nanoseconds = 5 * std.time.ns_per_s;
const max_texture_side = 16384;
const widest_row_bytes = max_texture_side * 16;
/// A multiple of every texel size, as a buffer-image copy's buffer offset
/// must be.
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
const global_priority_extension = "VK_EXT_global_priority";
const memory_budget_extension = "VK_EXT_memory_budget";
const max_swapchain_images = 8;
const max_surface_formats = 64;
const max_present_modes = 16;
const max_pending_acquires = 4;
/// The timeline, and a window's `presentable`.
const own_signal_count = 2;
const spirv_magic = 0x07230203;
const texture_set = pipelines.vulkan_bindings.texture_set;
const uniform_set = pipelines.vulkan_bindings.uniform_set;

const is_windows = builtin.os.tag == .windows;

pub const loader_library_name: ?[:0]const u8 = if (dynamic_loader.opensWithDlopen(builtin.os.tag))
    "libvulkan.so.1"
else if (is_windows)
    "vulkan-1.dll"
else
    null;

pub const Library = if (is_windows) System32Library else if (loader_library_name != null) std.DynLib else void;

/// Loads only from System32, never a DLL planted beside the program or in
/// its working directory.
const System32Library = struct {
    module: *anyopaque,

    const search_system32 = 0x800;

    pub fn openZ(name: [*:0]const u8) error{FileNotFound}!System32Library {
        return .{ .module = kernel32.LoadLibraryExA(name, null, search_system32) orelse return error.FileNotFound };
    }

    pub fn lookup(library: *System32Library, comptime T: type, name: [:0]const u8) ?T {
        return @ptrCast(@alignCast(kernel32.GetProcAddress(library.module, name) orelse return null));
    }

    pub fn close(library: *System32Library) void {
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

/// zui's GPU backend on Vulkan 1.3, with the loader opened at run time.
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
    pub const zui_tenancy: zui_gpu.TenancyKinds = .initOne(.adopt);

    gpa: ?Allocator = null,
    device_state: enum { stopped, running, lost } = .stopped,
    /// The program made the instance and the device, and destroys them.
    is_adopted: bool = false,
    loader: ?Loader = null,
    /// Undefined on an adopted device.
    global_functions: vk.GlobalFunctions = undefined,
    instance: ?vk.Instance = null,
    instance_functions: vk.InstanceFunctions = undefined,
    debug_utils: ?vk.DebugUtilsFunctions = null,
    surface_functions: ?vk.SurfaceFunctions = null,
    wayland_surface_functions: ?vk.WaylandSurfaceFunctions = null,
    xlib_surface_functions: ?vk.XlibSurfaceFunctions = null,
    win32_surface_functions: ?vk.Win32SurfaceFunctions = null,
    has_swapchain_colorspace_extension: bool = false,
    swapchain_functions: ?vk.SwapchainFunctions = null,
    messenger: vk.DebugUtilsMessenger = .null_handle,
    /// On the heap, because the messenger's callback holds its address.
    validation_log: ?*ValidationLog = null,
    physical_device: ?vk.PhysicalDevice = null,
    device: ?vk.Device = null,
    functions: vk.DeviceFunctions = undefined,
    queue: ?vk.Queue = null,
    queue_family: u32 = 0,
    /// The family's second queue, or else `queue` behind `queue_lock`; null
    /// unless the start asked to share.
    producer_queue: ?vk.Queue = null,
    /// Held around each submit and present where `queue` is shared.
    queue_lock: ?zui.QueueLock = null,
    queue_priority: zui_gpu.QueuePriority = .normal,
    /// On the heap, because producers hold its address through
    /// `NativeDevice.queue_lock`.
    queue_guard: ?*SpinLock = null,
    fences: zui_gpu.validation.Table(.fence, FenceObject) = .{},
    fence_waits: []vk.SemaphoreSubmitInfo = &.{},
    fence_wait_count: usize = 0,
    fence_signals: []vk.SemaphoreSubmitInfo = &.{},
    fence_signal_count: usize = 0,
    memory_properties: vk.PhysicalDeviceMemoryProperties = undefined,
    memory: zui_gpu.DeviceMemory = .{},
    memory_bytes_at_start: u64 = 0,
    reports_memory_budget: bool = false,
    timeline: vk.Semaphore = .null_handle,
    sampler: vk.Sampler = .null_handle,
    set_layouts: [2]vk.DescriptorSetLayout = @splat(.null_handle),
    pipeline_layout: vk.PipelineLayout = .null_handle,
    upload: ?MappedBuffer = null,
    readback: ?MappedBuffer = null,
    unbound_texture: ?ImageState = null,
    unbound_uniforms: ?BufferMemory = null,
    slot_bytes: u64 = 0,
    frames: []Frame = &.{},
    current_frame: usize = 0,
    recording: ?Recording = null,
    pending_acquires: [max_pending_acquires]*AcquireSemaphore = undefined,
    pending_acquire_count: usize = 0,
    last_signaled: u64 = 0,
    textures: zui_gpu.validation.Table(.texture, TextureObject) = .{},
    buffers: zui_gpu.validation.Table(.buffer, BufferObject) = .{},
    pipeline_objects: zui_gpu.validation.Table(.pipeline, PipelineObject) = .{},
    swapchains: zui_gpu.validation.Table(.swapchain, SwapchainObject) = .{},
    retired: []Retired = &.{},
    retired_count: usize = 0,
    capacities: zui_gpu.Capacities = .{},
    staged_bytes: u32 = 0,
    largest_side: u32 = 0,
    sampled_formats: zui_gpu.TextureFormats = .initEmpty(),
    render_target_formats: zui_gpu.TextureFormats = .initEmpty(),
    adapter_name: [vk.max_physical_device_name_size]u8 = undefined,
    adapter_name_len: usize = 0,
    message: Message = .{},
    /// What an adopted device lacks, by Vulkan's name for it.
    missing: ?[]const u8 = null,

    const Loader = struct {
        /// Null for the program's.
        library: ?Library,
        get_instance_proc_addr: vk.GetInstanceProcAddr,
    };

    /// The validation layer calls back on whichever thread made the call it
    /// reports, a producer's too, so every access holds `guard`.
    const ValidationLog = struct {
        guard: SpinLock = .{},
        error_count: u64 = 0,
        message: Message = .{},

        const Mark = struct { error_count: u64, message_len: usize };

        fn mark(log: *ValidationLog) Mark {
            SpinLock.lock(&log.guard);
            defer SpinLock.unlock(&log.guard);
            return .{ .error_count = log.error_count, .message_len = log.message.len };
        }

        /// Forgets what was reported since `marked`, for a call whose failure
        /// was expected and handled.
        fn rewindTo(log: *ValidationLog, marked: Mark) void {
            SpinLock.lock(&log.guard);
            defer SpinLock.unlock(&log.guard);
            log.error_count = marked.error_count;
            log.message.len = marked.message_len;
        }
    };

    const FenceObject = struct {
        semaphore: vk.Semaphore,
        last_use: u64 = 0,
        last_signalled: u64 = 0,
    };

    /// Held only around a queue submit or present, or an access to the
    /// validation log.
    const SpinLock = struct {
        locked: std.atomic.Value(bool) = .init(false),

        fn lock(context: *anyopaque) void {
            const guard: *SpinLock = @ptrCast(@alignCast(context));
            while (guard.locked.swap(true, .acquire)) std.Thread.yield() catch std.atomic.spinLoopHint();
        }

        fn unlock(context: *anyopaque) void {
            const guard: *SpinLock = @ptrCast(@alignCast(context));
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
        allocation: Allocation,
    };

    const Allocation = struct {
        memory: vk.DeviceMemory = .null_handle,
        size: u64 = 0,
    };

    const MappedBuffer = struct {
        allocation: BufferMemory,
        bytes: [*]u8,
    };

    const ImageState = struct {
        image: vk.Image,
        /// None for a window's image.
        allocation: Allocation = .{},
        view: vk.ImageView,
        recorded_layout: vk.ImageLayout = .undefined,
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
        drawn_image: ImageState,
        window: ?WindowSwapchain = null,
        presented: u32 = 0,
    };

    /// The first pass that targets the swapchain acquires an image; the submit
    /// that copies into it waits for it.
    const WindowSwapchain = struct {
        surface: vk.SurfaceKHR,
        surface_format: vk.SurfaceFormatKHR = undefined,
        /// Null while the window has no area.
        swapchain: vk.SwapchainKHR = .null_handle,
        extent: vk.Extent2D = .{ .width = 0, .height = 0 },
        images_readable: bool = false,
        images: [max_swapchain_images]ImageState = undefined,
        /// By image index: signalled by the submit that leaves that image ready
        /// to present.
        presentable: [max_swapchain_images]vk.Semaphore = @splat(.null_handle),
        acquire_semaphores: [max_swapchain_images + 1]AcquireSemaphore = @splat(.{}),
        next_acquire_semaphore: usize = 0,
        acquired: ?AcquiredImage = null,
        condition: enum { current, out_of_date, lost } = .current,
        /// The last submit that used its images or followed its last present.
        last_use: u64 = 0,
    };

    const AcquireSemaphore = struct {
        semaphore: vk.Semaphore = .null_handle,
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

    /// `Refused` leaves its reason in `message`.
    const DeviceError = error{ OutOfMemory, DeviceLost, Refused };

    /// Batches layout transitions; each flush also records a memory barrier
    /// over every command.
    const Barriers = struct {
        backend: *Self,
        command_buffer: vk.CommandBuffer,
        pending: [16]vk.ImageMemoryBarrier2 = undefined,
        count: u32 = 0,

        fn transition(barriers: *Barriers, state: *ImageState, layout: vk.ImageLayout, use: u64) void {
            state.last_use = use;
            if (state.recorded_layout == layout) return;
            if (barriers.count == barriers.pending.len) barriers.flush();
            barriers.pending[barriers.count] = .{
                .srcStageMask = vk.pipeline_stage_2.all_commands,
                .srcAccessMask = vk.access_2.memory_write,
                .dstStageMask = vk.pipeline_stage_2.all_commands,
                .dstAccessMask = vk.access_2.memory_read | vk.access_2.memory_write,
                .oldLayout = state.recorded_layout,
                .newLayout = layout,
                .image = state.image,
            };
            barriers.count += 1;
            state.recorded_layout = layout;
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

    pub fn zuiStart(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        self.* = .{ .capacities = options.capacities, .memory = .{ .limit_bytes = options.memory_budget_bytes } };
        self.gpa = gpa;
        errdefer self.release();
        const shares = options.sharing.contains(.within_device);
        if (options.adopt) |adopted| switch (adopted) {
            .vulkan => |given| try self.adoptDevice(gpa, &given, options),
            else => {
                self.message.set("a {t} device is not one Vulkan draws on", .{adopted});
                return error.CannotAdopt;
            },
        } else if (comptime loader_library_name == null) {
            self.message.set("zui opens no Vulkan loader on this system yet", .{});
            return error.DriverMissing;
        } else {
            try self.openLoader();
            try self.makeInstance(gpa, options.validation);
            try self.pickPhysicalDevice(options.power);
            try self.makeDevice(gpa, shares, options.queue_priority);
        }
        try startStep(self.check(self.functions.vkCreateSemaphore(self.device.?, &.{
            .pNext = &vk.SemaphoreTypeCreateInfo{ .semaphoreType = .timeline },
        }, null, &self.timeline), "making the timeline semaphore"));
        try self.reserveTables(gpa, shares);
        try startStep(self.makeFrames());
        try startStep(self.makeLayouts());
        try startStep(self.makeStagingBuffers());
        try startStep(self.makeUnboundResources());
        self.memory_bytes_at_start = self.memory.held_bytes;
        self.device_state = .running;
    }

    fn adoptDevice(self: *Self, gpa: Allocator, given: *const zui.AdoptedDevice.Vulkan, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        self.is_adopted = true;
        const get: vk.GetInstanceProcAddr = @ptrFromInt(@as(usize, @intCast(given.get_instance_proc_addr)));
        self.loader = .{ .library = null, .get_instance_proc_addr = get };
        self.instance = objectAt(vk.Instance, given.instance);
        var missing: []const u8 = "";
        self.instance_functions = loadFunctions(vk.InstanceFunctions, ?vk.Instance, get, self.instance, &missing) orelse return self.refuseAdopted(missing);
        if (given.api_version < required_version) return self.refuseAdopted("VK_API_VERSION_1_3");
        const physical_device = objectAt(vk.PhysicalDevice, given.physical_device);
        var properties: vk.PhysicalDeviceProperties = undefined;
        self.instance_functions.vkGetPhysicalDeviceProperties(physical_device, &properties);
        if (properties.apiVersion < required_version) return self.refuseAdopted("VK_API_VERSION_1_3");
        if (missingEnabledFeature(given.features)) |feature| return self.refuseAdopted(feature);
        if (!hasGraphicsQueue(&self.instance_functions, physical_device, given.queue_family, given.queue_index)) return self.refuseAdopted("VK_QUEUE_GRAPHICS_BIT");
        try self.describePhysicalDevice(physical_device);
        if (options.validation) try self.listenToValidation(gpa);

        const device = objectAt(vk.Device, given.device);
        self.functions = loadFunctions(vk.DeviceFunctions, vk.Device, self.instance_functions.vkGetDeviceProcAddr, device, &missing) orelse return self.refuseAdopted(missing);
        self.device = device;
        self.queue_family = given.queue_family;
        self.functions.vkGetDeviceQueue(device, given.queue_family, given.queue_index, &self.queue);
        self.queue_lock = given.queue_lock;
        if (options.sharing.contains(.within_device)) {
            self.producer_queue = self.queue;
            if (self.queue_lock == null) try self.makeQueueGuard(gpa);
        }
        self.reports_memory_budget = isEnabled(given.extensions, memory_budget_extension);
        if (isEnabled(given.extensions, swapchain_extension)) {
            self.swapchain_functions = loadFunctions(vk.SwapchainFunctions, vk.Device, self.instance_functions.vkGetDeviceProcAddr, device, &missing) orelse return self.refuseAdopted(missing);
        }
        self.loadWindowFunctions(.{ .surface = true, .wayland = true, .xlib = true, .win32 = true, .swapchain_colorspace = true });
        if (options.surface) |surface| if (surface.nativeWindow()) |window| try self.expectPresents(surface.kind(), window);
    }

    fn refuseAdopted(self: *Self, missing: []const u8) error{FeatureMissing} {
        self.missing = missing;
        self.message.set("the program's Vulkan device has no {s}", .{missing});
        return error.FeatureMissing;
    }

    fn expectPresents(self: *Self, kind: zui.SurfaceKind, window: zui.Surface.NativeWindow) zui_gpu.StartError!void {
        if (!zui_surfaces.contains(kind)) {
            self.message.set("a {t} surface is not one Vulkan presents to", .{kind});
            return error.CannotPresent;
        }
        if (self.swapchain_functions == null) return self.refuseAdopted(swapchain_extension);
        const surface_functions = self.surface_functions orelse return self.refuseAdopted(surface_extension);
        switch (window) {
            .wayland => if (self.wayland_surface_functions == null) return self.refuseAdopted(wayland_surface_extension),
            .x11 => if (self.xlib_surface_functions == null) return self.refuseAdopted(xlib_surface_extension),
            .win32 => if (self.win32_surface_functions == null) return self.refuseAdopted(win32_surface_extension),
            .cocoa, .web => unreachable,
        }
        const surface = self.makeSurface(window) catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.SurfaceUnsupported, error.SurfaceLost => error.CannotPresent,
        };
        defer surface_functions.vkDestroySurfaceKHR(self.instance.?, surface, null);
        var supported: vk.Bool32 = 0;
        const asked = surface_functions.vkGetPhysicalDeviceSurfaceSupportKHR(self.physical_device.?, self.queue_family, surface, &supported);
        if (asked.succeeded() and supported != 0) return;
        self.message.set("{s}'s queue family {d} does not present to this {t} window", .{ self.adapter_name[0..self.adapter_name_len], self.queue_family, window });
        return error.CannotPresent;
    }

    fn makeQueueGuard(self: *Self, gpa: Allocator) Allocator.Error!void {
        const guard = try gpa.create(SpinLock);
        guard.* = .{};
        self.queue_guard = guard;
        self.queue_lock = .{ .context = guard, .lock = SpinLock.lock, .unlock = SpinLock.unlock };
    }

    fn startStep(made: DeviceError!void) zui_gpu.StartError!void {
        made catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.FeatureMissing,
        };
    }

    fn openLoader(self: *Self) zui_gpu.StartError!void {
        const name = loader_library_name.?;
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
        self.loader = .{ .library = library, .get_instance_proc_addr = get };
        self.global_functions = global;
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
        const result = self.global_functions.vkCreateInstance(&.{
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
        if (!self.global_functions.vkEnumerateInstanceExtensionProperties(null, &count, &extensions).succeeded()) return .{};
        const listed = extensions[0..count];
        return .{
            .surface = hasExtension(listed, surface_extension),
            .wayland = hasExtension(listed, wayland_surface_extension),
            .xlib = hasExtension(listed, xlib_surface_extension),
            .win32 = hasExtension(listed, win32_surface_extension),
            .swapchain_colorspace = hasExtension(listed, swapchain_colorspace_extension),
        };
    }

    fn loadWindowFunctions(self: *Self, offered: WindowExtensions) void {
        const get = self.loader.?.get_instance_proc_addr;
        var missing: []const u8 = "";
        self.surface_functions = loadFunctions(vk.SurfaceFunctions, ?vk.Instance, get, self.instance, &missing) orelse return;
        if (offered.wayland) self.wayland_surface_functions = loadFunctions(vk.WaylandSurfaceFunctions, ?vk.Instance, get, self.instance, &missing);
        if (offered.xlib) self.xlib_surface_functions = loadFunctions(vk.XlibSurfaceFunctions, ?vk.Instance, get, self.instance, &missing);
        if (offered.win32) self.win32_surface_functions = loadFunctions(vk.Win32SurfaceFunctions, ?vk.Instance, get, self.instance, &missing);
        self.has_swapchain_colorspace_extension = offered.swapchain_colorspace;
    }

    fn hasValidationLayer(self: *Self) bool {
        const global = &self.global_functions;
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
        SpinLock.lock(&log.guard);
        defer SpinLock.unlock(&log.guard);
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
        try self.describePhysicalDevice(chosen.device);
    }

    fn describePhysicalDevice(self: *Self, device: vk.PhysicalDevice) error{FeatureMissing}!void {
        const functions = &self.instance_functions;
        self.physical_device = device;
        var properties: vk.PhysicalDeviceProperties = undefined;
        functions.vkGetPhysicalDeviceProperties(device, &properties);
        const name = vk.nameOf(&properties.deviceName);
        @memcpy(self.adapter_name[0..name.len], name);
        self.adapter_name_len = name.len;
        self.largest_side = @min(properties.limits.maxImageDimension2D, max_texture_side);
        functions.vkGetPhysicalDeviceMemoryProperties(device, &self.memory_properties);
        for (std.enums.values(TextureFormat)) |format| {
            var format_properties: vk.FormatProperties = undefined;
            functions.vkGetPhysicalDeviceFormatProperties(device, vulkanFormat(format), &format_properties);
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

    fn hasGraphicsQueue(functions: *const vk.InstanceFunctions, device: vk.PhysicalDevice, family: u32, index: u32) bool {
        var families: [max_queue_families]vk.QueueFamilyProperties = undefined;
        var count: u32 = families.len;
        functions.vkGetPhysicalDeviceQueueFamilyProperties(device, &count, &families);
        return family < count and families[family].queueFlags & vk.queue_graphics_bit != 0 and index < families[family].queueCount;
    }

    fn queueCount(functions: *const vk.InstanceFunctions, device: vk.PhysicalDevice, family: u32) u32 {
        var families: [max_queue_families]vk.QueueFamilyProperties = undefined;
        var count: u32 = families.len;
        functions.vkGetPhysicalDeviceQueueFamilyProperties(device, &count, &families);
        return families[family].queueCount;
    }

    /// Lower is chosen first.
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

    fn makeDevice(self: *Self, gpa: Allocator, shares: bool, priority: zui_gpu.QueuePriority) zui_gpu.StartError!void {
        const physical_device = self.physical_device.?;
        const presents = self.surface_functions != null and try self.deviceOffers(gpa, physical_device, swapchain_extension);
        const takes_priority = priority == .high and try self.deviceOffers(gpa, physical_device, global_priority_extension);
        self.reports_memory_budget = try self.deviceOffers(gpa, physical_device, memory_budget_extension);
        const wanted = [_]struct { bool, [*:0]const u8 }{
            .{ presents, swapchain_extension },
            .{ takes_priority, global_priority_extension },
            .{ self.reports_memory_budget, memory_budget_extension },
        };
        var extensions: [wanted.len][*:0]const u8 = undefined;
        var extension_count: u32 = 0;
        for (wanted) |extension| if (extension[0]) {
            extensions[extension_count] = extension[1];
            extension_count += 1;
        };
        const family = graphicsQueueFamily(&self.instance_functions, physical_device).?;
        var vulkan13: vk.PhysicalDeviceVulkan13Features = .{ .synchronization2 = 1, .dynamicRendering = 1 };
        var vulkan12: vk.PhysicalDeviceVulkan12Features = .{ .pNext = &vulkan13, .timelineSemaphore = 1 };
        const has_producer_queue = shares and queueCount(&self.instance_functions, physical_device, family) > 1;
        const own_and_producer_priorities = [_]f32{ 1, 0.5 };
        const high_priority: vk.DeviceQueueGlobalPriorityCreateInfo = .{ .globalPriority = .high };
        var queues = [_]vk.DeviceQueueCreateInfo{.{ .pNext = if (takes_priority) &high_priority else null, .queueFamilyIndex = family, .queueCount = if (has_producer_queue) 2 else 1, .pQueuePriorities = &own_and_producer_priorities }};
        var device: ?vk.Device = null;
        const device_info: vk.DeviceCreateInfo = .{
            .pNext = &vulkan12,
            .queueCreateInfoCount = queues.len,
            .pQueueCreateInfos = &queues,
            .enabledExtensionCount = extension_count,
            .ppEnabledExtensionNames = &extensions,
        };
        const before_priority = if (self.validation_log) |log| log.mark() else null;
        var result = self.instance_functions.vkCreateDevice(physical_device, &device_info, null, &device);
        if (takes_priority) {
            if (result.succeeded()) {
                self.queue_priority = .high;
            } else {
                // NVIDIA's Linux driver refuses a high priority to a process
                // without the privilege, and the loader reports the refusal.
                if (self.validation_log) |log| log.rewindTo(before_priority.?);
                queues[0].pNext = null;
                result = self.instance_functions.vkCreateDevice(physical_device, &device_info, null, &device);
            }
        }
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
            try self.makeQueueGuard(gpa);
            self.producer_queue = queue;
        }
    }

    /// On the heap: a device may offer more extensions than `max_extensions`.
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
        self.textures = try .reserve(gpa, capacities.textures);
        self.buffers = try .reserve(gpa, capacities.buffers);
        self.pipeline_objects = try .reserve(gpa, capacities.pipelines);
        self.swapchains = try .reserve(gpa, capacities.swapchains);
        self.frames = try gpa.alloc(Frame, @max(1, capacities.frames_in_flight));
        @memset(self.frames, .{});
        const fence_count = if (shares) capacities.fences else 0;
        self.fences = try .reserve(gpa, fence_count);
        self.fence_waits = try gpa.alloc(vk.SemaphoreSubmitInfo, if (shares) fence_count + max_pending_acquires else 0);
        self.fence_signals = try gpa.alloc(vk.SemaphoreSubmitInfo, if (shares) fence_count + own_signal_count else 0);
        self.retired = try gpa.alloc(Retired, @as(usize, capacities.textures) + capacities.buffers + capacities.swapchains + fence_count + 1);
    }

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
        const allocation = try self.makeBuffer(size, usage, required, preferred, .staging_bytes);
        var bytes: ?*anyopaque = null;
        self.check(self.functions.vkMapMemory(self.device.?, allocation.allocation.memory, 0, size, 0, &bytes), "mapping a staging buffer") catch |err| {
            self.destroyBuffer(allocation);
            return err;
        };
        return .{ .allocation = allocation, .bytes = @ptrCast(bytes.?) };
    }

    fn makeUnboundResources(self: *Self) DeviceError!void {
        self.unbound_texture = try self.makeImage(.{ 1, 1 }, .rgba8_unorm, vk.image_usage.sampled | vk.image_usage.transfer_dst, .textures);
        self.unbound_uniforms = try self.makeBuffer(zui_gpu.max_uniform_range, vk.buffer_usage.uniform_buffer | vk.buffer_usage.transfer_dst, vk.memory_property.device_local, 0, .buffers);
        const command_buffer = try self.record();
        const image = &self.unbound_texture.?;
        var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
        barriers.transition(image, .transfer_dst_optimal, self.nextSignalValue());
        barriers.flush();
        const transparent: vk.ClearColorValue = .{ .float32 = @splat(0) };
        const whole: vk.ImageSubresourceRange = .{};
        self.functions.vkCmdClearColorImage(command_buffer, image.image, .transfer_dst_optimal, &transparent, 1, (&whole)[0..1]);
        self.functions.vkCmdFillBuffer(command_buffer, self.unbound_uniforms.?.buffer, 0, zui_gpu.max_uniform_range, 0);
        barriers.transition(image, .shader_read_only_optimal, self.nextSignalValue());
        barriers.flush();
        try self.submit();
    }

    pub fn zuiStop(self: *Self) void {
        self.release();
    }

    /// Keeps why a failed start failed; a second release does nothing.
    fn release(self: *Self) void {
        defer {
            const message = self.message;
            const missing = self.missing;
            const over_budget = self.memory.over_budget;
            self.* = .{ .message = message, .missing = missing, .memory = .{ .over_budget = over_budget } };
        }
        const gpa = self.gpa orelse return;
        if (self.device) |device| {
            const functions = &self.functions;
            if (self.device_state == .running) {
                for (self.swapchains.entries) |*held| if (held.*) |*swapchain| if (swapchain.window) |*window| self.settleWindow(window) catch {};
            }
            if (self.recording != null) {
                _ = functions.vkEndCommandBuffer(self.frames[self.current_frame].command_buffer.?);
                self.recording = null;
            }
            if (self.device_state == .running) self.waitFor(self.last_signaled) catch {};
            for (self.retired[0..self.retired_count]) |retired| self.destroyRetired(retired);
            for (self.textures.entries) |held| if (held) |texture| self.destroyImage(texture.state);
            for (self.swapchains.entries) |*held| if (held.*) |*swapchain| {
                if (swapchain.window) |*window| self.destroyWindowSwapchain(window);
                self.destroyImage(swapchain.drawn_image);
            };
            for (self.buffers.entries) |held| if (held) |buffer| self.destroyBuffer(buffer.allocation);
            for (self.fences.entries) |held| if (held) |fence| functions.vkDestroySemaphore(device, fence.semaphore, null);
            for (self.pipeline_objects.entries) |held| if (held) |pipeline| functions.vkDestroyPipeline(device, pipeline.pipeline, null);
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
            if (!self.is_adopted) functions.vkDestroyDevice(device, null);
        }
        if (self.instance) |instance| {
            if (self.debug_utils) |debug_utils| {
                if (self.messenger != .null_handle) debug_utils.vkDestroyDebugUtilsMessengerEXT(instance, self.messenger, null);
            }
            if (!self.is_adopted) self.instance_functions.vkDestroyInstance(instance, null);
        }
        if (Library != void) {
            if (self.loader) |*loader| if (loader.library) |*library| library.close();
        }
        if (self.validation_log) |log| gpa.destroy(log);
        self.textures.deinit(gpa);
        self.buffers.deinit(gpa);
        self.pipeline_objects.deinit(gpa);
        self.swapchains.deinit(gpa);
        gpa.free(self.frames);
        gpa.free(self.retired);
        self.fences.deinit(gpa);
        gpa.free(self.fence_waits);
        gpa.free(self.fence_signals);
        if (self.queue_guard) |guard| gpa.destroy(guard);
    }

    /// Why the last failed call failed; valid until the next call.
    pub fn failureMessage(self: *const Self) []const u8 {
        return self.message.text();
    }

    /// The validation layer's errors since start or the last failed call; 0
    /// without the layer.
    pub fn validationErrorCount(self: *Self) u64 {
        const log = self.validation_log orelse return 0;
        SpinLock.lock(&log.guard);
        defer SpinLock.unlock(&log.guard);
        return log.error_count;
    }

    /// Copies the validation layer's messages since start or the last failed
    /// call into `buffer`, cut to its length; empty without the layer.
    pub fn copyValidationLog(self: *Self, buffer: []u8) []const u8 {
        const log = self.validation_log orelse return buffer[0..0];
        SpinLock.lock(&log.guard);
        defer SpinLock.unlock(&log.guard);
        const text = log.message.text();
        const copied = @min(text.len, buffer.len);
        @memcpy(buffer[0..copied], text[0..copied]);
        return buffer[0..copied];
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
            .queue_priority = self.queue_priority,
            .device_memory_bytes = self.memory_bytes_at_start,
        };
    }

    pub fn zuiDeviceReport(self: *Self) zui_gpu.DeviceReport {
        if (self.reports_memory_budget and self.device_state == .running and self.memory.takeReading(zui_gpu.monotonicMilliseconds())) {
            var budget: vk.PhysicalDeviceMemoryBudgetPropertiesEXT = .{};
            var properties: vk.PhysicalDeviceMemoryProperties2 = .{ .pNext = &budget };
            self.instance_functions.vkGetPhysicalDeviceMemoryProperties2(self.physical_device.?, &properties);
            const heaps = properties.memoryProperties.memoryHeaps[0..properties.memoryProperties.memoryHeapCount];
            var device_local_budget: u64 = 0;
            for (heaps, budget.heapBudget[0..heaps.len]) |heap, heap_budget| {
                if (heap.flags & vk.memory_heap_device_local_bit != 0) device_local_budget += heap_budget;
            }
            self.memory.system_budget_bytes = device_local_budget;
        }
        return .{ .missing = self.missing, .over_budget = self.memory.over_budget, .memory = self.memory.report() };
    }

    pub fn zuiCreateFence(self: *Self, fence: zui_gpu.Fence) zui_gpu.ResourceError!void {
        try self.expectRunning();
        if (self.producer_queue == null) return error.Unsupported;
        const slot = self.fences.vacantSlot(fence).foundOr(refuse);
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
        const held = self.fences.remove(fence).foundOr(refuse);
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
            .queue_lock = self.queue_lock,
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

    fn fenceAt(self: *const Self, fence: zui_gpu.Fence) *FenceObject {
        return self.fences.at(fence).foundOr(refuse);
    }

    fn lastSignalled(self: *Self, fence: zui_gpu.Fence) u64 {
        return self.fenceAt(fence).last_signalled;
    }

    fn gatherFence(self: *Self, gathered: []vk.SemaphoreSubmitInfo, count: *usize, value: zui_gpu.FenceValue) void {
        const held = self.fenceAt(value.fence);
        held.last_use = self.nextSignalValue();
        for (gathered[0..count.*]) |*info| if (info.semaphore == held.semaphore) {
            info.value = @max(info.value, value.value);
            return;
        };
        gathered[count.*] = .{ .semaphore = held.semaphore, .value = value.value, .stageMask = vk.pipeline_stage_2.all_commands };
        count.* += 1;
    }

    fn lockQueue(self: *Self) void {
        if (self.queue_lock) |queue_lock| queue_lock.lock(queue_lock.context);
    }

    fn unlockQueue(self: *Self) void {
        if (self.queue_lock) |queue_lock| queue_lock.unlock(queue_lock.context);
    }

    pub fn zuiCreatePipeline(self: *Self, pipeline: Pipeline, description: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void {
        try self.expectRunning();
        const slot = self.pipeline_objects.vacantSlot(pipeline).foundOr(refuse);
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
        self.moveValidationLogIntoMessage();
        return error.PipelineRejected;
    }

    pub fn zuiCreateTexture(self: *Self, texture: Texture, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const slot = self.textures.vacantSlot(texture).foundOr(refuse);
        if (!self.zuiCapabilities().allows(description)) return error.Unsupported;
        var usage: vk.Flags = vk.image_usage.transfer_src | vk.image_usage.transfer_dst;
        if (description.uses.contains(.sampled)) usage |= vk.image_usage.sampled;
        if (description.uses.contains(.render_target) or description.uses.contains(.drawn_into)) usage |= vk.image_usage.color_attachment;
        const state = self.makeImage(description.size, description.format, usage, .textures) catch |err| return switch (err) {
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

    /// A producer on another queue gets the image already in its sampled
    /// layout, so the transition must finish first.
    fn makeSampleableNow(self: *Self, state: *ImageState) error{DeviceLost}!void {
        var barriers: Barriers = .{ .backend = self, .command_buffer = try self.record() };
        barriers.transition(state, .shader_read_only_optimal, self.nextSignalValue());
        barriers.flush();
        try self.submit();
        try self.waitFor(self.last_signaled);
    }

    pub fn zuiWriteTexture(self: *Self, texture: Texture, region: PixelRegion, texels: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const held = self.textureAt(texture);
        if (zui_gpu.validation.regionViolation(region, held.description.size, held.description.format, texels.len)) |reason| refuse(reason);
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
            barriers.transition(&held.state, .transfer_dst_optimal, self.nextSignalValue());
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
        const held = self.textures.remove(texture).foundOr(refuse);
        self.retire(.{ .image = held.state, .last_use = held.state.last_use });
    }

    pub fn zuiCreateBuffer(self: *Self, buffer: Buffer, description: zui_gpu.BufferDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const slot = self.buffers.vacantSlot(buffer).foundOr(refuse);
        if (description.size == 0) return error.Unsupported;
        // Every range of uniforms is bound max_uniform_range long, so one near the end must not reach past the buffer.
        const size: u64, const usage = switch (description.use) {
            .instances => .{ description.size, vk.buffer_usage.vertex_buffer },
            .uniforms => .{ std.mem.alignForward(u64, description.size, zui_gpu.uniform_alignment) + zui_gpu.max_uniform_range, vk.buffer_usage.uniform_buffer },
        };
        const allocation = self.makeBuffer(size, usage | vk.buffer_usage.transfer_dst, vk.memory_property.device_local, 0, .buffers) catch |err| return switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
            error.Refused => error.Unsupported,
        };
        slot.* = .{ .description = description, .allocation = allocation };
    }

    pub fn zuiWriteBuffer(self: *Self, buffer: Buffer, offset: u32, bytes: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const held = self.bufferAt(buffer);
        if (zui_gpu.validation.writeViolation(buffer, held.description.size, offset, bytes.len)) |reason| refuse(reason);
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
            held.last_use = self.nextSignalValue();
            var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
            barriers.flush();
            const copy = [1]vk.BufferCopy{.{ .srcOffset = source_offset, .dstOffset = offset + written, .size = chunk }};
            self.functions.vkCmdCopyBuffer(command_buffer, upload.allocation.buffer, held.allocation.buffer, copy.len, &copy);
            recording.upload_used = start + chunk;
            written += chunk;
        }
    }

    pub fn zuiDestroyBuffer(self: *Self, buffer: Buffer) void {
        const held = self.buffers.remove(buffer).foundOr(refuse);
        self.retire(.{ .buffer = held.allocation, .last_use = held.last_use });
    }

    pub fn zuiCreateSwapchain(self: *Self, swapchain: Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const slot = self.swapchains.vacantSlot(swapchain).foundOr(refuse);
        if (!zui_surfaces.contains(surface.kind())) {
            self.message.set("a {t} surface is not one Vulkan presents to", .{surface.kind()});
            return error.SurfaceUnsupported;
        }
        const native_window = surface.nativeWindow();
        slot.* = .{ .description = description, .drawn_image = try self.makeSwapchainImage(description) };
        const window = native_window orelse return;
        self.makeWindowSwapchain(&slot.*.?, window) catch |err| {
            self.destroyImage(slot.*.?.drawn_image);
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
        return swapchainStep(self.makeImage(description.size, format, vk.image_usage.color_attachment | vk.image_usage.transfer_src | vk.image_usage.transfer_dst, .swapchains));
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

    fn chooseSurfaceFormat(self: *Self, surface: vk.SurfaceKHR, output: zui.OutputFormat) zui_gpu.SwapchainError!vk.SurfaceFormatKHR {
        var offered: [max_surface_formats]vk.SurfaceFormatKHR = undefined;
        var count: u32 = offered.len;
        try self.surfaceCheck(self.surface_functions.?.vkGetPhysicalDeviceSurfaceFormatsKHR(self.physical_device.?, surface, &count, &offered), "listing a window's formats");
        const drawn = vulkanFormat(swapchainTextureFormat(output));
        const wanted: []const vk.SurfaceFormatKHR = switch (output) {
            .sdr => &.{ .{ .format = .r8g8b8a8_unorm, .colorSpace = .srgb_nonlinear }, .{ .format = .b8g8r8a8_unorm, .colorSpace = .srgb_nonlinear } },
            .scrgb_fp16 => if (self.has_swapchain_colorspace_extension) &.{.{ .format = .r16g16b16a16_sfloat, .colorSpace = .extended_srgb_linear_ext }} else &.{},
        };
        for (wanted) |candidate| {
            const is_offered = for (offered[0..count]) |format| {
                if (format.format == candidate.format and format.colorSpace == candidate.colorSpace) break true;
            } else false;
            if (is_offered and self.copiesInto(drawn, candidate.format)) return candidate;
        }
        switch (output) {
            .sdr => self.message.set("the window offers no rgba8 or bgra8 format in sRGB that {s} copies into", .{self.adapter_name[0..self.adapter_name_len]}),
            .scrgb_fp16 => self.message.set("the window offers no rgba16_float format in extended linear sRGB{s}", .{if (self.has_swapchain_colorspace_extension) "" else ", as the Vulkan loader offers no " ++ swapchain_colorspace_extension}),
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
        window.extent = if (capabilities.currentExtent.width == vk.SurfaceCapabilitiesKHR.extent_chosen_by_swapchain) .{
            .width = std.math.clamp(description.size[0], capabilities.minImageExtent.width, capabilities.maxImageExtent.width),
            .height = std.math.clamp(description.size[1], capabilities.minImageExtent.height, capabilities.maxImageExtent.height),
        } else capabilities.currentExtent;
        if (window.extent.width == 0 or window.extent.height == 0) return;
        if (capabilities.supportedUsageFlags & vk.image_usage.transfer_dst == 0) {
            self.message.set("the window's images cannot be copied into", .{});
            return error.SurfaceUnsupported;
        }
        window.images_readable = capabilities.supportedUsageFlags & vk.image_usage.transfer_src != 0;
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
            .imageUsage = vk.image_usage.transfer_dst | if (window.images_readable) vk.image_usage.transfer_src else 0,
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
        for (images[0..listed_count], window.images[0..listed_count]) |image, *state| state.* = .{ .image = image, .view = .null_handle };
    }

    fn choosePresentMode(self: *Self, surface: vk.SurfaceKHR) zui_gpu.SwapchainError!vk.PresentModeKHR {
        var modes: [max_present_modes]vk.PresentModeKHR = undefined;
        var count: u32 = modes.len;
        try self.surfaceCheck(self.surface_functions.?.vkGetPhysicalDeviceSurfacePresentModesKHR(self.physical_device.?, surface, &count, &modes), "listing a window's present modes");
        // NVIDIA's Windows driver waits for every queue of the device, the
        // program's too, at a mailbox swapchain's resize, or its present to
        // a hidden window, and at neither with fifo.
        if (is_windows and self.is_adopted) return .fifo;
        // The host's frame clock paces presents, so mailbox, which never
        // blocks, wins.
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
        self.moveValidationLogIntoMessage();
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

    /// An image not given in time, or out of date, leaves the swapchain out of
    /// date until resized.
    fn acquireImage(self: *Self, window: *WindowSwapchain) error{DeviceLost}!void {
        if (window.acquired != null or window.condition != .current or window.swapchain == .null_handle) return;
        const acquire = &window.acquire_semaphores[window.next_acquire_semaphore];
        try self.waitFor(acquire.waited_by);
        var image_index: u32 = 0;
        const result = self.swapchain_functions.?.vkAcquireNextImageKHR(self.device.?, window.swapchain, longest_wait_nanoseconds, acquire.semaphore, .null_handle, &image_index);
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
        window.images[image_index].recorded_layout = .undefined;
        window.acquired = .{ .index = image_index, .semaphore = acquire };
    }

    fn recordCopyIntoWindow(self: *Self, held: *SwapchainObject, window: *WindowSwapchain) error{DeviceLost}!*ImageState {
        const acquired = &window.acquired.?;
        try self.waitInNextSubmit(window);
        const command_buffer = try self.record();
        const destination = &window.images[acquired.index];
        const use = self.nextSignalValue();
        window.last_use = use;
        var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
        barriers.transition(&held.drawn_image, .transfer_src_optimal, use);
        barriers.transition(destination, .transfer_dst_optimal, use);
        barriers.flush();
        const extent: vk.Extent3D = .{ .width = @min(held.description.size[0], window.extent.width), .height = @min(held.description.size[1], window.extent.height) };
        if (window.surface_format.format == vulkanFormat(swapchainTextureFormat(held.description.format))) {
            const region = [1]vk.ImageCopy{.{ .extent = extent }};
            self.functions.vkCmdCopyImage(command_buffer, held.drawn_image.image, .transfer_src_optimal, destination.image, .transfer_dst_optimal, region.len, &region);
        } else {
            const corners: [2]vk.Offset3D = .{ .{}, .{ .x = @intCast(extent.width), .y = @intCast(extent.height), .z = 1 } };
            const region = [1]vk.ImageBlit{.{ .srcOffsets = corners, .dstOffsets = corners }};
            self.functions.vkCmdBlitImage(command_buffer, held.drawn_image.image, .transfer_src_optimal, destination.image, .transfer_dst_optimal, region.len, &region, .nearest);
        }
        return destination;
    }

    fn waitInNextSubmit(self: *Self, window: *WindowSwapchain) error{DeviceLost}!void {
        const acquired = &window.acquired.?;
        if (acquired.waited) return;
        if (self.pending_acquire_count == self.pending_acquires.len) try self.submit();
        _ = try self.record();
        self.pending_acquires[self.pending_acquire_count] = acquired.semaphore;
        self.pending_acquire_count += 1;
        acquired.waited = true;
        window.last_use = self.nextSignalValue();
    }

    /// Leaves no image acquired and no execute or present using the
    /// window's images, so its swapchain may be made again or destroyed.
    fn settleWindow(self: *Self, window: *WindowSwapchain) error{DeviceLost}!void {
        if (window.acquired != null) try self.waitInNextSubmit(window);
        window.acquired = null;
        if (window.last_use > self.last_signaled) try self.submit();
        try self.waitFor(window.last_use);
    }

    fn destroyWindowSwapchain(self: *Self, window: *WindowSwapchain) void {
        const device = self.device.?;
        if (window.swapchain != .null_handle) self.swapchain_functions.?.vkDestroySwapchainKHR(device, window.swapchain, null);
        for (window.presentable) |semaphore| if (semaphore != .null_handle) self.functions.vkDestroySemaphore(device, semaphore, null);
        for (window.acquire_semaphores) |acquire| if (acquire.semaphore != .null_handle) self.functions.vkDestroySemaphore(device, acquire.semaphore, null);
        self.surface_functions.?.vkDestroySurfaceKHR(self.instance.?, window.surface, null);
    }

    pub fn zuiResizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        if (held.window) |*window| if (window.condition == .lost) return error.SurfaceLost;
        var description = held.description;
        description.size = size;
        const resized = try self.makeSwapchainImage(description);
        self.retire(.{ .image = held.drawn_image, .last_use = held.drawn_image.last_use });
        held.drawn_image = resized;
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
        const image = held.drawn_image;
        self.swapchains.slot(swapchain).foundOr(refuse).* = null;
        self.retire(.{ .image = image, .last_use = image.last_use });
    }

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
        barriers.transition(image, .present_src_khr, self.nextSignalValue());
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
        const marked = if (result == .error_device_lost) result else self.signalAfterPresent(window);
        self.unlockQueue();
        try self.lostOnFailure(marked, "signalling after a present");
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

    /// A present signals nothing itself, and waits for `presentable` even
    /// when it is refused, so a submit after it on the same queue tells when
    /// that wait is over.
    fn signalAfterPresent(self: *Self, window: *WindowSwapchain) vk.Result {
        const value = self.nextSignalValue();
        const signals = [1]vk.SemaphoreSubmitInfo{.{ .semaphore = self.timeline, .value = value, .stageMask = vk.pipeline_stage_2.all_commands }};
        const submits = [1]vk.SubmitInfo2{.{ .commandBufferInfoCount = 0, .pCommandBufferInfos = &.{}, .signalSemaphoreInfoCount = signals.len, .pSignalSemaphoreInfos = &signals }};
        const result = self.functions.vkQueueSubmit2(self.queue.?, submits.len, &submits, .null_handle);
        if (result.succeeded()) {
            self.last_signaled = value;
            window.last_use = value;
        }
        return result;
    }

    /// How many times the swapchain was presented.
    pub fn presentedCount(self: *const Self, swapchain: Swapchain) u32 {
        return self.swapchainAt(swapchain).presented;
    }

    /// Reads what was last drawn into the swapchain, from the window's acquired
    /// image where it is readable and the same size.
    pub fn readSwapchain(self: *Self, swapchain: Swapchain, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        const format = swapchainTextureFormat(held.description.format);
        if (held.window) |*window| if (window.images_readable and window.extent.width == held.description.size[0] and window.extent.height == held.description.size[1]) {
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
        try self.readTexels(&held.drawn_image, held.description.size, format, region, into);
    }

    pub fn zuiReadTexture(self: *Self, texture: Texture, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.textureAt(texture);
        if (zui_gpu.validation.readBackViolation(texture, held.description.uses)) |reason| refuse(reason);
        try self.readTexels(&held.state, held.description.size, held.description.format, region, into);
    }

    fn readTexels(self: *Self, state: *ImageState, size: [2]u32, format: TextureFormat, region: PixelRegion, into: []u8) error{DeviceLost}!void {
        if (zui_gpu.validation.regionViolation(region, size, format, into.len)) |reason| refuse(reason);
        if (region.width == 0 or region.height == 0) return;
        const row_bytes = region.width * format.bytesPerTexel();
        const rows_per_band: u32 = @intCast(self.slot_bytes / row_bytes);
        const readback = self.readback.?;
        var row: u32 = 0;
        while (row < region.height) {
            const rows = @min(region.height - row, rows_per_band);
            const command_buffer = try self.record();
            var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
            barriers.transition(state, .transfer_src_optimal, self.nextSignalValue());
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

    pub fn zuiExecute(self: *Self, passes: []const zui_gpu.Pass) zui_gpu.ExecuteError!void {
        try self.expectRunning();
        if (zui_gpu.validation.passCountViolation(passes.len, self.capacities)) |reason| refuse(reason);
        var draw_count: usize = 0;
        for (passes) |*pass| {
            draw_count += pass.draws.len;
        }
        if (zui_gpu.validation.drawCountViolation(draw_count, self.capacities)) |reason| refuse(reason);
        if (zui_gpu.validation.fenceOrderViolation(passes, self, lastSignalled)) |reason| refuse(reason);
        self.staged_bytes = 0;
        if (passes.len == 0 and self.recording == null) return;
        const command_buffer = try self.record();
        for (passes) |*pass| {
            try self.recordPass(command_buffer, pass);
            for (pass.waits) |wait| self.gatherFence(self.fence_waits, &self.fence_wait_count, wait);
            for (pass.signals) |signal| {
                self.gatherFence(self.fence_signals, &self.fence_signal_count, signal);
                self.fenceAt(signal.fence).last_signalled = signal.value;
            }
        }
        try self.submit();
    }

    fn recordPass(self: *Self, command_buffer: vk.CommandBuffer, pass: *const zui_gpu.Pass) error{DeviceLost}!void {
        switch (pass.target) {
            .swapchain => |swapchain| if (self.swapchainAt(swapchain).window) |*window| try self.acquireImage(window),
            .texture => {},
        }
        const use = self.nextSignalValue();
        const target = self.targetOf(pass.target);
        var barriers: Barriers = .{ .backend = self, .command_buffer = command_buffer };
        barriers.transition(target.state, .color_attachment_optimal, use);
        for (pass.draws) |*draw| {
            for (draw.textures) |bound| {
                const texture = bound orelse continue;
                const held = self.textureAt(texture);
                if (zui_gpu.validation.samplingViolation(texture, held.description.uses, &held.state == target.state)) |reason| refuse(reason);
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
        if (zui_gpu.validation.targetFormatViolation(draw.pipeline, pipeline.target_format, target.format)) |reason| refuse(reason);
        const functions = &self.functions;
        const recording = &self.recording.?;
        if (recording.pipeline != pipeline.pipeline) {
            functions.vkCmdBindPipeline(command_buffer, .graphics, pipeline.pipeline);
            recording.pipeline = pipeline.pipeline;
        }
        const scissor = draw.scissor orelse PixelRegion.whole(target.size);
        if (zui_gpu.validation.scissorViolation(scissor, target.size)) |reason| refuse(reason);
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
                if (zui_gpu.validation.uniformsViolation(uniform_range)) |reason| refuse(reason);
                break :bound .{ .buffer = self.expectRange(uniform_range, .uniforms).allocation.buffer, .offset = uniform_range.offset, .range = zui_gpu.max_uniform_range };
            } else .{ .buffer = self.unbound_uniforms.?.buffer, .offset = 0, .range = zui_gpu.max_uniform_range };
        }
        const write = [1]vk.WriteDescriptorSet{.{ .dstSet = set, .dstBinding = 0, .descriptorCount = ranges.len, .descriptorType = .uniform_buffer, .pBufferInfo = &ranges }};
        self.functions.vkUpdateDescriptorSets(self.device.?, write.len, &write, 0, null);
        self.functions.vkCmdBindDescriptorSets(command_buffer, .graphics, self.pipeline_layout, uniform_set, 1, (&set)[0..1], 0, null);
    }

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

    /// Waits for this frame's last submit before it begins recording.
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

    fn submitSignalling(self: *Self, presentable: ?vk.Semaphore) error{DeviceLost}!void {
        const frame = &self.frames[self.current_frame];
        self.recording = null;
        try self.lostOnFailure(self.functions.vkEndCommandBuffer(frame.command_buffer.?), "recording the commands");
        const value = self.nextSignalValue();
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

    fn nextSignalValue(self: *const Self) u64 {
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
        const result = self.functions.vkWaitSemaphores(self.device.?, &.{ .semaphoreCount = 1, .pSemaphores = &semaphores, .pValues = &values }, longest_wait_nanoseconds);
        if (result == .timeout) {
            self.message.set("an execute did not finish within {d} s", .{longest_wait_nanoseconds / std.time.ns_per_s});
            self.device_state = .lost;
            return error.DeviceLost;
        }
        try self.lostOnFailure(result, "waiting for an execute");
    }

    fn retire(self: *Self, retired: Retired) void {
        const finished = self.device_state != .running or (self.completedValue() catch std.math.maxInt(u64)) >= retired.last_use;
        if (finished) return self.destroyRetired(retired);
        if (self.retired_count == self.retired.len) self.makeRoomInRetired();
        if (self.device_state != .running) return self.destroyRetired(retired);
        self.retired[self.retired_count] = retired;
        self.retired_count += 1;
    }

    /// Waits for the oldest only where none has finished.
    fn makeRoomInRetired(self: *Self) void {
        self.destroyFinishedRetired();
        if (self.retired_count < self.retired.len) return;
        var oldest: u64 = std.math.maxInt(u64);
        for (self.retired) |retired| oldest = @min(oldest, retired.last_use);
        if (oldest > self.last_signaled) self.submit() catch return;
        self.waitFor(oldest) catch return;
        self.destroyFinishedRetired();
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

    fn makeImage(self: *Self, size: [2]u32, format: TextureFormat, usage: vk.Flags, capacity: zui_gpu.Capacity) DeviceError!ImageState {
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
        const allocation = try self.allocateMemory(requirements, vk.memory_property.device_local, 0, capacity);
        errdefer self.freeMemory(allocation);
        try self.check(functions.vkBindImageMemory(device, image, allocation.memory, 0), "binding an image's memory");
        var view: vk.ImageView = .null_handle;
        try self.check(functions.vkCreateImageView(device, &.{ .image = image, .format = vulkanFormat(format) }, null, &view), "making an image's view");
        return .{ .image = image, .allocation = allocation, .view = view };
    }

    fn destroyImage(self: *Self, state: ImageState) void {
        const device = self.device.?;
        self.functions.vkDestroyImageView(device, state.view, null);
        self.functions.vkDestroyImage(device, state.image, null);
        self.freeMemory(state.allocation);
    }

    fn makeBuffer(self: *Self, size: u64, usage: vk.Flags, required: vk.Flags, preferred: vk.Flags, capacity: zui_gpu.Capacity) DeviceError!BufferMemory {
        const device = self.device.?;
        const functions = &self.functions;
        var buffer: vk.Buffer = .null_handle;
        try self.check(functions.vkCreateBuffer(device, &.{ .size = size, .usage = usage }, null, &buffer), "making a buffer");
        errdefer functions.vkDestroyBuffer(device, buffer, null);
        var requirements: vk.MemoryRequirements = undefined;
        functions.vkGetBufferMemoryRequirements(device, buffer, &requirements);
        const allocation = try self.allocateMemory(requirements, required, preferred, capacity);
        errdefer self.freeMemory(allocation);
        try self.check(functions.vkBindBufferMemory(device, buffer, allocation.memory, 0), "binding a buffer's memory");
        return .{ .buffer = buffer, .allocation = allocation };
    }

    fn destroyBuffer(self: *Self, allocation: BufferMemory) void {
        self.functions.vkDestroyBuffer(self.device.?, allocation.buffer, null);
        self.freeMemory(allocation.allocation);
    }

    fn freeMemory(self: *Self, allocation: Allocation) void {
        self.functions.vkFreeMemory(self.device.?, allocation.memory, null);
        self.memory.give(allocation.size);
    }

    fn allocateMemory(self: *Self, requirements: vk.MemoryRequirements, required: vk.Flags, preferred: vk.Flags, capacity: zui_gpu.Capacity) DeviceError!Allocation {
        const type_index = self.memoryType(requirements.memoryTypeBits, required | preferred) orelse self.memoryType(requirements.memoryTypeBits, required) orelse {
            self.message.set("the device has no memory of the properties 0x{x} for a resource", .{required});
            return error.Refused;
        };
        self.memory.take(requirements.size, capacity) catch |err| {
            self.message.set("{d} bytes more for {t} would pass the budget of {d}", .{ requirements.size, capacity, self.memory.limit_bytes.? });
            return err;
        };
        errdefer self.memory.give(requirements.size);
        var memory: vk.DeviceMemory = .null_handle;
        try self.check(self.functions.vkAllocateMemory(self.device.?, &.{ .allocationSize = requirements.size, .memoryTypeIndex = type_index }, null, &memory), "allocating memory");
        return .{ .memory = memory, .size = requirements.size };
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
        self.moveValidationLogIntoMessage();
        return error.Refused;
    }

    fn lostOnFailure(self: *Self, result: vk.Result, comptime what: []const u8) error{DeviceLost}!void {
        if (!result.succeeded()) return self.lose(what, result);
    }

    fn lose(self: *Self, comptime what: []const u8, result: vk.Result) error{DeviceLost} {
        self.message.set(what ++ " failed ({f})", .{result});
        self.moveValidationLogIntoMessage();
        self.device_state = .lost;
        return error.DeviceLost;
    }

    fn moveValidationLogIntoMessage(self: *Self) void {
        const log = self.validation_log orelse return;
        SpinLock.lock(&log.guard);
        defer SpinLock.unlock(&log.guard);
        self.message.append("{s}", .{log.message.text()});
        log.error_count = 0;
        log.message = .{};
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

    fn textureAt(self: *const Self, texture: Texture) *TextureObject {
        return self.textures.at(texture).foundOr(refuse);
    }

    fn bufferAt(self: *const Self, buffer: Buffer) *BufferObject {
        return self.buffers.at(buffer).foundOr(refuse);
    }

    fn pipelineAt(self: *const Self, pipeline: Pipeline) *const PipelineObject {
        return self.pipeline_objects.at(pipeline).foundOr(refuse);
    }

    fn swapchainAt(self: *const Self, swapchain: Swapchain) *SwapchainObject {
        return self.swapchains.at(swapchain).foundOr(refuse);
    }

    fn targetOf(self: *const Self, target: zui_gpu.Target) RenderTarget {
        switch (target) {
            .swapchain => |swapchain| {
                const held = self.swapchainAt(swapchain);
                return .{ .state = &held.drawn_image, .size = held.description.size, .format = swapchainTextureFormat(held.description.format) };
            },
            .texture => |texture| {
                const held = self.textureAt(texture);
                if (zui_gpu.validation.renderTargetViolation(texture, held.description.uses)) |reason| refuse(reason);
                return .{ .state = &held.state, .size = held.description.size, .format = held.description.format };
            },
        }
    }

    fn expectRange(self: *const Self, range: zui_gpu.BufferRange, use: zui_gpu.BufferUse) *BufferObject {
        const held = self.bufferAt(range.buffer);
        if (zui_gpu.validation.rangeViolation(range, use, held.description)) |reason| refuse(reason);
        return held;
    }

    fn refuse(reason: zui_gpu.validation.Violation) noreturn {
        violation("{f}", .{reason});
    }

    fn violation(comptime format: []const u8, arguments: anytype) noreturn {
        std.debug.panic("zui_gpu_vulkan.Vulkan: " ++ format ++ ", which the GPU contract forbids", arguments);
    }
};

/// Looks up each field of `Table` by its own name, so field names must be
/// the entry points' names.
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

fn objectAt(comptime Object: type, address: u64) Object {
    return @ptrFromInt(@as(usize, @intCast(address)));
}

/// `features` is the address of a `VkPhysicalDeviceFeatures2` chain, which
/// enables a feature in its version's structure or in one of its own.
fn missingEnabledFeature(features: u64) ?[]const u8 {
    var has_timeline_semaphore = false;
    var has_synchronization2 = false;
    var has_dynamic_rendering = false;
    var next: ?*const vk.BaseInStructure = @ptrFromInt(@as(usize, @intCast(features)));
    while (next) |structure| : (next = structure.pNext) switch (structure.sType) {
        .physical_device_vulkan_1_2_features => has_timeline_semaphore = @as(*const vk.PhysicalDeviceVulkan12Features, @ptrCast(structure)).timelineSemaphore != 0,
        .physical_device_vulkan_1_3_features => {
            const vulkan13: *const vk.PhysicalDeviceVulkan13Features = @ptrCast(structure);
            has_synchronization2 = vulkan13.synchronization2 != 0;
            has_dynamic_rendering = vulkan13.dynamicRendering != 0;
        },
        .physical_device_timeline_semaphore_features => has_timeline_semaphore = @as(*const vk.SingleFeature, @ptrCast(structure)).enabled != 0,
        .physical_device_synchronization_2_features => has_synchronization2 = @as(*const vk.SingleFeature, @ptrCast(structure)).enabled != 0,
        .physical_device_dynamic_rendering_features => has_dynamic_rendering = @as(*const vk.SingleFeature, @ptrCast(structure)).enabled != 0,
        else => {},
    };
    if (!has_timeline_semaphore) return "timelineSemaphore";
    if (!has_synchronization2) return "synchronization2";
    if (!has_dynamic_rendering) return "dynamicRendering";
    return null;
}

fn isEnabled(extensions: []const [*:0]const u8, name: []const u8) bool {
    return for (extensions) |extension| {
        if (std.mem.eql(u8, std.mem.span(extension), name)) break true;
    } else false;
}

fn hasExtension(extensions: []const vk.ExtensionProperties, name: []const u8) bool {
    return for (extensions) |*extension| {
        if (std.mem.eql(u8, vk.nameOf(&extension.extensionName), name)) break true;
    } else false;
}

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

const CallbackThreadWitness = struct {
    callback_thread: std.atomic.Value(std.Thread.Id) = .init(0),

    fn onMessage(_: vk.Flags, _: vk.Flags, _: *const vk.DebugUtilsMessengerCallbackData, user_data: ?*anyopaque) callconv(vk.call_convention) vk.Bool32 {
        const witness: *CallbackThreadWitness = @ptrCast(@alignCast(user_data.?));
        witness.callback_thread.store(std.Thread.getCurrentId(), .release);
        return 0;
    }
};

fn makeBuffersOfNoSize(functions: *const vk.DeviceFunctions, device: vk.Device, producer_thread: *std.atomic.Value(std.Thread.Id), producing: *std.atomic.Value(bool)) void {
    producer_thread.store(std.Thread.getCurrentId(), .release);
    for (0..200) |_| {
        var buffer: vk.Buffer = .null_handle;
        _ = functions.vkCreateBuffer(device, &.{ .size = 0, .usage = vk.buffer_usage.transfer_src }, null, &buffer);
        if (buffer != .null_handle) functions.vkDestroyBuffer(device, buffer, null);
    }
    producing.store(false, .release);
}

test "the validation layer reports a producer's call on the producer's thread, while the backend reads and clears its log" {
    var backend: Vulkan = .{};
    backend.zuiStart(std.testing.allocator, &zui_gpu.producer_start_options) catch |err| switch (err) {
        error.DriverMissing, error.NoSuitableAdapter => return error.SkipZigTest,
        else => return err,
    };
    defer backend.zuiStop();
    const debug_utils = backend.debug_utils orelse return error.SkipZigTest;
    var witness: CallbackThreadWitness = .{};
    var messenger: vk.DebugUtilsMessenger = .null_handle;
    try std.testing.expect(debug_utils.vkCreateDebugUtilsMessengerEXT(backend.instance.?, &.{
        .messageSeverity = vk.debug_utils_message_severity.@"error",
        .messageType = vk.debug_utils_message_type.validation,
        .pfnUserCallback = &CallbackThreadWitness.onMessage,
        .pUserData = &witness,
    }, null, &messenger).succeeded());
    defer debug_utils.vkDestroyDebugUtilsMessengerEXT(backend.instance.?, messenger, null);

    var producer_thread: std.atomic.Value(std.Thread.Id) = .init(0);
    var producing: std.atomic.Value(bool) = .init(true);
    const producer = try std.Thread.spawn(.{}, makeBuffersOfNoSize, .{ &backend.functions, backend.device.?, &producer_thread, &producing });
    var reported = false;
    var still_producing = true;
    while (still_producing) {
        still_producing = producing.load(.acquire);
        _ = backend.validationErrorCount();
        backend.message = .{};
        backend.moveValidationLogIntoMessage();
        reported = reported or std.mem.indexOf(u8, backend.failureMessage(), "VUID-VkBufferCreateInfo-size") != null;
    }
    producer.join();

    try std.testing.expect(reported);
    const callback_thread = witness.callback_thread.load(.acquire);
    try std.testing.expectEqual(producer_thread.load(.acquire), callback_thread);
    try std.testing.expect(callback_thread != std.Thread.getCurrentId());
}
