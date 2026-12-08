const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const gl = @import("gl.zig");
const egl = @import("egl.zig");

/// A content stream's producer that writes a picture into each texture with
/// OpenGL itself, on its own thread, as a program's own drawing would: what
/// the tests of streams produce with.
///
/// ```zig
/// var pictures: zui_gpu_gl.PictureProducer = try .init(gpa, renderer.nativeDevice().?, .{ 64, 64 });
/// defer pictures.deinit();
/// var frame = producer.acquire().?;
/// try pictures.draw(&frame.texture, picture, .{ 64, 64 });
/// producer.finish(frame, .{ 64, 64 });
/// ```
pub const PictureProducer = struct {
    device: Device,
    makeCurrent: MakeCurrent,
    functions: gl.Functions,

    const Device = @FieldType(zui_gpu.NativeDevice, "egl");
    const MakeCurrent = *const fn (display: ?*anyopaque, draw: ?*anyopaque, read: ?*anyopaque, context: ?*anyopaque) callconv(.c) c_uint;
    const BindApi = *const fn (api: c_uint) callconv(.c) c_uint;

    const Lookup = struct {
        getProcAddress: *const fn (name: [*:0]const u8) callconv(.c) ?*const anyopaque,

        pub fn find(lookup: *const Lookup, name: [:0]const u8) ?*const anyopaque {
            return lookup.getProcAddress(name);
        }
    };

    /// Makes the device's context current on the calling thread.
    pub fn init(_: std.mem.Allocator, native: zui_gpu.NativeDevice, _: [2]u32) !PictureProducer {
        const device = native.egl;
        const lookup: Lookup = .{ .getProcAddress = @ptrFromInt(@as(usize, @intCast(device.get_proc_address))) };
        const makeCurrent: MakeCurrent = @ptrCast(@alignCast(lookup.find("eglMakeCurrent") orelse return error.EglIncomplete));
        const bindApi: BindApi = @ptrCast(@alignCast(lookup.find("eglBindAPI") orelse return error.EglIncomplete));
        for ([_]c_uint{ egl.OPENGL_API, egl.OPENGL_ES_API }) |api| {
            _ = bindApi(api);
            if (makeCurrent(pointer(device.display), pointer(device.surface), pointer(device.surface), pointer(device.context)) != 0) break;
        } else return error.ContextNotCurrent;
        return switch (gl.Functions.load(&lookup)) {
            .loaded => |functions| .{ .device = device, .makeCurrent = makeCurrent, .functions = functions },
            .missing => error.DriverIncomplete,
        };
    }

    pub fn deinit(self: *PictureProducer) void {
        _ = self.makeCurrent(pointer(self.device.display), null, null, null);
        self.* = undefined;
    }

    pub fn draw(self: *PictureProducer, frame: *zui.NativeStreamTexture, picture: []const [4]u8, size: [2]u32) !void {
        const f = &self.functions;
        if (frame.fence != 0) f.glDeleteSync(@ptrFromInt(@as(usize, @intCast(frame.fence))));
        f.glBindTexture(gl.TEXTURE_2D, @intCast(frame.texture));
        f.glTexSubImage2D(gl.TEXTURE_2D, 0, 0, 0, @intCast(size[0]), @intCast(size[1]), gl.RGBA, gl.UNSIGNED_BYTE, picture.ptr);
        const drawn = f.glFenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0) orelse return error.NoSync;
        f.glFlush();
        frame.fence = @intFromPtr(drawn);
        if (f.glGetError() != gl.NO_ERROR) return error.DrawFailed;
    }

    fn pointer(object: u64) ?*anyopaque {
        return @ptrFromInt(@as(usize, @intCast(object)));
    }
};
