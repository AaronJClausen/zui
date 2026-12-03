const std = @import("std");
const builtin = @import("builtin");
const library = @import("library.zig");
const shared_memory = @import("shared_memory.zig");
const PixelLayout = @import("pixel_layout.zig").PixelLayout;
const PresentedPixels = @import("pixel_layout.zig").PresentedPixels;

pub const Connection = opaque {};
pub const Display = opaque {};
const Extension = opaque {};

pub const Cookie = extern struct { sequence: c_uint };

const ExtensionReply = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    length: u32,
    present: u8,
    major_opcode: u8,
    first_event: u8,
    first_error: u8,
};

/// libX11-xcb's, which gives the XCB connection under the host's Xlib
/// `Display`.
pub const XlibXcb = struct {
    XGetXCBConnection: *const fn (display: *Display) callconv(.c) ?*Connection,
};

/// libxcb's, each field the function of its name.
pub const Xcb = struct {
    xcb_generate_id: *const fn (connection: *Connection) callconv(.c) u32,
    xcb_create_gc: *const fn (connection: *Connection, gc: u32, drawable: u32, value_mask: u32, values: ?*const anyopaque) callconv(.c) Cookie,
    xcb_free_gc: *const fn (connection: *Connection, gc: u32) callconv(.c) Cookie,
    xcb_put_image_checked: *const fn (connection: *Connection, format: u8, drawable: u32, gc: u32, width: u16, height: u16, x: i16, y: i16, left_pad: u8, depth: u8, length: u32, data: [*]const u8) callconv(.c) Cookie,
    xcb_get_geometry: *const fn (connection: *Connection, drawable: u32) callconv(.c) Cookie,
    xcb_get_window_attributes: *const fn (connection: *Connection, window: u32) callconv(.c) Cookie,
    xcb_get_input_focus: *const fn (connection: *Connection) callconv(.c) Cookie,
    xcb_poll_for_reply: *const fn (connection: *Connection, request: c_uint, reply: *?*anyopaque, err: *?*anyopaque) callconv(.c) c_int,
    xcb_discard_reply: *const fn (connection: *Connection, request: c_uint) callconv(.c) void,
    xcb_flush: *const fn (connection: *Connection) callconv(.c) c_int,
    xcb_get_file_descriptor: *const fn (connection: *Connection) callconv(.c) c_int,
    xcb_get_setup: *const fn (connection: *Connection) callconv(.c) [*]const u8,
    xcb_connection_has_error: *const fn (connection: *Connection) callconv(.c) c_int,
    xcb_prefetch_extension_data: *const fn (connection: *Connection, extension: *Extension) callconv(.c) void,
    xcb_get_extension_data: *const fn (connection: *Connection, extension: *Extension) callconv(.c) ?*const ExtensionReply,
};

/// libxcb-shm's, MIT-SHM's requests.
pub const XcbShm = struct {
    xcb_shm_id: *Extension,
    xcb_shm_query_version: *const fn (connection: *Connection) callconv(.c) Cookie,
    xcb_shm_attach_fd_checked: *const fn (connection: *Connection, segment: u32, descriptor: i32, read_only: u8) callconv(.c) Cookie,
    xcb_shm_detach: *const fn (connection: *Connection, segment: u32) callconv(.c) Cookie,
    xcb_shm_put_image_checked: *const fn (connection: *Connection, drawable: u32, gc: u32, total_width: u16, total_height: u16, source_x: u16, source_y: u16, source_width: u16, source_height: u16, x: i16, y: i16, depth: u8, format: u8, send_event: u8, segment: u32, offset: u32) callconv(.c) Cookie,
};

pub const XlibXcbLibrary = library.SharedLibrary(XlibXcb);
pub const XcbLibrary = library.SharedLibrary(Xcb);
pub const XcbShmLibrary = library.SharedLibrary(XcbShm);
pub const xlib_xcb_library_name = "libX11-xcb.so.1";
pub const xcb_library_name = "libxcb.so.1";
pub const xcb_shm_library_name = "libxcb-shm.so.0";

/// How long the X server has to answer a request before it is given up on.
pub const answer_timeout_milliseconds = 5000;
/// How long a frame waits for the X server to have read the last one before
/// it is skipped.
pub const read_timeout_milliseconds = 100;

const z_pixmap = 2;
const native_endian = builtin.cpu.arch.endian();
const put_image_header_bytes = 24;

/// The libraries an X11 window is presented through: the XCB connection
/// under the host's `Display`, and MIT-SHM's when it loads.
pub const Libraries = struct {
    xlib_xcb: *const XlibXcb,
    xcb: *const Xcb,
    shm: ?*const XcbShm,
};

/// What the renderer keeps for an X11 window: a GC, the window's depth and
/// pixel layout, and memory of the largest size it draws, mapped at attach
/// and attached to the X server as an MIT-SHM segment where it takes one.
/// Every frame is put in one request after the last was read, which a
/// reply to the request after it says, so the memory is never written while
/// the server may still read it, and no wait on the server is unbounded.
pub const Window = struct {
    xcb: *const Xcb,
    shm: ?*const XcbShm,
    connection: *Connection,
    window: u32,
    gc: u32,
    depth: u8,
    layout: PixelLayout,
    largest_size: [2]u16,
    max_request_bytes: usize,
    memory: shared_memory.SharedMemory,
    shm_segment: ?u32,
    pending: ?Pending = null,
    last_size: ?[2]u32 = null,

    /// The last frame's put, checked, and a request after it whose reply
    /// says the server has read it.
    const Pending = struct { put: c_uint, read: c_uint };

    /// Asks the server for the window's depth and visual and whether it
    /// takes MIT-SHM's segments by descriptor, waiting at most
    /// `answer_timeout_milliseconds`. `use_shared_memory` false puts every
    /// frame in `PutImage` requests.
    pub fn init(libraries: Libraries, display: *anyopaque, window: u64, largest_size: [2]u32, use_shared_memory: bool) !Window {
        const xcb = libraries.xcb;
        const connection = libraries.xlib_xcb.XGetXCBConnection(@ptrCast(display)) orelse return error.SurfaceLost;
        if (xcb.xcb_connection_has_error(connection) != 0) return error.SurfaceLost;
        const window_id: u32 = std.math.cast(u32, window) orelse return error.SurfaceLost;
        const shm = if (use_shared_memory) libraries.shm else null;
        if (shm) |extension| xcb.xcb_prefetch_extension_data(connection, extension.xcb_shm_id);
        const geometry = xcb.xcb_get_geometry(connection, window_id);
        const attributes = xcb.xcb_get_window_attributes(connection, window_id);
        const geometry_reply = waitForReply(xcb, connection, geometry.sequence, answer_timeout_milliseconds) catch |err| {
            xcb.xcb_discard_reply(connection, attributes.sequence);
            return if (err == error.RequestRefused) error.SurfaceLost else err;
        };
        defer std.c.free(geometry_reply);
        const attributes_reply = waitForReply(xcb, connection, attributes.sequence, answer_timeout_milliseconds) catch |err| return if (err == error.RequestRefused) error.SurfaceLost else err;
        defer std.c.free(attributes_reply);
        const depth = @as([*]const u8, @ptrCast(geometry_reply))[1];
        const visual = std.mem.readInt(u32, @as([*]const u8, @ptrCast(attributes_reply))[8..12], native_endian);
        const server = ServerFormats.of(xcb.xcb_get_setup(connection));
        const layout = server.layoutOf(depth, visual) orelse return error.UnsupportedVisual;
        const largest: [2]u16 = .{ @intCast(@min(largest_size[0], std.math.maxInt(u16))), @intCast(@min(largest_size[1], std.math.maxInt(u16))) };
        var memory: shared_memory.SharedMemory = try .map("zui-cpu-renderer", @as(usize, largest[0]) * largest[1] * 4);
        errdefer memory.unmap();
        const shm_segment = if (shm) |extension| attachSegment(xcb, extension, connection, &memory) else null;
        const gc = xcb.xcb_generate_id(connection);
        _ = xcb.xcb_create_gc(connection, gc, window_id, 0, null);
        _ = xcb.xcb_flush(connection);
        return .{ .xcb = xcb, .shm = if (shm_segment != null) shm else null, .connection = connection, .window = window_id, .gc = gc, .depth = depth, .layout = layout, .largest_size = largest, .max_request_bytes = server.max_request_bytes, .memory = memory, .shm_segment = shm_segment };
    }

    /// The segment's id, or null where the server has no MIT-SHM, one
    /// older than 1.2, which takes no descriptor, or refuses the memory.
    fn attachSegment(xcb: *const Xcb, shm: *const XcbShm, connection: *Connection, memory: *shared_memory.SharedMemory) ?u32 {
        const read = xcb.xcb_get_input_focus(connection);
        const read_reply = waitForReply(xcb, connection, read.sequence, answer_timeout_milliseconds) catch return null;
        std.c.free(read_reply);
        const extension = xcb.xcb_get_extension_data(connection, shm.xcb_shm_id) orelse return null;
        if (extension.present == 0) return null;
        const version = shm.xcb_shm_query_version(connection);
        const version_reply = waitForReply(xcb, connection, version.sequence, answer_timeout_milliseconds) catch return null;
        defer std.c.free(version_reply);
        const version_bytes = @as([*]const u8, @ptrCast(version_reply));
        const major = std.mem.readInt(u16, version_bytes[8..10], native_endian);
        const minor = std.mem.readInt(u16, version_bytes[10..12], native_endian);
        if (major < 1 or (major == 1 and minor < 2)) return null;
        const segment = xcb.xcb_generate_id(connection);
        const attached = shm.xcb_shm_attach_fd_checked(connection, segment, memory.handOverDescriptor(), 0);
        const after = xcb.xcb_get_input_focus(connection);
        const after_reply = waitForReply(xcb, connection, after.sequence, answer_timeout_milliseconds) catch {
            xcb.xcb_discard_reply(connection, attached.sequence);
            return null;
        };
        std.c.free(after_reply);
        var reply: ?*anyopaque = null;
        var refused: ?*anyopaque = null;
        _ = xcb.xcb_poll_for_reply(connection, attached.sequence, &reply, &refused);
        if (refused) |err| {
            std.c.free(err);
            return null;
        }
        return segment;
    }

    pub fn deinit(window: *Window) void {
        const xcb = window.xcb;
        if (window.pending) |pending| {
            xcb.xcb_discard_reply(window.connection, pending.put);
            xcb.xcb_discard_reply(window.connection, pending.read);
        }
        _ = xcb.xcb_free_gc(window.connection, window.gc);
        if (window.shm_segment) |segment| _ = window.shm.?.xcb_shm_detach(window.connection, segment);
        _ = xcb.xcb_flush(window.connection);
        window.memory.unmap();
    }

    /// Writes `texels`, `size` of them, into the window from its top-left
    /// once the server has read the last frame. When it has not after
    /// `read_timeout_milliseconds`, the frame is not presented:
    /// `error.PreviousFrameUnread`. A window the server no longer has is
    /// `error.SurfaceLost` at the frame after.
    pub fn present(window: *Window, texels: []const [4]u8, size: [2]u32) error{ SurfaceLost, PreviousFrameUnread, PresentFailed }!void {
        const xcb = window.xcb;
        if (xcb.xcb_connection_has_error(window.connection) != 0) return error.SurfaceLost;
        try window.awaitLastFrameRead();
        const width: u16 = @intCast(size[0]);
        const height: u16 = @intCast(size[1]);
        std.debug.assert(width <= window.largest_size[0] and height <= window.largest_size[1]);
        const stride = window.strideFor(size);
        window.layout.encodeRows(texels, size, window.memory.bytes, stride);
        const put = if (window.shm_segment) |segment|
            window.shm.?.xcb_shm_put_image_checked(window.connection, window.window, window.gc, window.largest_size[0], window.largest_size[1], 0, 0, width, height, 0, 0, window.depth, z_pixmap, 0, segment, 0)
        else
            try window.putInBands(size, stride);
        const read = xcb.xcb_get_input_focus(window.connection);
        window.pending = .{ .put = put.sequence, .read = read.sequence };
        window.last_size = size;
        _ = xcb.xcb_flush(window.connection);
    }

    fn strideFor(window: *const Window, size: [2]u32) usize {
        return if (window.shm_segment != null) @as(usize, window.largest_size[0]) * 4 else @as(usize, size[0]) * 4;
    }

    /// `PutImage` requests of as many rows as fit one, the last checked.
    fn putInBands(window: *Window, size: [2]u32, stride: usize) error{PresentFailed}!Cookie {
        const xcb = window.xcb;
        const rows_per_band: u32 = @intCast((window.max_request_bytes - put_image_header_bytes) / stride);
        if (rows_per_band == 0) return error.PresentFailed;
        var row: u32 = 0;
        while (true) {
            const band_rows = @min(rows_per_band, size[1] - row);
            const bytes = window.memory.bytes[row * stride ..][0 .. band_rows * stride];
            const cookie = xcb.xcb_put_image_checked(window.connection, z_pixmap, window.window, window.gc, @intCast(size[0]), @intCast(band_rows), 0, @intCast(row), 0, window.depth, @intCast(bytes.len), bytes.ptr);
            row += band_rows;
            if (row == size[1]) return cookie;
            xcb.xcb_discard_reply(window.connection, cookie.sequence);
        }
    }

    fn awaitLastFrameRead(window: *Window) error{ SurfaceLost, PreviousFrameUnread }!void {
        const pending = window.pending orelse return;
        const read_reply = waitForReply(window.xcb, window.connection, pending.read, read_timeout_milliseconds) catch |err| return switch (err) {
            error.ServerDidNotAnswer => error.PreviousFrameUnread,
            error.ConnectionLost, error.RequestRefused => error.SurfaceLost,
        };
        std.c.free(read_reply);
        window.pending = null;
        var reply: ?*anyopaque = null;
        var refused: ?*anyopaque = null;
        _ = window.xcb.xcb_poll_for_reply(window.connection, pending.put, &reply, &refused);
        if (refused) |err| {
            std.c.free(err);
            return error.SurfaceLost;
        }
    }

    /// The pixels last put into the window.
    pub fn presented(window: *const Window) ?PresentedPixels {
        const size = window.last_size orelse return null;
        const stride = window.strideFor(size);
        return .{ .bytes = window.memory.bytes[0 .. stride * (size[1] - 1) + @as(usize, size[0]) * 4], .size = size, .stride = stride, .layout = window.layout, .through = if (window.shm_segment != null) .x11_shared_memory else .x11_put_image };
    }
};

/// The reply to `request`, which the caller frees, waiting at most
/// `milliseconds` for it.
fn waitForReply(xcb: *const Xcb, connection: *Connection, request: c_uint, milliseconds: u32) error{ ServerDidNotAnswer, ConnectionLost, RequestRefused }!*anyopaque {
    const deadline: shared_memory.Deadline = .after(milliseconds);
    while (true) {
        var reply: ?*anyopaque = null;
        var refused: ?*anyopaque = null;
        if (xcb.xcb_poll_for_reply(connection, request, &reply, &refused) != 0) {
            if (refused) |err| {
                std.c.free(err);
                return error.RequestRefused;
            }
            return reply orelse error.RequestRefused;
        }
        if (xcb.xcb_connection_has_error(connection) != 0) return error.ConnectionLost;
        if (deadline.passed()) {
            xcb.xcb_discard_reply(connection, request);
            return error.ServerDidNotAnswer;
        }
        _ = xcb.xcb_flush(connection);
        _ = shared_memory.waitReadable(xcb.xcb_get_file_descriptor(connection), deadline.remainingMilliseconds(10));
    }
}

/// What the X server's connection setup says of the images it takes: the
/// bits each pixel of a depth holds, each visual's channel masks, its byte
/// order and its largest request.
pub const ServerFormats = struct {
    setup: []const u8,
    max_request_bytes: usize,
    endian: std.builtin.Endian,

    const fixed_bytes = 40;
    const pixmap_format_bytes = 8;
    const screen_bytes = 40;
    const depth_bytes = 8;
    const visual_bytes = 24;

    pub fn of(setup: [*]const u8) ServerFormats {
        const length = 8 + @as(usize, std.mem.readInt(u16, setup[6..8], native_endian)) * 4;
        return parse(setup[0..length]);
    }

    pub fn parse(setup: []const u8) ServerFormats {
        if (setup.len < fixed_bytes) return .{ .setup = &.{}, .max_request_bytes = 0, .endian = native_endian };
        return .{
            .setup = setup,
            .max_request_bytes = @as(usize, std.mem.readInt(u16, setup[26..28], native_endian)) * 4,
            .endian = if (setup[30] == 0) .little else .big,
        };
    }

    /// How a window of `depth` and `visual` holds its pixels, or null
    /// unless each takes 32 bits and its channels are a byte each.
    pub fn layoutOf(server: ServerFormats, depth: u8, visual: u32) ?PixelLayout {
        const setup = server.setup;
        if (setup.len < fixed_bytes) return null;
        const vendor_length = std.mem.readInt(u16, setup[24..26], native_endian);
        const screen_count = setup[28];
        const pixmap_format_count = setup[29];
        var offset: usize = fixed_bytes + std.mem.alignForward(usize, vendor_length, 4);
        var bits_per_pixel: ?u8 = null;
        for (0..pixmap_format_count) |_| {
            if (offset + pixmap_format_bytes > setup.len) return null;
            if (setup[offset] == depth) bits_per_pixel = setup[offset + 1];
            offset += pixmap_format_bytes;
        }
        if (bits_per_pixel != 32) return null;
        for (0..screen_count) |_| {
            if (offset + screen_bytes > setup.len) return null;
            const depth_count = setup[offset + 39];
            offset += screen_bytes;
            for (0..depth_count) |_| {
                if (offset + depth_bytes > setup.len) return null;
                const visual_count = std.mem.readInt(u16, setup[offset + 2 ..][0..2], native_endian);
                offset += depth_bytes;
                for (0..visual_count) |_| {
                    if (offset + visual_bytes > setup.len) return null;
                    const visual_type = setup[offset..][0..visual_bytes];
                    if (std.mem.readInt(u32, visual_type[0..4], native_endian) == visual) {
                        const red = std.mem.readInt(u32, visual_type[8..12], native_endian);
                        const green = std.mem.readInt(u32, visual_type[12..16], native_endian);
                        const blue = std.mem.readInt(u32, visual_type[16..20], native_endian);
                        return PixelLayout.ofMasks(red, green, blue, server.endian);
                    }
                    offset += visual_bytes;
                }
            }
        }
        return null;
    }
};
