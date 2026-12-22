const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const d3d12 = @import("d3d12.zig");
const forced_adapter_variable = @import("direct3d12.zig").forced_adapter_variable;

const resource_state = d3d12.resource_state;
const longest_wait_milliseconds = 10_000;

/// An `ID3D12Device` made as a program would make its own, with a compute
/// queue that copies buffers for about a second, for the tests of
/// adoption.
///
/// ```zig
/// var program: zui_gpu_direct3d.ProgramDevice = .{};
/// try program.init(io, .{ .debug_layer = true });
/// defer program.deinit();
/// try backend.zuiStart(gpa, &.{ .adopt = program.adopted() });
/// ```
pub const ProgramDevice = struct {
    io: std.Io = undefined,
    library: ?d3d12.Library = null,
    device: ?*d3d12.Device = null,
    queue: ?*d3d12.CommandQueue = null,
    allocator: ?*d3d12.CommandAllocator = null,
    lists: [max_submits]?*d3d12.GraphicsCommandList = @splat(null),
    list_count: usize = 0,
    buffers: [2]?*d3d12.Resource = @splat(null),
    fence: ?*d3d12.Fence = null,
    event: ?d3d12.Event = null,
    last_submitted: u64 = 0,
    is_software: bool = false,

    pub const Options = struct { debug_layer: bool = false };

    const copied_bytes = 32 << 20;
    const copies_per_submit = 32;
    const warm_up_submits = 8;
    const max_submits = 1024;

    /// On the first hardware adapter, or on WARP where there is none or
    /// `forced_adapter_variable` asks for it, which sets `is_software`.
    pub fn init(self: *ProgramDevice, io: std.Io, options: Options) !void {
        if (!d3d12.is_windows) return error.SkipZigTest;
        self.io = io;
        errdefer self.deinit();
        var missing: d3d12.Library.Missing = undefined;
        self.library = d3d12.Library.load(&missing) orelse return error.SkipZigTest;
        if (options.debug_layer) self.enableDebugLayer();
        try self.makeDevice();
        const device = self.device.?;
        try check(device.createCommandQueue(.{ .Type = .compute }, &self.queue));
        try check(device.createCommandAllocator(.compute, &self.allocator));
        try check(device.createFence(&self.fence));
        self.event = d3d12.Event.create() orelse return error.NoEvent;
        for (&self.buffers) |*buffer| try check(device.createCommittedResource(.default, .buffer(copied_bytes), resource_state.common, buffer));
    }

    pub fn deinit(self: *ProgramDevice) void {
        if (self.fence != null) waitUntilDone(self);
        for (self.lists[0..self.list_count]) |list| d3d12.release(list.?);
        for (self.buffers) |held| if (held) |buffer| d3d12.release(buffer);
        if (self.event) |event| event.destroy();
        if (self.fence) |fence| d3d12.release(fence);
        if (self.allocator) |allocator| d3d12.release(allocator);
        if (self.queue) |queue| d3d12.release(queue);
        if (self.device) |device| d3d12.release(device);
        if (self.library) |*library| library.unload();
        self.* = .{};
    }

    pub fn adopted(self: *const ProgramDevice) zui.AdoptedDevice {
        return .{ .direct3d12 = .{ .device = @intFromPtr(self.device.?) } };
    }

    pub fn otherWork(self: *ProgramDevice) zui_gpu.OtherWork {
        return .{ .io = self.io, .context = self, .start = startCopying, .isRunning = isCopying, .waitUntilDone = waitUntilDone };
    }

    fn enableDebugLayer(self: *ProgramDevice) void {
        var debug: ?*d3d12.Debug = null;
        if (!d3d12.succeeded(self.library.?.getDebugInterface(&d3d12.Debug.iid, @ptrCast(&debug)))) return;
        defer d3d12.release(debug.?);
        debug.?.enableDebugLayer();
    }

    fn makeDevice(self: *ProgramDevice) !void {
        const library = &self.library.?;
        var made: ?*d3d12.Factory6 = null;
        try check(library.createFactory2(0, &d3d12.Factory6.iid, @ptrCast(&made)));
        const factory = made.?;
        defer d3d12.release(factory);
        if (!d3d12.environmentIs(forced_adapter_variable, "warp")) {
            var index: u32 = 0;
            while (true) : (index += 1) {
                var adapter: ?*d3d12.Adapter1 = null;
                if (!d3d12.succeeded(factory.enumAdapterByGpuPreference(index, .high_performance, &adapter))) break;
                defer d3d12.release(adapter.?);
                const description = adapter.?.description() orelse continue;
                if (description.isSoftware()) continue;
                if (self.makeDeviceOn(adapter.?)) return;
            }
        }
        var warp: ?*d3d12.Adapter1 = null;
        if (d3d12.succeeded(factory.enumWarpAdapter(&warp))) {
            defer d3d12.release(warp.?);
            self.is_software = true;
            if (self.makeDeviceOn(warp.?)) return;
        }
        std.debug.print("skipped, as no adapter, WARP among them, makes a Direct3D 12 device\n", .{});
        return error.SkipZigTest;
    }

    fn makeDeviceOn(self: *ProgramDevice, adapter: *d3d12.Adapter1) bool {
        return d3d12.succeeded(self.library.?.createDevice(adapter, d3d12.feature_level_11_0, &d3d12.Device.iid, @ptrCast(&self.device)));
    }

    /// A list may not be submitted again while it runs, so each submit has
    /// its own.
    fn submitCopies(self: *ProgramDevice, count: usize) !void {
        const device = self.device.?;
        for (self.lists[0..self.list_count]) |list| d3d12.release(list.?);
        self.list_count = 0;
        try check(self.allocator.?.reset());
        for (self.lists[0..count]) |*held| {
            try check(device.createCommandList(.compute, self.allocator.?, held));
            self.list_count += 1;
            for (0..copies_per_submit) |_| held.*.?.copyBufferRegion(self.buffers[1].?, 0, self.buffers[0].?, 0, copied_bytes);
            try check(held.*.?.close());
        }
        for (self.lists[0..count]) |list| self.queue.?.execute(list.?);
        try check(self.queue.?.signal(self.fence.?, self.last_submitted + 1));
        self.last_submitted += 1;
    }

    fn startCopying(context: *anyopaque) anyerror!void {
        const self: *ProgramDevice = @ptrCast(@alignCast(context));
        waitUntilDone(self);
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
        return self.fence.?.completedValue() < self.last_submitted;
    }

    fn waitUntilDone(context: *anyopaque) void {
        const self: *ProgramDevice = @ptrCast(@alignCast(context));
        const fence = self.fence.?;
        if (fence.completedValue() >= self.last_submitted) return;
        if (d3d12.succeeded(fence.setEventOnCompletion(self.last_submitted, self.event.?.handle))) _ = self.event.?.wait(longest_wait_milliseconds);
    }
};

fn check(result: d3d12.HRESULT) !void {
    if (!d3d12.succeeded(result)) return error.Direct3D12Refused;
}
