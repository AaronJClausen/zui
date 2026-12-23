const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const vk = @import("vk.zig");
const vulkan = @import("vulkan.zig");
const loadFunctions = vulkan.loadFunctions;

const Library = vulkan.Library;
const required_version = vk.makeApiVersion(1, 3, 0);
const longest_wait_nanoseconds = 10 * std.time.ns_per_s;

/// A Vulkan device made as a program would make its own, with a queue for
/// zui and another that copies buffers for about a second, for the tests
/// of adoption.
///
/// ```zig
/// var program: zui_gpu_vulkan.ProgramDevice = .{};
/// try program.init(io, .{});
/// defer program.deinit();
/// try backend.zuiStart(gpa, &.{ .adopt = program.adopted() });
/// ```
pub const ProgramDevice = struct {
    io: std.Io = undefined,
    library: ?Library = null,
    get_instance_proc_addr: vk.GetInstanceProcAddr = undefined,
    instance_functions: vk.InstanceFunctions = undefined,
    functions: vk.DeviceFunctions = undefined,
    instance: ?vk.Instance = null,
    physical_device: ?vk.PhysicalDevice = null,
    device: ?vk.Device = null,
    graphics_family: u32 = 0,
    copying_family: u32 = 0,
    copying_queue: ?vk.Queue = null,
    extensions: [1][*:0]const u8 = .{"VK_KHR_swapchain"},
    extension_count: u32 = 0,
    features: vk.PhysicalDeviceFeatures2 = .{},
    timeline_features: vk.SingleFeature = .{ .sType = .physical_device_timeline_semaphore_features },
    vulkan13: vk.PhysicalDeviceVulkan13Features = .{},
    buffers: [2]vk.Buffer = @splat(.null_handle),
    memories: [2]vk.DeviceMemory = @splat(.null_handle),
    command_pool: vk.CommandPool = .null_handle,
    copies: ?vk.CommandBuffer = null,
    copied: vk.Semaphore = .null_handle,
    last_submitted: u64 = 0,

    pub const Options = struct {
        timeline_semaphore: bool = true,
        synchronization2: bool = true,
        dynamic_rendering: bool = true,
        swapchain: bool = true,
    };

    const copied_bytes = 32 << 20;
    const copies_per_submit = 32;
    const warm_up_submits = 8;
    const max_submits = 4096;

    /// `self` stays where it is, as its features are a chain of pointers
    /// into it. Without a loader or a Vulkan 1.3 device with a second
    /// queue to copy on, `error.SkipZigTest`.
    pub fn init(self: *ProgramDevice, io: std.Io, options: Options) !void {
        self.io = io;
        errdefer self.deinit();
        try self.makeInstance();
        try self.pickPhysicalDevice();
        try self.makeDevice(options);
        if (options.timeline_semaphore) try self.prepareCopies();
    }

    pub fn deinit(self: *ProgramDevice) void {
        if (self.device) |device| {
            waitUntilDone(self);
            const functions = &self.functions;
            functions.vkDestroySemaphore(device, self.copied, null);
            functions.vkDestroyCommandPool(device, self.command_pool, null);
            for (self.buffers) |buffer| functions.vkDestroyBuffer(device, buffer, null);
            for (self.memories) |memory| functions.vkFreeMemory(device, memory, null);
            functions.vkDestroyDevice(device, null);
        }
        if (self.instance) |instance| self.instance_functions.vkDestroyInstance(instance, null);
        if (Library != void) if (self.library) |*library| library.close();
        self.* = .{};
    }

    pub fn adopted(self: *const ProgramDevice) zui.AdoptedDevice {
        return .{ .vulkan = .{
            .get_instance_proc_addr = @intFromPtr(self.get_instance_proc_addr),
            .instance = @intFromPtr(self.instance.?),
            .physical_device = @intFromPtr(self.physical_device.?),
            .device = @intFromPtr(self.device.?),
            .api_version = required_version,
            .queue_family = self.graphics_family,
            .queue_index = 0,
            .extensions = self.extensions[0..self.extension_count],
            .features = @intFromPtr(&self.features),
        } };
    }

    /// As `adopted`, but its driver says no queue presents to any window.
    pub fn adoptedWithoutPresent(self: *const ProgramDevice) zui.AdoptedDevice {
        const Refusing = struct {
            var underlying: vk.GetInstanceProcAddr = undefined;

            fn getInstanceProcAddr(instance: ?vk.Instance, name: [*:0]const u8) callconv(vk.call_convention) ?*const anyopaque {
                if (std.mem.eql(u8, std.mem.span(name), "vkGetPhysicalDeviceSurfaceSupportKHR")) return @ptrCast(&surfaceSupport);
                return @ptrCast(underlying(instance, name));
            }

            fn surfaceSupport(_: vk.PhysicalDevice, _: u32, _: vk.SurfaceKHR, supported: *vk.Bool32) callconv(vk.call_convention) vk.Result {
                supported.* = 0;
                return .success;
            }
        };
        Refusing.underlying = self.get_instance_proc_addr;
        var given = self.adopted();
        given.vulkan.get_instance_proc_addr = @intFromPtr(&Refusing.getInstanceProcAddr);
        return given;
    }

    pub fn hasNvidiasDriver(self: *const ProgramDevice) bool {
        const getProperties: vk.GetPhysicalDeviceProperties2 = @ptrCast(self.get_instance_proc_addr(self.instance, "vkGetPhysicalDeviceProperties2") orelse return false);
        var driver: vk.PhysicalDeviceDriverProperties = .{};
        var properties: vk.PhysicalDeviceProperties2 = .{ .pNext = &driver };
        getProperties(self.physical_device.?, &properties);
        return driver.driverID == .nvidia_proprietary;
    }

    pub fn otherWork(self: *ProgramDevice) zui_gpu.OtherWork {
        return .{ .io = self.io, .context = self, .start = startCopying, .isRunning = isCopying, .waitUntilDone = waitUntilDone };
    }

    fn makeInstance(self: *ProgramDevice) !void {
        if (comptime vulkan.loader_library_name == null) return error.SkipZigTest;
        self.library = Library.openZ(vulkan.loader_library_name.?) catch return error.SkipZigTest;
        self.get_instance_proc_addr = self.library.?.lookup(vk.GetInstanceProcAddr, "vkGetInstanceProcAddr") orelse return error.SkipZigTest;
        var missing: []const u8 = "";
        const global = loadFunctions(vk.GlobalFunctions, ?vk.Instance, self.get_instance_proc_addr, null, &missing) orelse return error.SkipZigTest;
        const extensions: []const [*:0]const u8 = if (builtin.os.tag == .windows) &.{ "VK_KHR_surface", "VK_KHR_win32_surface" } else &.{ "VK_KHR_surface", "VK_KHR_wayland_surface", "VK_KHR_xlib_surface" };
        var instance: ?vk.Instance = null;
        if (!global.vkCreateInstance(&.{
            .pApplicationInfo = &.{ .apiVersion = required_version },
            .enabledExtensionCount = @intCast(extensions.len),
            .ppEnabledExtensionNames = extensions.ptr,
        }, null, &instance).succeeded()) return error.SkipZigTest;
        self.instance_functions = loadFunctions(vk.InstanceFunctions, ?vk.Instance, self.get_instance_proc_addr, instance, &missing) orelse return error.DriverIncomplete;
        self.instance = instance;
    }

    fn pickPhysicalDevice(self: *ProgramDevice) !void {
        const functions = &self.instance_functions;
        var devices: [16]vk.PhysicalDevice = undefined;
        var count: u32 = devices.len;
        if (!functions.vkEnumeratePhysicalDevices(self.instance.?, &count, &devices).succeeded()) return error.SkipZigTest;
        for (devices[0..count]) |device| {
            var properties: vk.PhysicalDeviceProperties = undefined;
            functions.vkGetPhysicalDeviceProperties(device, &properties);
            if (properties.apiVersion < required_version or !self.findFamilies(device)) continue;
            self.physical_device = device;
            if (properties.deviceType == .discrete_gpu) break;
        }
        const chosen = self.physical_device orelse {
            std.debug.print("skipped, as no Vulkan 1.3 device has a queue beside its graphics queue\n", .{});
            return error.SkipZigTest;
        };
        _ = self.findFamilies(chosen);
    }

    fn findFamilies(self: *ProgramDevice, device: vk.PhysicalDevice) bool {
        var families: [32]vk.QueueFamilyProperties = undefined;
        var count: u32 = families.len;
        self.instance_functions.vkGetPhysicalDeviceQueueFamilyProperties(device, &count, &families);
        const graphics = for (families[0..count], 0..) |family, index| {
            if (family.queueFlags & vk.queue_graphics_bit != 0) break index;
        } else return false;
        const copying = for (families[0..count], 0..) |family, index| {
            if (family.queueFlags & vk.queue_compute_bit != 0 and family.queueFlags & vk.queue_graphics_bit == 0) break index;
        } else if (families[graphics].queueCount > 1) graphics else return false;
        self.graphics_family = @intCast(graphics);
        self.copying_family = @intCast(copying);
        return true;
    }

    fn makeDevice(self: *ProgramDevice, options: Options) !void {
        self.vulkan13 = .{ .synchronization2 = @intFromBool(options.synchronization2), .dynamicRendering = @intFromBool(options.dynamic_rendering) };
        self.timeline_features.pNext = &self.vulkan13;
        self.timeline_features.enabled = @intFromBool(options.timeline_semaphore);
        self.features.pNext = &self.timeline_features;
        self.extension_count = @intFromBool(options.swapchain);
        const shares_family = self.graphics_family == self.copying_family;
        const priorities = [2]f32{ 1, 1 };
        const queues = [2]vk.DeviceQueueCreateInfo{
            .{ .queueFamilyIndex = self.graphics_family, .queueCount = if (shares_family) 2 else 1, .pQueuePriorities = &priorities },
            .{ .queueFamilyIndex = self.copying_family, .queueCount = 1, .pQueuePriorities = &priorities },
        };
        var device: ?vk.Device = null;
        try check(self.instance_functions.vkCreateDevice(self.physical_device.?, &.{
            .pNext = &self.features,
            .queueCreateInfoCount = if (shares_family) 1 else queues.len,
            .pQueueCreateInfos = &queues,
            .enabledExtensionCount = self.extension_count,
            .ppEnabledExtensionNames = &self.extensions,
        }, null, &device));
        var missing: []const u8 = "";
        self.functions = loadFunctions(vk.DeviceFunctions, vk.Device, self.instance_functions.vkGetDeviceProcAddr, device.?, &missing) orelse return error.DriverIncomplete;
        self.device = device;
        self.functions.vkGetDeviceQueue(device.?, self.copying_family, @intFromBool(shares_family), &self.copying_queue);
    }

    fn prepareCopies(self: *ProgramDevice) !void {
        const device = self.device.?;
        const functions = &self.functions;
        for (&self.buffers, &self.memories, [2]vk.Flags{ vk.buffer_usage.transfer_src, vk.buffer_usage.transfer_dst }) |*buffer, *memory, usage| {
            try check(functions.vkCreateBuffer(device, &.{ .size = copied_bytes, .usage = usage }, null, buffer));
            var requirements: vk.MemoryRequirements = undefined;
            functions.vkGetBufferMemoryRequirements(device, buffer.*, &requirements);
            try check(functions.vkAllocateMemory(device, &.{ .allocationSize = requirements.size, .memoryTypeIndex = try self.deviceLocalType(requirements.memoryTypeBits) }, null, memory));
            try check(functions.vkBindBufferMemory(device, buffer.*, memory.*, 0));
        }
        try check(functions.vkCreateSemaphore(device, &.{ .pNext = &vk.SemaphoreTypeCreateInfo{ .semaphoreType = .timeline } }, null, &self.copied));
        try check(functions.vkCreateCommandPool(device, &.{ .queueFamilyIndex = self.copying_family }, null, &self.command_pool));
        var command_buffers = [1]?vk.CommandBuffer{null};
        try check(functions.vkAllocateCommandBuffers(device, &.{ .commandPool = self.command_pool, .commandBufferCount = 1 }, &command_buffers));
        self.copies = command_buffers[0];
        try check(functions.vkBeginCommandBuffer(self.copies.?, &.{ .flags = vk.command_buffer_usage_simultaneous_use_bit }));
        const whole = [1]vk.BufferCopy{.{ .srcOffset = 0, .dstOffset = 0, .size = copied_bytes }};
        for (0..copies_per_submit) |_| functions.vkCmdCopyBuffer(self.copies.?, self.buffers[0], self.buffers[1], whole.len, &whole);
        try check(functions.vkEndCommandBuffer(self.copies.?));
    }

    fn deviceLocalType(self: *ProgramDevice, allowed: u32) !u32 {
        var properties: vk.PhysicalDeviceMemoryProperties = undefined;
        self.instance_functions.vkGetPhysicalDeviceMemoryProperties(self.physical_device.?, &properties);
        for (properties.memoryTypes[0..properties.memoryTypeCount], 0..) |memory_type, index| {
            if (allowed & (@as(u32, 1) << @intCast(index)) != 0 and memory_type.propertyFlags & vk.memory_property.device_local != 0) return @intCast(index);
        }
        return error.NoDeviceMemory;
    }

    fn submitCopies(self: *ProgramDevice, count: usize) !void {
        const command_buffers = [1]vk.CommandBufferSubmitInfo{.{ .commandBuffer = self.copies.? }};
        for (0..count) |_| {
            const signals = [1]vk.SemaphoreSubmitInfo{.{ .semaphore = self.copied, .value = self.last_submitted + 1, .stageMask = vk.pipeline_stage_2.all_commands }};
            const submits = [1]vk.SubmitInfo2{.{ .commandBufferInfoCount = 1, .pCommandBufferInfos = &command_buffers, .signalSemaphoreInfoCount = 1, .pSignalSemaphoreInfos = &signals }};
            try check(self.functions.vkQueueSubmit2(self.copying_queue.?, submits.len, &submits, .null_handle));
            self.last_submitted += 1;
        }
    }

    fn startCopying(context: *anyopaque) anyerror!void {
        const self: *ProgramDevice = @ptrCast(@alignCast(context));
        try self.submitCopies(warm_up_submits);
        waitUntilDone(self);
        const started = std.Io.Clock.awake.now(self.io);
        try self.submitCopies(warm_up_submits);
        waitUntilDone(self);
        const elapsed: u64 = @intCast(started.durationTo(std.Io.Clock.awake.now(self.io)).nanoseconds);
        try self.submitCopies(@min(max_submits, zui_gpu.OtherWork.duration_ns * warm_up_submits / @max(1, elapsed) + 1));
    }

    fn isCopying(context: *anyopaque) bool {
        const self: *ProgramDevice = @ptrCast(@alignCast(context));
        var completed: u64 = 0;
        return self.functions.vkGetSemaphoreCounterValue(self.device.?, self.copied, &completed).succeeded() and completed < self.last_submitted;
    }

    fn waitUntilDone(context: *anyopaque) void {
        const self: *ProgramDevice = @ptrCast(@alignCast(context));
        if (self.last_submitted == 0) return;
        const semaphores = [1]vk.Semaphore{self.copied};
        const values = [1]u64{self.last_submitted};
        _ = self.functions.vkWaitSemaphores(self.device.?, &.{ .semaphoreCount = 1, .pSemaphores = &semaphores, .pValues = &values }, longest_wait_nanoseconds);
    }
};

fn check(result: vk.Result) !void {
    if (!result.succeeded()) return error.VulkanRefused;
}
