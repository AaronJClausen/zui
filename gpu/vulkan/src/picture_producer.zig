const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const vk = @import("vk.zig");
const loadFunctions = @import("vulkan.zig").loadFunctions;

const longest_wait_nanoseconds = 5 * std.time.ns_per_s;

/// A content stream's producer that copies a picture into each texture with
/// Vulkan itself, on its own thread, as a program's own drawing would: what
/// the tests of streams produce with. It waits for each picture before it
/// copies the next.
///
/// ```zig
/// var pictures: zui_gpu_vulkan.PictureProducer = try .init(gpa, renderer.nativeDevice().?, .{ 64, 64 });
/// defer pictures.deinit();
/// var frame = producer.acquire().?;
/// try pictures.draw(&frame.texture, picture, .{ 64, 64 });
/// producer.finish(frame, .{ 64, 64 });
/// ```
pub const PictureProducer = struct {
    device: vk.Device,
    queue: vk.Queue,
    queue_lock: ?zui_gpu.QueueLock,
    functions: vk.DeviceFunctions,
    command_pool: vk.CommandPool = .null_handle,
    command_buffer: ?vk.CommandBuffer = null,
    buffer: vk.Buffer = .null_handle,
    memory: vk.DeviceMemory = .null_handle,
    mapped: []u8 = &.{},
    last_signal: ?struct { semaphore: vk.Semaphore, value: u64 } = null,

    pub fn init(_: std.mem.Allocator, native: zui_gpu.NativeDevice, max_size: [2]u32) !PictureProducer {
        const given = native.vulkan;
        const getInstanceProcAddr: vk.GetInstanceProcAddr = @ptrFromInt(address(given.get_instance_proc_addr));
        const instance: vk.Instance = @ptrFromInt(address(given.instance));
        const physical_device: vk.PhysicalDevice = @ptrFromInt(address(given.physical_device));
        const device: vk.Device = @ptrFromInt(address(given.device));
        var missing: []const u8 = "";
        const instance_functions = loadFunctions(vk.InstanceFunctions, ?vk.Instance, getInstanceProcAddr, instance, &missing) orelse return error.DriverIncomplete;
        const functions = loadFunctions(vk.DeviceFunctions, vk.Device, instance_functions.vkGetDeviceProcAddr, device, &missing) orelse return error.DriverIncomplete;
        var self: PictureProducer = .{ .device = device, .queue = @ptrFromInt(address(given.queue)), .queue_lock = given.queue_lock, .functions = functions };
        errdefer self.deinit();

        try check(functions.vkCreateCommandPool(device, &.{ .flags = vk.command_pool_create_transient_bit, .queueFamilyIndex = given.queue_family }, null, &self.command_pool));
        var command_buffers: [1]?vk.CommandBuffer = .{null};
        try check(functions.vkAllocateCommandBuffers(device, &.{ .commandPool = self.command_pool, .commandBufferCount = 1 }, &command_buffers));
        self.command_buffer = command_buffers[0];
        const byte_count = @as(usize, max_size[0]) * max_size[1] * 4;
        try check(functions.vkCreateBuffer(device, &.{ .size = byte_count, .usage = vk.buffer_usage.transfer_src }, null, &self.buffer));
        var requirements: vk.MemoryRequirements = undefined;
        functions.vkGetBufferMemoryRequirements(device, self.buffer, &requirements);
        var properties: vk.PhysicalDeviceMemoryProperties = undefined;
        instance_functions.vkGetPhysicalDeviceMemoryProperties(physical_device, &properties);
        const wanted = vk.memory_property.host_visible | vk.memory_property.host_coherent;
        const type_index: u32 = for (properties.memoryTypes[0..properties.memoryTypeCount], 0..) |memory_type, index| {
            if (requirements.memoryTypeBits & (@as(u32, 1) << @intCast(index)) != 0 and memory_type.propertyFlags & wanted == wanted) break @intCast(index);
        } else return error.NoMappedMemory;
        try check(functions.vkAllocateMemory(device, &.{ .allocationSize = requirements.size, .memoryTypeIndex = type_index }, null, &self.memory));
        try check(functions.vkBindBufferMemory(device, self.buffer, self.memory, 0));
        var bytes: ?*anyopaque = null;
        try check(functions.vkMapMemory(device, self.memory, 0, byte_count, 0, &bytes));
        self.mapped = @as([*]u8, @ptrCast(bytes.?))[0..byte_count];
        return self;
    }

    pub fn deinit(self: *PictureProducer) void {
        self.waitForLastPicture() catch {};
        const functions = &self.functions;
        functions.vkDestroyBuffer(self.device, self.buffer, null);
        functions.vkFreeMemory(self.device, self.memory, null);
        functions.vkDestroyCommandPool(self.device, self.command_pool, null);
        self.* = undefined;
    }

    pub fn draw(self: *PictureProducer, frame: *zui.NativeStreamTexture, picture: []const [4]u8, size: [2]u32) !void {
        try self.waitForLastPicture();
        const functions = &self.functions;
        const bytes = std.mem.sliceAsBytes(picture[0 .. @as(usize, size[0]) * size[1]]);
        @memcpy(self.mapped[0..bytes.len], bytes);
        const image: vk.Image = @enumFromInt(frame.texture);
        const command_buffer = self.command_buffer.?;
        try check(functions.vkResetCommandPool(self.device, self.command_pool, 0));
        try check(functions.vkBeginCommandBuffer(command_buffer, &.{ .flags = vk.command_buffer_usage_one_time_submit_bit }));
        self.changeLayout(image, .shader_read_only_optimal, .transfer_dst_optimal);
        const copy = [1]vk.BufferImageCopy{.{ .bufferOffset = 0, .imageOffset = .{}, .imageExtent = .{ .width = size[0], .height = size[1] } }};
        functions.vkCmdCopyBufferToImage(command_buffer, self.buffer, image, .transfer_dst_optimal, copy.len, &copy);
        self.changeLayout(image, .transfer_dst_optimal, .shader_read_only_optimal);
        try check(functions.vkEndCommandBuffer(command_buffer));

        const command_buffers = [1]vk.CommandBufferSubmitInfo{.{ .commandBuffer = command_buffer }};
        const semaphore: vk.Semaphore = @enumFromInt(frame.fence);
        const signals = [1]vk.SemaphoreSubmitInfo{.{ .semaphore = semaphore, .value = frame.value, .stageMask = vk.pipeline_stage_2.all_commands }};
        const submits = [1]vk.SubmitInfo2{.{
            .waitSemaphoreInfoCount = 0,
            .pWaitSemaphoreInfos = &signals,
            .commandBufferInfoCount = command_buffers.len,
            .pCommandBufferInfos = &command_buffers,
            .signalSemaphoreInfoCount = signals.len,
            .pSignalSemaphoreInfos = &signals,
        }};
        if (self.queue_lock) |queue_lock| queue_lock.lock(queue_lock.context);
        const submitted = functions.vkQueueSubmit2(self.queue, submits.len, &submits, .null_handle);
        if (self.queue_lock) |queue_lock| queue_lock.unlock(queue_lock.context);
        try check(submitted);
        self.last_signal = .{ .semaphore = semaphore, .value = frame.value };
    }

    fn changeLayout(self: *PictureProducer, image: vk.Image, from: vk.ImageLayout, to: vk.ImageLayout) void {
        const barrier = [1]vk.ImageMemoryBarrier2{.{
            .srcStageMask = vk.pipeline_stage_2.all_commands,
            .srcAccessMask = vk.access_2.memory_write,
            .dstStageMask = vk.pipeline_stage_2.all_commands,
            .dstAccessMask = vk.access_2.memory_read | vk.access_2.memory_write,
            .oldLayout = from,
            .newLayout = to,
            .image = image,
        }};
        self.functions.vkCmdPipelineBarrier2(self.command_buffer.?, &.{ .imageMemoryBarrierCount = barrier.len, .pImageMemoryBarriers = &barrier });
    }

    fn waitForLastPicture(self: *PictureProducer) !void {
        const last = self.last_signal orelse return;
        const semaphores = [1]vk.Semaphore{last.semaphore};
        const values = [1]u64{last.value};
        const result = self.functions.vkWaitSemaphores(self.device, &.{ .semaphoreCount = 1, .pSemaphores = &semaphores, .pValues = &values }, longest_wait_nanoseconds);
        if (result == .timeout) return error.PictureNotFinished;
        try check(result);
    }

    fn check(result: vk.Result) !void {
        if (!result.succeeded()) return error.VulkanFailed;
    }

    fn address(object: u64) usize {
        return @intCast(object);
    }
};
