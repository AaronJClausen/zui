const std = @import("std");
const zui = @import("zui");
const x11 = @import("x11.zig");
const data_device = @import("data_device.zig");
const OutsideDrag = @import("../shared/outside_drag.zig").OutsideDrag;
const received_text = @import("../shared/received_text.zig");
const DropFormat = data_device.DropFormat;

pub const Endpoint = struct {
    connection: *x11.Connection,
    window: x11.Window,
    atoms: *const x11.Atoms,
};

pub const Transfer = struct {
    property: x11.Atom,
    buffer: []u8,
    len: usize = 0,
    left_out_bytes: usize = 0,
    incremental: bool = false,
    deadline: zui.Instant,

    pub const Progress = enum { more_to_come, finished, nothing_written };

    pub fn take(self: *Transfer, endpoint: Endpoint, deadline: zui.Instant) Progress {
        const connection = endpoint.connection;
        // Deleting the property asks an `INCR` owner for the next chunk.
        const cookie = x11.xcb_get_property(connection, 1, endpoint.window, self.property, x11.any_property_type, 0, std.math.maxInt(u32) / 4);
        const reply = x11.xcb_get_property_reply(connection, cookie, null) orelse return .nothing_written;
        defer x11.free(reply);
        if (reply.type == x11.atom_none) return .nothing_written;
        self.deadline = deadline;
        if (reply.type == endpoint.atoms.incr and !self.incremental) {
            self.incremental = true;
            return .more_to_come;
        }
        const length: usize = @intCast(@max(x11.xcb_get_property_value_length(reply), 0));
        const value = if (length > 0) x11.xcb_get_property_value(reply).?[0..length] else "";
        const kept = @min(value.len, self.buffer.len - self.len);
        @memcpy(self.buffer[self.len..][0..kept], value[0..kept]);
        self.len += kept;
        self.left_out_bytes += value.len - kept;
        if (self.incremental and value.len > 0) return .more_to_come;
        return .finished;
    }

    pub fn received(self: *const Transfer) []const u8 {
        return self.buffer[0..self.len];
    }
};

pub const Clipboard = struct {
    owned_text: [text_capacity]u8 = undefined,
    owned_len: usize = 0,
    owns_selection: bool = false,
    latin1_text: [text_capacity]u8 = undefined,
    read: ?PendingRead = null,
    read_text: [text_capacity]u8 = undefined,
    repaired_read_text: [text_capacity]u8 = undefined,

    pub const text_capacity = data_device.DataDevice.clipboard_text_capacity;
    pub const transfer_timeout_ns = data_device.DataDevice.transfer_timeout_ns;

    const PendingRead = struct {
        request: zui.ServiceRequest,
        sink: zui.ServiceSink,
        waker: zui.Waker,
        transfer: Transfer,
    };

    pub fn write(self: *Clipboard, endpoint: Endpoint, text: []const u8, time: u32) zui.ServiceError!void {
        if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
        if (text.len > text_capacity) return error.TooLarge;
        const connection = endpoint.connection;
        const clipboard = endpoint.atoms.clipboard;
        _ = x11.xcb_set_selection_owner(connection, endpoint.window, clipboard, time);
        const reply = x11.xcb_get_selection_owner_reply(connection, x11.xcb_get_selection_owner(connection, clipboard), null) orelse return error.Unavailable;
        defer x11.free(reply);
        if (reply.owner != endpoint.window) return error.Unavailable;
        @memcpy(self.owned_text[0..text.len], text);
        self.owned_len = text.len;
        self.owns_selection = true;
    }

    pub fn startRead(self: *Clipboard, endpoint: Endpoint, request: zui.ServiceRequest, sink: zui.ServiceSink, waker: zui.Waker, time: u32, now: zui.Instant) zui.ServiceError!void {
        if (self.read != null) return error.Busy;
        if (self.owns_selection) return publishText(request, sink, waker, self.owned_text[0..self.owned_len], 0);
        const atoms = endpoint.atoms;
        _ = x11.xcb_delete_property(endpoint.connection, endpoint.window, atoms.clipboard_property);
        _ = x11.xcb_convert_selection(endpoint.connection, endpoint.window, atoms.clipboard, atoms.utf8_string, atoms.clipboard_property, time);
        self.read = .{
            .request = request,
            .sink = sink,
            .waker = waker,
            .transfer = .{ .property = atoms.clipboard_property, .buffer = &self.read_text, .deadline = now.addNanoseconds(transfer_timeout_ns) },
        };
    }

    pub fn onSelectionNotify(self: *Clipboard, endpoint: Endpoint, property: x11.Atom, now: zui.Instant) void {
        const read = if (self.read) |*read| read else return;
        if (property == x11.atom_none) return self.answer("", 0);
        self.takeChunk(endpoint, now, read);
    }

    pub fn onPropertyNewValue(self: *Clipboard, endpoint: Endpoint, now: zui.Instant) void {
        const read = if (self.read) |*read| read else return;
        if (!read.transfer.incremental) return;
        self.takeChunk(endpoint, now, read);
    }

    fn takeChunk(self: *Clipboard, endpoint: Endpoint, now: zui.Instant, read: *PendingRead) void {
        switch (read.transfer.take(endpoint, now.addNanoseconds(transfer_timeout_ns))) {
            .more_to_come, .nothing_written => {},
            .finished => {
                const repaired = received_text.utf8Repaired(read.transfer.received(), read.transfer.left_out_bytes > 0, &self.repaired_read_text);
                self.answer(self.repaired_read_text[0..repaired.len], read.transfer.left_out_bytes + repaired.left_out_bytes);
            },
        }
    }

    fn answer(self: *Clipboard, text: []const u8, left_out_bytes: usize) void {
        const pending = self.read.?;
        // Cleared first, so the sink can start another read.
        self.read = null;
        publishText(pending.request, pending.sink, pending.waker, text, left_out_bytes);
    }

    fn publishText(request: zui.ServiceRequest, sink: zui.ServiceSink, waker: zui.Waker, text: []const u8, left_out_bytes: usize) void {
        const answer_text: zui.ServiceAnswer = .{ .request = request, .outcome = .{ .clipboard_text = text }, .left_out_bytes = std.math.lossyCast(u32, left_out_bytes) };
        waker.wakeIf(sink.publish(&answer_text));
    }

    pub fn expire(self: *Clipboard, now: zui.Instant) void {
        const read = self.read orelse return;
        if (now.isBefore(read.transfer.deadline)) return;
        self.read = null;
        const failed: zui.ServiceAnswer = .{ .request = read.request, .outcome = .{ .failed = .unavailable } };
        read.waker.wakeIf(read.sink.publish(&failed));
    }

    pub fn deadline(self: *const Clipboard) ?zui.Instant {
        const read = self.read orelse return null;
        return read.transfer.deadline;
    }

    pub fn onSelectionClear(self: *Clipboard) void {
        self.owns_selection = false;
        self.owned_len = 0;
    }

    pub fn answerRequest(self: *Clipboard, endpoint: Endpoint, request: x11.SelectionRequestEvent) void {
        const atoms = endpoint.atoms;
        const connection = endpoint.connection;
        // Clients older than the ICCCM name no property.
        const property = if (request.property == x11.atom_none) request.target else request.property;
        const answered = self.owns_selection and request.selection == atoms.clipboard and answered: {
            const text = self.owned_text[0..self.owned_len];
            const target = request.target;
            if (target == atoms.targets) {
                const targets = [_]x11.Atom{ atoms.targets, atoms.utf8_string, atoms.text_plain_utf8, x11.atom_string, atoms.text };
                _ = x11.xcb_change_property(connection, x11.property_mode_replace, request.requestor, property, x11.atom_atom, 32, targets.len, &targets);
            } else if (target == atoms.utf8_string or target == atoms.text) {
                _ = x11.xcb_change_property(connection, x11.property_mode_replace, request.requestor, property, atoms.utf8_string, 8, @intCast(text.len), text.ptr);
            } else if (target == atoms.text_plain_utf8) {
                _ = x11.xcb_change_property(connection, x11.property_mode_replace, request.requestor, property, atoms.text_plain_utf8, 8, @intCast(text.len), text.ptr);
            } else if (target == x11.atom_string) {
                const latin1 = latin1Of(text, &self.latin1_text);
                _ = x11.xcb_change_property(connection, x11.property_mode_replace, request.requestor, property, x11.atom_string, 8, @intCast(latin1.len), latin1.ptr);
            } else break :answered false;
            break :answered true;
        };
        const notify: x11.SelectionNotifyEvent = .{
            .response_type = x11.selection_notify,
            .pad0 = 0,
            .sequence = 0,
            .time = request.time,
            .requestor = request.requestor,
            .selection = request.selection,
            .target = request.target,
            .property = if (answered) property else x11.atom_none,
        };
        var event: [32]u8 = @splat(0);
        @memcpy(event[0..@sizeOf(x11.SelectionNotifyEvent)], std.mem.asBytes(&notify));
        _ = x11.xcb_send_event(connection, 0, request.requestor, 0, &event);
    }

    fn latin1Of(utf8: []const u8, buffer: []u8) []const u8 {
        var len: usize = 0;
        var characters = (std.unicode.Utf8View.init(utf8) catch return "").iterator();
        while (characters.nextCodepoint()) |codepoint| : (len += 1) {
            buffer[len] = if (codepoint <= 0xFF) @intCast(codepoint) else '?';
        }
        return buffer[0..len];
    }
};

pub const Drop = struct {
    source: ?x11.Window = null,
    offered: ?Offered = null,
    /// In physical pixels.
    drag: OutsideDrag = .{},
    read: ?PendingDrop = null,
    dropped_bytes: [data_device.DataDevice.drop_capacity]u8 = undefined,

    pub const version = 5;

    const Offered = struct {
        format: DropFormat,
        target: x11.Atom,

        /// The one of `types` asked of the source, if any.
        fn preferredOf(types: []align(1) const u32, atoms: *const x11.Atoms) ?Offered {
            for ([_]Offered{
                .{ .format = .uri_list, .target = atoms.uri_list },
                .{ .format = .text, .target = atoms.text_plain_utf8 },
                .{ .format = .text, .target = atoms.utf8_string },
            }) |preferred| {
                for (types) |offered| if (offered != x11.atom_none and offered == preferred.target) return preferred;
            }
            return null;
        }
    };

    const PendingDrop = struct { source: x11.Window, format: DropFormat, transfer: Transfer };

    pub fn advertise(endpoint: Endpoint) void {
        const advertised: u32 = version;
        _ = x11.xcb_change_property(endpoint.connection, x11.property_mode_replace, endpoint.window, endpoint.atoms.xdnd_aware, x11.atom_atom, 32, 1, &advertised);
    }

    pub fn onEnter(self: *Drop, endpoint: Endpoint, data: [5]u32) void {
        self.source = data[0];
        // The first bit means `XdndTypeList` holds every type.
        const lists_more_types = data[1] & 1 != 0;
        self.offered = (if (lists_more_types) listedBySource(endpoint, data[0]) else null) orelse .preferredOf(data[2..5], endpoint.atoms);
        self.drag.kinds = DropFormat.kindsOf(if (self.offered) |offered| offered.format else null);
    }

    fn listedBySource(endpoint: Endpoint, source: x11.Window) ?Offered {
        const connection = endpoint.connection;
        const reply = x11.xcb_get_property_reply(connection, x11.xcb_get_property(connection, 0, source, endpoint.atoms.xdnd_type_list, x11.atom_atom, 0, 1024), null) orelse return null;
        defer x11.free(reply);
        const length: usize = @intCast(@max(x11.xcb_get_property_value_length(reply), 0));
        if (reply.format != 32 or length < 4) return null;
        const value = x11.xcb_get_property_value(reply).?;
        return .preferredOf(std.mem.bytesAsSlice(u32, value[0 .. length / 4 * 4]), endpoint.atoms);
    }

    /// Where the drag is now, in physical pixels; null for another source's.
    pub fn onPosition(self: *Drop, endpoint: Endpoint, data: [5]u32, root: x11.Window) ?[2]f32 {
        const source = self.source orelse return null;
        if (data[0] != source) return null;
        const root_x: i16 = @bitCast(@as(u16, @truncate(data[2] >> 16)));
        const root_y: i16 = @bitCast(@as(u16, @truncate(data[2])));
        const connection = endpoint.connection;
        var position = self.drag.position;
        if (x11.xcb_translate_coordinates_reply(connection, x11.xcb_translate_coordinates(connection, root, endpoint.window, root_x, root_y), null)) |reply| {
            defer x11.free(reply);
            position = .{ @floatFromInt(reply.dst_x), @floatFromInt(reply.dst_y) };
        }
        const accepted: u32 = @intFromBool(self.offered != null);
        const action = if (self.offered != null) endpoint.atoms.xdnd_action_copy else x11.atom_none;
        x11.sendClientMessage(connection, source, endpoint.atoms.xdnd_status, .{ endpoint.window, accepted, 0, 0, action });
        return position;
    }

    pub fn isFrom(self: *const Drop, data: [5]u32) bool {
        return self.source == data[0];
    }

    pub fn onLeave(self: *Drop, data: [5]u32) void {
        if (self.isFrom(data)) self.source = null;
    }

    pub fn onDrop(self: *Drop, endpoint: Endpoint, data: [5]u32, now: zui.Instant) void {
        const source = self.source orelse return;
        if (data[0] != source) return;
        self.source = null;
        const offered = self.offered orelse return finish(endpoint, source, false);
        if (self.read) |earlier| finish(endpoint, earlier.source, false);
        const atoms = endpoint.atoms;
        _ = x11.xcb_delete_property(endpoint.connection, endpoint.window, atoms.drop_property);
        _ = x11.xcb_convert_selection(endpoint.connection, endpoint.window, atoms.xdnd_selection, offered.target, atoms.drop_property, data[2]);
        self.read = .{
            .source = source,
            .format = offered.format,
            .transfer = .{ .property = atoms.drop_property, .buffer = &self.dropped_bytes, .deadline = now.addNanoseconds(data_device.DataDevice.transfer_timeout_ns) },
        };
    }

    pub const Dropped = struct { received: data_device.ReceivedDrop, position: [2]f32 };

    pub fn onSelectionNotify(self: *Drop, endpoint: Endpoint, property: x11.Atom, now: zui.Instant) ?Dropped {
        const read = if (self.read) |*read| read else return null;
        if (property == x11.atom_none) {
            const source = read.source;
            self.read = null;
            finish(endpoint, source, false);
            return null;
        }
        return self.takeChunk(endpoint, now, read);
    }

    pub fn onPropertyNewValue(self: *Drop, endpoint: Endpoint, now: zui.Instant) ?Dropped {
        const read = if (self.read) |*read| read else return null;
        if (!read.transfer.incremental) return null;
        return self.takeChunk(endpoint, now, read);
    }

    fn takeChunk(self: *Drop, endpoint: Endpoint, now: zui.Instant, read: *PendingDrop) ?Dropped {
        if (read.transfer.take(endpoint, now.addNanoseconds(data_device.DataDevice.transfer_timeout_ns)) != .finished) return null;
        const pending = read.*;
        self.read = null;
        finish(endpoint, pending.source, true);
        return .{ .received = .{ .format = pending.format, .bytes = self.dropped_bytes[0..pending.transfer.len], .left_out_bytes = pending.transfer.left_out_bytes }, .position = self.drag.position };
    }

    pub fn expire(self: *Drop, endpoint: Endpoint, now: zui.Instant) void {
        const read = self.read orelse return;
        if (now.isBefore(read.transfer.deadline)) return;
        self.read = null;
        finish(endpoint, read.source, false);
    }

    pub fn deadline(self: *const Drop) ?zui.Instant {
        const read = self.read orelse return null;
        return read.transfer.deadline;
    }

    fn finish(endpoint: Endpoint, source: x11.Window, accepted: bool) void {
        const action = if (accepted) endpoint.atoms.xdnd_action_copy else x11.atom_none;
        x11.sendClientMessage(endpoint.connection, source, endpoint.atoms.xdnd_finished, .{ endpoint.window, @intFromBool(accepted), action, 0, 0 });
    }
};

test "Latin-1 keeps the characters it has, and each other is a question mark" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualSlices(u8, "caf\xe9 ?", Clipboard.latin1Of("café ✓", &buffer));
}
