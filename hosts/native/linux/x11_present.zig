const std = @import("std");
const x11 = @import("x11.zig");

pub const Present = struct {
    library: std.DynLib,
    major_opcode: u8,
    notify_lead: u64,
    select_input: *const SelectInput,
    notify_msc: *const NotifyMsc,

    const Extension = opaque {};
    const QueryVersionCookie = extern struct { sequence: c_uint };
    const QueryVersionReply = extern struct {
        response_type: u8,
        pad0: u8,
        sequence: u16,
        length: u32,
        major_version: u32,
        minor_version: u32,
    };
    const QueryVersion = fn (connection: *x11.Connection, major_version: u32, minor_version: u32) callconv(.c) QueryVersionCookie;
    const QueryVersionReplyOf = fn (connection: *x11.Connection, cookie: QueryVersionCookie, err: ?*?*x11.GenericError) callconv(.c) ?*QueryVersionReply;
    const SelectInput = fn (connection: *x11.Connection, event_id: u32, window: x11.Window, event_mask: u32) callconv(.c) x11.VoidCookie;
    const NotifyMsc = fn (connection: *x11.Connection, window: x11.Window, serial: u32, target_msc: u64, divisor: u64, remainder: u64) callconv(.c) x11.VoidCookie;

    pub const library_name = "libxcb-present.so.0";
    const complete_notify_mask = 2;
    const complete_notify = 1;
    const complete_kind_notify_msc = 1;

    pub fn open(connection: *x11.Connection) ?Present {
        var library = std.DynLib.openZ(library_name) catch return null;
        return bind(&library, connection) catch {
            library.close();
            return null;
        };
    }

    fn bind(library: *std.DynLib, connection: *x11.Connection) error{Unavailable}!Present {
        const extension = library.lookup(*Extension, "xcb_present_id") orelse return error.Unavailable;
        const query_version = library.lookup(*const QueryVersion, "xcb_present_query_version") orelse return error.Unavailable;
        const query_version_reply = library.lookup(*const QueryVersionReplyOf, "xcb_present_query_version_reply") orelse return error.Unavailable;
        const select_input = library.lookup(*const SelectInput, "xcb_present_select_input") orelse return error.Unavailable;
        const notify_msc = library.lookup(*const NotifyMsc, "xcb_present_notify_msc") orelse return error.Unavailable;
        const offered = x11.xcb_get_extension_data(connection, extension) orelse return error.Unavailable;
        if (offered.present == 0) return error.Unavailable;
        const reply = query_version_reply(connection, query_version(connection, 1, 0), null) orelse return error.Unavailable;
        x11.free(reply);
        return .{
            .library = library.*,
            .major_opcode = offered.major_opcode,
            // Xwayland completes a `NotifyMSC` one blank before its target.
            .notify_lead = if (x11.offersExtension(connection, "XWAYLAND")) 2 else 1,
            .select_input = select_input,
            .notify_msc = notify_msc,
        };
    }

    pub fn close(self: *Present) void {
        self.library.close();
    }

    pub fn selectCompletions(self: *const Present, connection: *x11.Connection, event_id: u32, window: x11.Window) void {
        _ = self.select_input(connection, event_id, window, complete_notify_mask);
    }

    /// A past target is reported at once, with the current blank's count and time.
    pub fn notifyNextBlank(self: *const Present, connection: *x11.Connection, window: x11.Window, serial: u32, last_reported_msc: ?u64) void {
        const target_msc = if (last_reported_msc) |msc| msc + self.notify_lead else 0;
        _ = self.notify_msc(connection, window, serial, target_msc, 0, 0);
    }

    pub const Completion = struct {
        event_id: u32,
        window: x11.Window,
        serial: u32,
        /// Microseconds on `CLOCK_MONOTONIC`, or 0 when unknown.
        ust: u64,
        msc: u64,
    };

    pub fn completionOf(self: *const Present, event: *const x11.GenericEvent) ?Completion {
        if (event.code() != x11.ge_generic) return null;
        // xcb inserts `full_sequence` after byte 32, so the event is 44 bytes.
        const bytes: *const [44]u8 = @ptrCast(event);
        if (bytes[1] != self.major_opcode) return null;
        if (std.mem.readInt(u16, bytes[8..10], .little) != complete_notify) return null;
        if (bytes[10] != complete_kind_notify_msc) return null;
        return .{
            .event_id = std.mem.readInt(u32, bytes[12..16], .little),
            .window = std.mem.readInt(u32, bytes[16..20], .little),
            .serial = std.mem.readInt(u32, bytes[20..24], .little),
            .ust = std.mem.readInt(u64, bytes[24..32], .little),
            .msc = std.mem.readInt(u64, bytes[36..44], .little),
        };
    }
};
