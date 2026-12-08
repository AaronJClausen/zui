const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const d3d12 = @import("d3d12.zig");

const resource_state = d3d12.resource_state;
const row_pitch_alignment = 256;
const longest_wait_milliseconds = 5000;

/// A content stream's producer that copies a picture into each texture with
/// Direct3D 12 itself, on its own thread, as a program's own drawing would:
/// what the tests of streams produce with. It waits for each picture before
/// it copies the next.
///
/// ```zig
/// var pictures: zui_gpu_direct3d.PictureProducer = try .init(gpa, renderer.nativeDevice().?, .{ 64, 64 });
/// defer pictures.deinit();
/// var frame = producer.acquire().?;
/// try pictures.draw(&frame.texture, picture, .{ 64, 64 });
/// producer.finish(frame, .{ 64, 64 });
/// ```
pub const PictureProducer = struct {
    queue: *d3d12.CommandQueue,
    allocator: ?*d3d12.CommandAllocator = null,
    list: ?*d3d12.GraphicsCommandList = null,
    upload: ?*d3d12.Resource = null,
    mapped: ?[*]u8 = null,
    event: ?d3d12.Event = null,
    last_signal: ?struct { fence: *d3d12.Fence, value: u64 } = null,

    pub fn init(_: std.mem.Allocator, native: zui_gpu.NativeDevice, max_size: [2]u32) !PictureProducer {
        const given = native.direct3d12;
        const device: *d3d12.Device = @ptrFromInt(address(given.device));
        var self: PictureProducer = .{ .queue = @ptrFromInt(address(given.queue)) };
        errdefer self.deinit();
        try check(device.createCommandAllocator(&self.allocator));
        try check(device.createCommandList(self.allocator.?, &self.list));
        try check(self.list.?.close());
        try check(device.createCommittedResource(.upload, .buffer(@as(u64, rowPitch(max_size[0])) * max_size[1]), resource_state.generic_read, &self.upload));
        try check(self.upload.?.map(.{ .Begin = 0, .End = 0 }, &self.mapped));
        self.event = d3d12.Event.create() orelse return error.NoEvent;
        return self;
    }

    pub fn deinit(self: *PictureProducer) void {
        self.waitForLastPicture() catch {};
        if (self.event) |event| event.destroy();
        if (self.upload) |upload| d3d12.release(upload);
        if (self.list) |list| d3d12.release(list);
        if (self.allocator) |allocator| d3d12.release(allocator);
        self.* = undefined;
    }

    pub fn draw(self: *PictureProducer, frame: *zui.NativeStreamTexture, picture: []const [4]u8, size: [2]u32) !void {
        try self.waitForLastPicture();
        const row_pitch = rowPitch(size[0]);
        for (0..size[1]) |row| @memcpy(self.mapped.?[row * row_pitch ..][0 .. size[0] * 4], std.mem.sliceAsBytes(picture[row * size[0] ..][0..size[0]]));
        const texture: *d3d12.Resource = @ptrFromInt(address(frame.texture));
        const list = self.list.?;
        try check(self.allocator.?.reset());
        try check(list.reset(self.allocator.?));
        list.resourceBarrier(&.{.transition(texture, resource_state.common, resource_state.copy_dest)});
        const footprint: d3d12.PlacedSubresourceFootprint = .{ .Offset = 0, .Footprint = .{ .Format = .r8g8b8a8_unorm, .Width = size[0], .Height = size[1], .RowPitch = row_pitch } };
        list.copyTextureRegion(.subresource(texture), 0, 0, .placed(self.upload.?, footprint), null);
        list.resourceBarrier(&.{.transition(texture, resource_state.copy_dest, resource_state.common)});
        try check(list.close());
        self.queue.execute(list);
        const fence: *d3d12.Fence = @ptrFromInt(address(frame.fence));
        try check(self.queue.signal(fence, frame.value));
        self.last_signal = .{ .fence = fence, .value = frame.value };
    }

    fn waitForLastPicture(self: *PictureProducer) !void {
        const last = self.last_signal orelse return;
        if (last.fence.completedValue() >= last.value) return;
        try check(last.fence.setEventOnCompletion(last.value, self.event.?.handle));
        if (!self.event.?.wait(longest_wait_milliseconds)) return error.PictureNotFinished;
    }

    fn rowPitch(width: u32) u32 {
        return std.mem.alignForward(u32, width * 4, row_pitch_alignment);
    }

    fn check(result: d3d12.HRESULT) !void {
        if (!d3d12.succeeded(result)) return error.Direct3DFailed;
    }

    fn address(object: u64) usize {
        return @intCast(object);
    }
};
