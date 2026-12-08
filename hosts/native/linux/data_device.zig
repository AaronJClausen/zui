const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const Inbox = @import("../shared/inbox.zig").Inbox;
const earlier = @import("../shared/refresh_timing.zig").earlier;
const received_text = @import("../shared/received_text.zig");
const linux = std.os.linux;
const Proxy = wayland.Proxy;

/// No transfer blocks, because the host may be both ends of one.
pub const DataDevice = struct {
    io: std.Io,
    device: ?*Proxy = null,

    introduced_offer: ?Offer = null,
    selection_offer: ?Offer = null,
    dragged_offer: ?Offer = null,
    dropped_offer: ?Offer = null,

    source: ?*Proxy = null,
    no_selection_event_since_write: bool = false,
    source_text: [clipboard_text_capacity]u8 = undefined,
    source_len: usize = 0,
    sends: [send_capacity]Send = @splat(.{}),

    clipboard_read: ?ClipboardRead = null,
    clipboard_text: [clipboard_text_capacity]u8 = undefined,
    repaired_clipboard_text: [clipboard_text_capacity]u8 = undefined,
    drop_read: ?DropRead = null,
    dropped_bytes: [drop_capacity]u8 = undefined,

    /// UTF-8 bytes of text the clipboard is given, or a read answers
    /// with; a read counts the rest as left out.
    pub const clipboard_text_capacity = 64 * 1024;
    pub const drop_capacity = 32 * 1024;
    pub const send_capacity = 4;
    pub const transfer_timeout_ns = 2 * std.time.ns_per_s;

    pub const descriptor_count = 2 + send_capacity;

    const uri_list_mime = "text/uri-list";

    /// Preferred first.
    const TextMime = enum {
        utf8,
        utf8_string,
        plain,

        const names = [_][:0]const u8{ "text/plain;charset=utf-8", "UTF8_STRING", "text/plain" };

        fn name(self: TextMime) [:0]const u8 {
            return names[@intFromEnum(self)];
        }

        fn of(mime: []const u8) ?TextMime {
            for (names, 0..) |known, index| if (std.mem.eql(u8, mime, known)) return @enumFromInt(index);
            return null;
        }
    };

    const Offer = struct {
        proxy: *Proxy,
        text_mime: ?TextMime = null,
        has_uri_list: bool = false,
        action: u32 = 0,

        fn dropFormat(self: *const Offer) ?DropFormat {
            if (self.has_uri_list) return .uri_list;
            return if (self.text_mime != null) .text else null;
        }

        fn dropMime(self: *const Offer) ?[:0]const u8 {
            return switch (self.dropFormat() orelse return null) {
                .uri_list => uri_list_mime,
                .text => self.text_mime.?.name(),
            };
        }

        fn learn(self: *Offer, mime: []const u8) void {
            if (TextMime.of(mime)) |text_mime| {
                if (self.text_mime == null or @intFromEnum(text_mime) < @intFromEnum(self.text_mime.?)) self.text_mime = text_mime;
            }
            if (std.mem.eql(u8, mime, uri_list_mime)) self.has_uri_list = true;
        }
    };

    const ClipboardRead = struct {
        request: zui.ServiceRequest,
        sink: zui.ServiceSink,
        waker: zui.Waker,
        transfer: Transfer,
    };

    const DropRead = struct { format: DropFormat, transfer: Transfer };

    const Transfer = struct {
        fd: i32,
        len: usize = 0,
        left_out_bytes: usize = 0,
        deadline: zui.Instant,

        /// Returns true once the writer has closed the pipe or it failed.
        fn readAvailable(self: *Transfer, buffer: []u8) bool {
            var overflow: [4096]u8 = undefined;
            while (true) {
                const into = if (self.len < buffer.len) buffer[self.len..] else &overflow;
                const result = linux.read(self.fd, into.ptr, into.len);
                switch (linux.errno(result)) {
                    .SUCCESS => {
                        if (result == 0) return true;
                        if (self.len < buffer.len) self.len += result else self.left_out_bytes += result;
                    },
                    .INTR => {},
                    .AGAIN => return false,
                    else => return true,
                }
            }
        }

        fn close(self: *Transfer) void {
            _ = linux.close(self.fd);
        }
    };

    const Send = struct {
        fd: i32 = -1,
        written: usize = 0,
        deadline: zui.Instant = .{ .nanoseconds = 0 },

        fn close(self: *Send) void {
            _ = linux.close(self.fd);
            self.* = .{};
        }
    };

    fn now(self: *const DataDevice) zui.Instant {
        return .fromTimestamp(std.Io.Timestamp.now(self.io, .awake));
    }

    pub fn deinit(self: *DataDevice) void {
        if (self.clipboard_read) |*read| read.transfer.close();
        if (self.drop_read) |*read| read.transfer.close();
        for (&self.sends) |*send| if (send.fd >= 0) send.close();
        for ([_]?Offer{ self.introduced_offer, self.selection_offer, self.dragged_offer }) |offer| if (offer) |held| destroyOffer(held.proxy);
        if (self.dropped_offer) |offer| destroyOffer(offer.proxy);
        if (self.source) |source| wayland.destroy(source, wayland.data_source_destroy);
        if (self.device) |device| {
            if (wayland.wl_proxy_get_version(device) >= 2) wayland.destroy(device, wayland.data_device_release) else wayland.wl_proxy_destroy(device);
        }
        self.* = .{ .io = self.io };
    }

    pub fn writeSelection(self: *DataDevice, manager: ?*Proxy, text: []const u8, serial: u32) zui.ServiceError!void {
        if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
        if (text.len > clipboard_text_capacity) return error.TooLarge;
        const device = self.device orelse return error.Unavailable;
        const source_manager = manager orelse return error.Unavailable;
        const source = wayland.create(source_manager, wayland.data_device_manager_create_data_source, &wayland.wl_data_source_interface, wayland.wl_proxy_get_version(source_manager), .{wayland.no_id}) orelse return error.Unavailable;
        for (&self.sends) |*send| if (send.fd >= 0) send.close();
        if (self.source) |old| wayland.destroy(old, wayland.data_source_destroy);
        @memcpy(self.source_text[0..text.len], text);
        self.source_len = text.len;
        self.source = source;
        self.no_selection_event_since_write = true;
        wayland.addListener(source, &source_listener, self);
        for (TextMime.names) |mime| wayland.send(source, wayland.data_source_offer, .{mime.ptr});
        wayland.send(device, wayland.data_device_set_selection, .{ source, serial });
    }

    pub fn readSelection(self: *DataDevice, request: zui.ServiceRequest, sink: zui.ServiceSink, waker: zui.Waker) zui.ServiceError!void {
        if (self.clipboard_read != null) return error.Busy;
        if (self.source != null and self.no_selection_event_since_write) {
            return publishClipboardText(request, sink, waker, self.source_text[0..self.source_len], 0);
        }
        const offer = self.selection_offer orelse return publishClipboardText(request, sink, waker, "", 0);
        const text_mime = offer.text_mime orelse return publishClipboardText(request, sink, waker, "", 0);
        const read_fd = receiveThroughPipe(offer.proxy, text_mime.name()) orelse return error.Unavailable;
        self.receiveClipboardFrom(request, sink, waker, read_fd);
    }

    /// Takes ownership of `read_fd`.
    pub fn receiveClipboardFrom(self: *DataDevice, request: zui.ServiceRequest, sink: zui.ServiceSink, waker: zui.Waker, read_fd: i32) void {
        self.clipboard_read = .{ .request = request, .sink = sink, .waker = waker, .transfer = .{ .fd = read_fd, .deadline = self.now().addNanoseconds(transfer_timeout_ns) } };
    }

    /// Takes ownership of `fd`.
    pub fn sendSelectionTo(self: *DataDevice, fd: i32) void {
        const slot = for (&self.sends) |*send| {
            if (send.fd < 0) break send;
        } else {
            _ = linux.close(fd);
            return;
        };
        const flags = linux.fcntl(fd, linux.F.GETFL, 0);
        _ = linux.fcntl(fd, linux.F.SETFL, flags | nonblocking);
        slot.* = .{ .fd = fd, .deadline = self.now().addNanoseconds(transfer_timeout_ns) };
        self.writeAvailable(slot);
    }

    fn writeAvailable(self: *DataDevice, send: *Send) void {
        while (send.written < self.source_len) {
            const remaining = self.source_text[send.written..self.source_len];
            const result = writeWithoutPipeSignal(send.fd, remaining);
            switch (linux.errno(result)) {
                .SUCCESS => send.written += result,
                .INTR => {},
                .AGAIN => return,
                else => break,
            }
        }
        send.close();
    }

    /// Takes ownership of `read_fd`.
    pub fn receiveDropFrom(self: *DataDevice, format: DropFormat, read_fd: i32) void {
        if (self.drop_read) |*read| read.transfer.close();
        self.drop_read = .{ .format = format, .transfer = .{ .fd = read_fd, .deadline = self.now().addNanoseconds(transfer_timeout_ns) } };
    }

    /// An unused slot's descriptor is negative, which `poll` ignores.
    pub fn descriptors(self: *const DataDevice) [descriptor_count]linux.pollfd {
        var polled: [descriptor_count]linux.pollfd = undefined;
        polled[0] = .{ .fd = if (self.clipboard_read) |read| read.transfer.fd else -1, .events = linux.POLL.IN, .revents = 0 };
        polled[1] = .{ .fd = if (self.drop_read) |read| read.transfer.fd else -1, .events = linux.POLL.IN, .revents = 0 };
        for (self.sends, polled[2..]) |send, *descriptor| descriptor.* = .{ .fd = send.fd, .events = linux.POLL.OUT, .revents = 0 };
        return polled;
    }

    pub fn nextDeadline(self: *const DataDevice) ?zui.Instant {
        var earliest: ?zui.Instant = null;
        if (self.clipboard_read) |read| earliest = earlier(earliest, read.transfer.deadline);
        if (self.drop_read) |read| earliest = earlier(earliest, read.transfer.deadline);
        for (self.sends) |send| if (send.fd >= 0) {
            earliest = earlier(earliest, send.deadline);
        };
        return earliest;
    }

    /// `polled` is what `descriptors` returned, after a `poll`.
    pub fn transfer(self: *DataDevice, polled: []const linux.pollfd) ?ReceivedDrop {
        const now_instant = self.now();
        if (self.clipboard_read) |*read| {
            const past_deadline = !now_instant.isBefore(read.transfer.deadline);
            if (polled[0].revents != 0 and read.transfer.readAvailable(&self.clipboard_text)) {
                self.answerClipboardRead();
            } else if (past_deadline) {
                const pending = read.*;
                read.transfer.close();
                self.clipboard_read = null;
                const answer: zui.ServiceAnswer = .{ .request = pending.request, .outcome = .{ .failed = .unavailable } };
                pending.waker.wakeIf(pending.sink.publish(&answer));
            }
        }
        for (&self.sends, polled[2..]) |*send, descriptor| if (send.fd >= 0) {
            if (descriptor.revents != 0) self.writeAvailable(send) else if (!now_instant.isBefore(send.deadline)) send.close();
        };
        const read = if (self.drop_read) |*read| read else return null;
        if (!(polled[1].revents != 0 and read.transfer.readAvailable(&self.dropped_bytes))) {
            if (!now_instant.isBefore(read.transfer.deadline)) self.endDrop();
            return null;
        }
        const received: ReceivedDrop = .{ .format = read.format, .bytes = self.dropped_bytes[0..read.transfer.len], .left_out_bytes = read.transfer.left_out_bytes };
        self.endDrop();
        return received;
    }

    fn answerClipboardRead(self: *DataDevice) void {
        const pending = self.clipboard_read.?;
        _ = linux.close(pending.transfer.fd);
        // Cleared before publishing, so a read made as the answer arrives is
        // not `Busy`. The text stays put until the next read finishes.
        self.clipboard_read = null;
        const repaired = received_text.utf8Repaired(self.clipboard_text[0..pending.transfer.len], pending.transfer.left_out_bytes > 0, &self.repaired_clipboard_text);
        publishClipboardText(pending.request, pending.sink, pending.waker, self.repaired_clipboard_text[0..repaired.len], pending.transfer.left_out_bytes + repaired.left_out_bytes);
    }

    fn publishClipboardText(request: zui.ServiceRequest, sink: zui.ServiceSink, waker: zui.Waker, text: []const u8, left_out_bytes: usize) void {
        const answer: zui.ServiceAnswer = .{ .request = request, .outcome = .{ .clipboard_text = text }, .left_out_bytes = std.math.lossyCast(u32, left_out_bytes) };
        waker.wakeIf(sink.publish(&answer));
    }

    fn endDrop(self: *DataDevice) void {
        if (self.drop_read) |*read| read.transfer.close();
        self.drop_read = null;
        if (self.dropped_offer) |offer| {
            // Finishing a drop no action was chosen for is a protocol error.
            if (offer.action != 0 and wayland.wl_proxy_get_version(offer.proxy) >= 3) wayland.send(offer.proxy, wayland.data_offer_finish, .{});
            destroyOffer(offer.proxy);
        }
        self.dropped_offer = null;
    }

    pub fn onDataOffer(self: *DataDevice, offer: *Proxy) void {
        if (self.introduced_offer) |unnamed| destroyOffer(unnamed.proxy);
        self.introduced_offer = .{ .proxy = offer };
        wayland.addListener(offer, &offer_listener, self);
    }

    fn takeIntroduced(self: *DataDevice, offer: ?*Proxy) ?Offer {
        const proxy = offer orelse return null;
        const introduced = self.introduced_offer orelse return null;
        if (introduced.proxy != proxy) return null;
        self.introduced_offer = null;
        return introduced;
    }

    pub fn onSelection(self: *DataDevice, offer: ?*Proxy) void {
        if (self.selection_offer) |old| destroyOffer(old.proxy);
        self.selection_offer = self.takeIntroduced(offer);
        self.no_selection_event_since_write = false;
    }

    pub fn onDragEnter(self: *DataDevice, serial: u32, offer: ?*Proxy) void {
        if (self.dragged_offer) |old| destroyOffer(old.proxy);
        self.dragged_offer = self.takeIntroduced(offer);
        const dragged = self.dragged_offer orelse return;
        const accepted: ?[*:0]const u8 = dragged.dropMime() orelse null;
        wayland.send(dragged.proxy, wayland.data_offer_accept, .{ serial, accepted });
        if (accepted != null and wayland.wl_proxy_get_version(dragged.proxy) >= 3) {
            const copy = wayland.data_device_manager_dnd_action_copy;
            wayland.send(dragged.proxy, wayland.data_offer_set_actions, .{ @as(u32, copy), @as(u32, copy) });
        }
    }

    pub fn draggedKinds(self: *const DataDevice) zui.DataKinds {
        const dragged = self.dragged_offer orelse return .initEmpty();
        return DropFormat.kindsOf(dragged.dropFormat());
    }

    pub fn onDragLeave(self: *DataDevice) void {
        if (self.dragged_offer) |dragged| destroyOffer(dragged.proxy);
        self.dragged_offer = null;
    }

    pub fn onDrop(self: *DataDevice) void {
        const dragged = self.dragged_offer orelse return;
        self.dragged_offer = null;
        const mime = dragged.dropMime() orelse return destroyOffer(dragged.proxy);
        const read_fd = receiveThroughPipe(dragged.proxy, mime) orelse return destroyOffer(dragged.proxy);
        self.endDrop();
        self.dropped_offer = dragged;
        self.receiveDropFrom(dragged.dropFormat().?, read_fd);
    }

    fn onOfferAction(self: *DataDevice, offer: *Proxy, action: u32) void {
        if (self.dragged_offer) |*dragged| if (dragged.proxy == offer) {
            dragged.action = action;
        };
    }

    fn onOfferMime(self: *DataDevice, offer: *Proxy, mime: []const u8) void {
        inline for (.{ &self.introduced_offer, &self.selection_offer, &self.dragged_offer }) |slot| {
            if (slot.*) |*held| if (held.proxy == offer) held.learn(mime);
        }
    }

    fn onSourceCancelled(self: *DataDevice, source: *Proxy) void {
        wayland.destroy(source, wayland.data_source_destroy);
        if (self.source == source) {
            self.source = null;
            self.no_selection_event_since_write = false;
        }
    }

    fn destroyOffer(offer: *Proxy) void {
        wayland.destroy(offer, wayland.data_offer_destroy);
    }

    fn receiveThroughPipe(offer: *Proxy, mime: [:0]const u8) ?i32 {
        var ends: [2]i32 = undefined;
        if (linux.errno(linux.pipe2(&ends, .{ .CLOEXEC = true })) != .SUCCESS) return null;
        _ = linux.fcntl(ends[0], linux.F.SETFL, nonblocking);
        // libwayland sends a duplicate of the descriptor, so ours closes now.
        wayland.send(offer, wayland.data_offer_receive, .{ mime.ptr, ends[1] });
        _ = linux.close(ends[1]);
        return ends[0];
    }

    fn deviceFrom(data: ?*anyopaque) *DataDevice {
        return @ptrCast(@alignCast(data.?));
    }

    const offer_listener: wayland.DataOfferListener = .{
        .offer = struct {
            fn offer(data: ?*anyopaque, proxy: ?*Proxy, mime: [*:0]const u8) callconv(.c) void {
                deviceFrom(data).onOfferMime(proxy.?, std.mem.span(mime));
            }
        }.offer,
        .source_actions = ignoreAction,
        .action = struct {
            fn action(data: ?*anyopaque, proxy: ?*Proxy, chosen: u32) callconv(.c) void {
                deviceFrom(data).onOfferAction(proxy.?, chosen);
            }
        }.action,
    };

    const source_listener: wayland.DataSourceListener = .{
        .target = struct {
            fn target(_: ?*anyopaque, _: ?*Proxy, _: ?[*:0]const u8) callconv(.c) void {}
        }.target,
        .send = struct {
            fn send(data: ?*anyopaque, _: ?*Proxy, _: [*:0]const u8, fd: i32) callconv(.c) void {
                deviceFrom(data).sendSelectionTo(fd);
            }
        }.send,
        .cancelled = struct {
            fn cancelled(data: ?*anyopaque, source: ?*Proxy) callconv(.c) void {
                deviceFrom(data).onSourceCancelled(source.?);
            }
        }.cancelled,
        .dnd_drop_performed = ignoreSourceEvent,
        .dnd_finished = ignoreSourceEvent,
        .action = ignoreAction,
    };

    fn ignoreAction(_: ?*anyopaque, _: ?*Proxy, _: u32) callconv(.c) void {}
    fn ignoreSourceEvent(_: ?*anyopaque, _: ?*Proxy) callconv(.c) void {}
};

const nonblocking: usize = 1 << @bitOffsetOf(linux.O, "NONBLOCK");

/// Blocks SIGPIPE, which would end the process when the reader has closed
/// the pipe, and takes the one the write raised.
fn writeWithoutPipeSignal(fd: i32, bytes: []const u8) usize {
    var pipe_signal = std.posix.sigemptyset();
    std.posix.sigaddset(&pipe_signal, .PIPE);
    var previous_mask: std.posix.sigset_t = undefined;
    std.posix.sigprocmask(std.posix.SIG.BLOCK, &pipe_signal, &previous_mask);
    defer std.posix.sigprocmask(std.posix.SIG.SETMASK, &previous_mask, null);
    const result = linux.write(fd, bytes.ptr, bytes.len);
    if (linux.errno(result) == .PIPE and !std.posix.sigismember(&previous_mask, .PIPE)) {
        var taken: c_int = 0;
        _ = std.c.sigwait(&pipe_signal, &taken);
    }
    return result;
}

/// What is asked of a drag's source, the first it offers.
pub const DropFormat = enum {
    uri_list,
    text,

    pub fn kindsOf(format: ?DropFormat) zui.DataKinds {
        return switch (format orelse return .initEmpty()) {
            .uri_list => .initMany(&.{ .path, .uri }),
            .text => .initOne(.text),
        };
    }
};

pub const ReceivedDrop = struct {
    format: DropFormat,
    bytes: []const u8,
    left_out_bytes: usize,
};

pub fn pushReceivedDrop(inbox: *Inbox, position: [2]f32, received: ReceivedDrop, at: zui.Instant) void {
    const buffer = inbox.unusedItemBytes();
    const written = switch (received.format) {
        .uri_list => written: {
            const uri_list = if (received.left_out_bytes == 0) received.bytes else wholeLines(received.bytes);
            var items = itemsFromUriList(uri_list, buffer);
            items.left_out_bytes += received.bytes.len - uri_list.len;
            break :written items;
        },
        .text => itemFromText(received.bytes, received.left_out_bytes > 0, buffer),
    };
    inbox.dropped_bytes +|= std.math.lossyCast(u32, received.left_out_bytes + written.left_out_bytes);
    inbox.pushDataDropped(position, written.len, at);
}

const WrittenItems = struct {
    len: usize = 0,
    left_out_bytes: usize = 0,
};

/// `plain\x00after` -> `\x02plain\x00`
fn itemFromText(received: []const u8, is_cut_short: bool, buffer: []u8) WrittenItems {
    const text = std.mem.sliceTo(received, 0);
    if (text.len == 0) return .{};
    const kind_and_end_len = 2;
    if (buffer.len <= kind_and_end_len) return .{ .left_out_bytes = text.len };
    const repaired = received_text.utf8Repaired(text, is_cut_short, buffer[1 .. buffer.len - 1]);
    if (repaired.len == 0) return .{ .left_out_bytes = repaired.left_out_bytes };
    buffer[0] = @intFromEnum(zui.DataKind.text);
    buffer[1 + repaired.len] = 0;
    return .{ .len = repaired.len + kind_and_end_len, .left_out_bytes = repaired.left_out_bytes };
}

/// `file:///home/user/My%20Theme.zon` -> `\x00/home/user/My Theme.zon\x00`
/// `https://ziglang.org/` -> `\x03https://ziglang.org/\x00`
fn itemsFromUriList(uri_list: []const u8, buffer: []u8) WrittenItems {
    var hostname_buffer: linux.utsname = undefined;
    const this_host: []const u8 = if (linux.errno(linux.uname(&hostname_buffer)) == .SUCCESS) std.mem.sliceTo(&hostname_buffer.nodename, 0) else "";
    var written: WrittenItems = .{};
    var lines = std.mem.splitScalar(u8, uri_list, '\n');
    while (lines.next()) |line| {
        const uri = std.mem.trim(u8, line, " \t\r");
        if (uri.len == 0 or uri[0] == '#') continue;
        const kind: zui.DataKind = if (isFileUri(uri)) .path else .uri;
        const source = if (kind == .path) localFilePath(uri, this_host) orelse continue else uri;
        if (kind == .uri and std.mem.indexOfScalar(u8, uri, ':') == null) continue;
        const room = buffer[written.len..];
        const decoded = if (room.len == 0) error.NoRoom else if (kind == .path) percentDecode(source, room[1..]) else copyLink(source, room[1..]);
        const item_len = decoded catch |err| switch (err) {
            error.HoldsZeroByte => continue,
            error.NoRoom, error.NotUtf8 => {
                written.left_out_bytes += source.len + 1;
                continue;
            },
        };
        room[0] = @intFromEnum(kind);
        room[1 + item_len] = 0;
        written.len += item_len + 2;
    }
    return written;
}

const ItemError = error{ NoRoom, HoldsZeroByte, NotUtf8 };

fn copyLink(uri: []const u8, buffer: []u8) ItemError!usize {
    // Leaves room for the 0 byte the caller appends.
    if (uri.len + 1 > buffer.len) return error.NoRoom;
    if (std.mem.indexOfScalar(u8, uri, 0) != null) return error.HoldsZeroByte;
    if (!std.unicode.utf8ValidateSlice(uri)) return error.NotUtf8;
    @memcpy(buffer[0..uri.len], uri);
    return uri.len;
}

const file_scheme = "file:";

fn isFileUri(uri: []const u8) bool {
    return std.ascii.startsWithIgnoreCase(uri, file_scheme);
}

fn localFilePath(uri: []const u8, this_host: []const u8) ?[]const u8 {
    const after_scheme = uri[file_scheme.len..];
    if (!std.mem.startsWith(u8, after_scheme, "//")) return if (std.mem.startsWith(u8, after_scheme, "/")) after_scheme else null;
    const authority_and_path = after_scheme[2..];
    const path_start = std.mem.indexOfScalar(u8, authority_and_path, '/') orelse return null;
    const host = authority_and_path[0..path_start];
    const local = host.len == 0 or std.ascii.eqlIgnoreCase(host, "localhost") or std.mem.eql(u8, host, this_host);
    return if (local) authority_and_path[path_start..] else null;
}

fn percentDecode(encoded: []const u8, buffer: []u8) ItemError!usize {
    var len: usize = 0;
    var index: usize = 0;
    while (index < encoded.len) : (len += 1) {
        // Leaves room for the 0 byte the caller appends.
        if (len + 1 >= buffer.len) return error.NoRoom;
        var byte = encoded[index];
        index += 1;
        if (byte == '%' and index + 2 <= encoded.len) {
            if (received_text.byteOfHexDigits(encoded[index..][0..2])) |escaped| {
                byte = escaped;
                index += 2;
            }
        }
        if (byte == 0) return error.HoldsZeroByte;
        buffer[len] = byte;
    }
    if (!std.unicode.utf8ValidateSlice(buffer[0..len])) return error.NotUtf8;
    return len;
}

fn wholeLines(received: []const u8) []const u8 {
    return received[0..if (std.mem.lastIndexOfScalar(u8, received, '\n')) |newline| newline + 1 else 0];
}

fn expectItems(expected: []const u8, expected_left_out: usize, uri_list: []const u8, capacity: usize) !void {
    var buffer: [256]u8 = undefined;
    const written = itemsFromUriList(uri_list, buffer[0..capacity]);
    try std.testing.expectEqualStrings(expected, buffer[0..written.len]);
    try std.testing.expectEqual(expected_left_out, written.left_out_bytes);
}

test "a URI list's local files become their paths, decoded, its links stay as they are, and the rest is skipped" {
    const uri_list = "# dragged from a file manager\r\n" ++
        "file:///home/user/My%20Theme.zon\r\n" ++
        "file:///tmp/with space.txt\r\n" ++
        "https://ziglang.org/a%20b\r\n" ++
        "file://elsewhere.example/share/remote.txt\r\n" ++
        "file://localhost/etc/hosts\r\n" ++
        "not a link\r\n" ++
        "file:/srv/one%2Fslash%zz\n" ++
        "file:///nul%00byte\r\n";
    try expectItems("\x00/home/user/My Theme.zon\x00" ++ "\x00/tmp/with space.txt\x00" ++ "\x03https://ziglang.org/a%20b\x00" ++ "\x00/etc/hosts\x00" ++ "\x00/srv/one/slash%zz\x00", 0, uri_list, 256);
}

test "a path that is not UTF-8 is left out when decoded, and a signed escape is kept as it is" {
    try expectItems("\x00/a/\u{E9}\x00\x00/signed%+5\x00", "/not%ffutf8".len + 1, "file:///not%ffutf8\r\nfile:///a/%C3%A9\r\nfile:///signed%+5\r\n", 64);
}

test "an item that does not fit whole is left out and counted, and those after it still fit" {
    try expectItems("\x00/short\x00", "/a/long/path/name".len + 1 + "zui://a/long/link".len + 1, "file:///a/long/path/name\r\nzui://a/long/link\r\nfile:///short\r\n", 16);
    try expectItems("", "/short".len + 1, "file:///short\r\n", 0);
}

test "a received drop becomes one event of its items, what was left out is counted, and one that names none queues nothing" {
    var inbox: Inbox = .{};
    pushReceivedDrop(&inbox, .{ 3, 4 }, .{ .format = .uri_list, .bytes = "# nothing\r\nfile:///cut", .left_out_bytes = 7 }, .zero);
    pushReceivedDrop(&inbox, .{ 3, 4 }, .{ .format = .text, .bytes = "", .left_out_bytes = 0 }, .zero);
    try std.testing.expectEqual(@as(usize, 0), inbox.event_count);
    try std.testing.expectEqual(@as(u32, "file:///cut".len + 7), inbox.dropped_bytes);
    pushReceivedDrop(&inbox, .{ 3, 4 }, .{ .format = .uri_list, .bytes = "file:///one\r\nfile:///two\r\n", .left_out_bytes = 0 }, .zero);
    pushReceivedDrop(&inbox, .{ 5, 6 }, .{ .format = .text, .bytes = "caf\xe9\x00", .left_out_bytes = 0 }, .zero);
    try std.testing.expectEqual(@as(usize, 2), inbox.event_count);
    try std.testing.expectEqual([2]f32{ 3, 4 }, inbox.events[0].data_dropped.position);
    try std.testing.expectEqualStrings("\x00/one\x00\x00/two\x00", inbox.events[0].data_dropped.items);
    try std.testing.expectEqualStrings("\x02caf\u{FFFD}\x00", inbox.events[1].data_dropped.items);
}

test "a drag offers its URI list before its text, and nothing when it has neither" {
    var offer: DataDevice.Offer = .{ .proxy = undefined };
    offer.learn("image/png");
    try std.testing.expectEqual(zui.DataKinds.initEmpty(), DropFormat.kindsOf(offer.dropFormat()));
    offer.learn("text/plain");
    try std.testing.expectEqual(zui.DataKinds.initOne(.text), DropFormat.kindsOf(offer.dropFormat()));
    try std.testing.expectEqualStrings("text/plain", offer.dropMime().?);
    offer.learn("text/uri-list");
    try std.testing.expectEqual(zui.DataKinds.initMany(&.{ .path, .uri }), DropFormat.kindsOf(offer.dropFormat()));
}
