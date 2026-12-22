/// A device the program made, for zui to draw on, its objects as integers:
/// pointers or handles. The device stays the program's, which keeps it
/// until the renderer has stopped.
///
/// ```zig
/// const device: zui.AdoptedDevice = .{ .direct3d12 = .{ .device = @intFromPtr(d3d12_device) } };
/// try renderer.init(.{ .gpa = gpa, .io = io, .surface = surface, .device = device }, &text);
/// ```
pub const AdoptedDevice = union(enum) {
    direct3d12: Direct3D12,
    vulkan: Vulkan,

    pub const Direct3D12 = struct {
        /// An `ID3D12Device`, on which zui makes a direct queue of its own.
        device: u64,
    };

    pub const Vulkan = struct {
        /// The program's `PFN_vkGetInstanceProcAddr`.
        get_instance_proc_addr: u64,
        instance: u64,
        physical_device: u64,
        device: u64,
        /// The version the instance and the device were made for.
        api_version: u32,
        /// A family with graphics and, for a window, present.
        queue_family: u32,
        /// The queue zui submits to; the program submits to it only under
        /// `queue_lock`.
        queue_index: u32,
        /// Needed only when the program submits to zui's queue too, as when
        /// its family has one.
        queue_lock: ?QueueLock = null,
        /// Those the device was made with.
        extensions: []const [*:0]const u8,
        /// The `VkPhysicalDeviceFeatures2` chain the device was made with.
        features: u64,
    };
};

/// Held around each submission to a queue two threads share:
///
/// ```zig
/// if (device.queue_lock) |queue_lock| queue_lock.lock(queue_lock.context);
/// defer if (device.queue_lock) |queue_lock| queue_lock.unlock(queue_lock.context);
/// ```
pub const QueueLock = struct {
    context: *anyopaque,
    lock: *const fn (context: *anyopaque) void,
    unlock: *const fn (context: *anyopaque) void,
};

/// The adapter a device runs on, as the graphics API names it: a LUID, its
/// eight bytes first and the rest zero, on Direct3D 12, and a `deviceUUID`
/// on Vulkan.
pub const AdapterId = struct {
    bytes: [16]u8,

    pub fn ofLuid(luid: [8]u8) AdapterId {
        return .{ .bytes = luid ++ @as([8]u8, @splat(0)) };
    }
};

/// How the system schedules zui's GPU work against the program's.
pub const QueuePriority = enum { normal, high };
