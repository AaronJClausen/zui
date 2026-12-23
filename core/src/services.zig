const std = @import("std");
const Wake = @import("sources.zig").Wake;
const WindowId = @import("host.zig").WindowId;
const Chord = @import("input.zig").Chord;

/// Names one service call so its answer can be matched.
///
/// ```zig
/// const open_theme: zui.ServiceRequest = .of("open theme");
/// ```
pub const ServiceRequest = enum(u32) {
    _,

    pub fn of(comptime name: []const u8) ServiceRequest {
        return @enumFromInt(comptime std.hash.Fnv1a_32.hash(name));
    }
};

/// Why a host's service refused a call, before it began.
pub const ServiceError = error{
    /// An earlier call of the same kind is still open. A host shows one
    /// dialog or menu at a time.
    Busy,
    /// More than the host holds.
    TooLarge,
    InvalidUtf8,
    /// Not a URL with a scheme of two letters or more, or a `file:` URL,
    /// which would open, and so run, whatever it names.
    InvalidUrl,
    /// Not a name `isTimeZoneName` takes.
    InvalidTimeZone,
    /// The system cannot do it now, or on this machine.
    Unavailable,
};

/// Why a service that began could not finish.
pub const ServiceFailure = enum(u8) {
    /// Another application holds the clipboard, or the dialog failed to open.
    unavailable,
    /// The user or the system refused, as notifications turned off.
    denied,
};

/// What one call answered, borrowed for the publish: a sink copies it.
pub const ServiceAnswer = struct {
    request: ServiceRequest,
    window: WindowId = .main,
    outcome: Outcome,
    /// Text or paths the host itself could not hold, beyond the outcome's.
    left_out_bytes: u32 = 0,

    pub const Outcome = union(enum) {
        /// UTF-8.
        clipboard_text: []const u8,
        /// Each path in UTF-8, followed by a 0 byte.
        files_chosen: []const u8,
        menu_item_chosen: MenuItemId,
        notification_activated,
        /// Closed, timed out, or replaced by the next notification.
        notification_dismissed,
        time_zone: TimeZoneAnswer,
        canceled,
        failed: ServiceFailure,
    };
};

/// One time zone from the host's own database.
pub const TimeZoneAnswer = struct {
    /// "Europe/Paris"; empty when the system's zone has no name.
    name: []const u8,
    /// The latitude and longitude of the zone's representative place, in
    /// degrees north and east, where the host has one.
    coordinates: ?[2]f32 = null,
    /// A TZif file (RFC 9636).
    tzif: []const u8,
};

/// A service answer as plain data, its bytes inline; the application
/// chooses the capacity.
///
/// ```zig
/// replies: zui_async.Stream(zui.ServiceReply(16 * 1024), .{ .capacity = 8 }) = .{},
/// ```
pub fn ServiceReply(comptime byte_capacity: u32) type {
    return struct {
        const Self = @This();

        request: ServiceRequest,
        window: WindowId = .main,
        kind: Kind,
        menu_item: MenuItemId = @enumFromInt(0),
        failure: ServiceFailure = .unavailable,
        /// Text past `capacity`, cut at a character, or paths or a time zone
        /// that did not fit whole and were left out, here or by the host.
        left_out_bytes: u32 = 0,
        len: u32 = 0,
        bytes: [byte_capacity]u8 = @splat(0),

        pub const capacity = byte_capacity;
        pub const Kind = std.meta.Tag(ServiceAnswer.Outcome);

        /// Copies what fits: text cut at a character, paths kept whole.
        pub fn of(answer: *const ServiceAnswer) Self {
            var reply: Self = .{ .request = answer.request, .window = answer.window, .kind = std.meta.activeTag(answer.outcome) };
            switch (answer.outcome) {
                .clipboard_text => |text_bytes| reply.keepText(text_bytes),
                .files_chosen => |path_list| reply.keepPaths(path_list),
                .menu_item_chosen => |item| reply.menu_item = item,
                .time_zone => |zone| reply.keepTimeZone(zone),
                .failed => |failure| reply.failure = failure,
                .notification_activated, .notification_dismissed, .canceled => {},
            }
            reply.left_out_bytes +|= answer.left_out_bytes;
            return reply;
        }

        fn keepText(self: *Self, text_bytes: []const u8) void {
            var kept = @min(text_bytes.len, capacity);
            while (kept > 0 and kept < text_bytes.len and isContinuationByte(text_bytes[kept])) kept -= 1;
            @memcpy(self.bytes[0..kept], text_bytes[0..kept]);
            self.len = @intCast(kept);
            self.left_out_bytes = std.math.lossyCast(u32, text_bytes.len - kept);
        }

        fn keepPaths(self: *Self, path_list: []const u8) void {
            var paths_in_answer = std.mem.tokenizeScalar(u8, path_list, 0);
            while (paths_in_answer.next()) |path| {
                if (path.len + 1 > capacity - self.len) {
                    self.left_out_bytes +|= std.math.lossyCast(u32, path.len + 1);
                    continue;
                }
                @memcpy(self.bytes[self.len..][0..path.len], path);
                self.bytes[self.len + path.len] = 0;
                self.len += @intCast(path.len + 1);
            }
        }

        const coordinates_length = 2 * @sizeOf(f32);

        fn keepTimeZone(self: *Self, zone: TimeZoneAnswer) void {
            const needed = coordinates_length + zone.name.len + 1 + zone.tzif.len;
            if (needed > capacity) {
                self.left_out_bytes = std.math.lossyCast(u32, needed);
                return;
            }
            var writer: std.Io.Writer = .fixed(&self.bytes);
            for (zone.coordinates orelse @as([2]f32, @splat(std.math.nan(f32)))) |degrees| writer.writeInt(u32, @bitCast(degrees), .little) catch unreachable;
            writer.print("{s}\x00{s}", .{ zone.name, zone.tzif }) catch unreachable;
            self.len = @intCast(writer.end);
        }

        /// `.time_zone`'s zone, or null for another answer or one left out.
        /// A capacity of 4 KiB holds any zone of the IANA database.
        pub fn timeZone(self: *const Self) ?TimeZoneAnswer {
            const kept = self.bytes[0..self.len];
            if (self.kind != .time_zone or kept.len < coordinates_length) return null;
            const name_end = std.mem.indexOfScalarPos(u8, kept, coordinates_length, 0) orelse return null;
            const latitude: f32 = @bitCast(std.mem.readInt(u32, kept[0..4], .little));
            const longitude: f32 = @bitCast(std.mem.readInt(u32, kept[4..8], .little));
            return .{
                .name = kept[coordinates_length..name_end],
                .coordinates = if (std.math.isNan(latitude)) null else .{ latitude, longitude },
                .tzif = kept[name_end + 1 ..],
            };
        }

        /// `.clipboard_text`'s text.
        pub fn text(self: *const Self) []const u8 {
            return self.bytes[0..self.len];
        }

        /// `.files_chosen`'s paths, one at a time.
        pub fn paths(self: *const Self) std.mem.TokenIterator(u8, .scalar) {
            return std.mem.tokenizeScalar(u8, self.bytes[0..self.len], 0);
        }
    };
}

fn isContinuationByte(byte: u8) bool {
    return byte & 0xC0 == 0x80;
}

/// Whether `ServiceSink.of` takes a pointer to `Source`.
pub fn takesServiceReplies(comptime Source: type) bool {
    if (@typeInfo(Source) != .@"struct" or !@hasDecl(Source, "publish")) return false;
    const publish = @typeInfo(@TypeOf(Source.publish));
    if (publish != .@"fn" or publish.@"fn".params.len != 2) return false;
    return isServiceReply(publish.@"fn".params[1].type orelse return false);
}

fn isServiceReply(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "capacity") and @TypeOf(T.capacity) == u32 and T == ServiceReply(T.capacity);
}

/// Where a host publishes each answer, never from two threads at once;
/// usually a source in the application's `Sources`.
///
/// ```zig
/// try services.file_dialogs.show(app.host, .main, open_theme, .{ .filters = &.{themes} }, .of(&app.sources.replies));
/// ```
pub const ServiceSink = struct {
    context: *anyopaque,
    publishFn: *const fn (*anyopaque, *const ServiceAnswer) Wake,

    pub fn publish(self: ServiceSink, answer: *const ServiceAnswer) Wake {
        return self.publishFn(self.context, answer);
    }

    /// A sink into a source whose `publish` takes a `zui.ServiceReply(n)` and
    /// returns `zui.Wake` or `error{Full}!zui.Wake`; the source counts what
    /// it refuses.
    pub fn of(source: anytype) ServiceSink {
        const Source = @typeInfo(@TypeOf(source)).pointer.child;
        const Reply = @typeInfo(@TypeOf(Source.publish)).@"fn".params[1].type.?;
        if (comptime !isServiceReply(Reply)) @compileError("zui: zui.ServiceSink.of needs a source whose publish takes a zui.ServiceReply(n), found " ++ @typeName(Reply));
        const adapter = struct {
            fn publish(context: *anyopaque, answer: *const ServiceAnswer) Wake {
                const target: *Source = @ptrCast(@alignCast(context));
                const published = target.publish(Reply.of(answer));
                return if (@typeInfo(@TypeOf(published)) == .error_union) published catch .already_pending else published;
            }
        };
        return .{ .context = source, .publishFn = adapter.publish };
    }
};

/// A host service call made with `ui.call`.
///
/// ```zig
/// if (widgets.button(ui, .of("copy"), "Copy link", .{})) _ = ui.call(.{ .write_clipboard = link }, null);
/// if (widgets.button(ui, .of("open"), "Open", .{})) app.opening = ui.call(.{ .show_file_dialog = .{} }, .replies);
/// ```
pub const ServiceCall = union(enum) {
    /// UTF-8. Answered only when it fails.
    write_clipboard: []const u8,
    read_clipboard,
    show_notification: Notification,
    show_file_dialog: FileDialog,
    /// A URL `isOpenableUrl` takes. Answered only when it fails.
    open_url: []const u8,
    show_popup_menu: PopupMenu,
    /// The window's menu bar; empty removes it. Answered once for each
    /// choice.
    set_menu_bar: []const MenuItem,
    /// A name `isTimeZoneName` takes, such as "Europe/Paris", or empty for
    /// the system's own zone.
    read_time_zone: []const u8,

    pub const Kind = std.meta.Tag(ServiceCall);
};

pub const PopupMenu = struct {
    items: []const MenuItem,
    /// In layout units, from the window's top-left.
    position: [2]f32,
};

/// A `ServiceCall` as its frame holds it, with its data copied.
pub const RecordedServiceCall = struct {
    request: ServiceRequest,
    /// The index in `Config.Sources` of the field its answer is published
    /// into; null drops the answer.
    answer_source: ?u16,
    call: ServiceCall,
};

/// Copies values and all they point to into `bytes`, counting in `used`
/// what they need even past its end. A copy is whole only while `fits`.
pub const DeepCopy = struct {
    bytes: []u8,
    used: usize,

    pub fn fits(self: *const DeepCopy) bool {
        return self.used <= self.bytes.len;
    }

    pub fn copy(self: *DeepCopy, comptime T: type, value: T) T {
        switch (@typeInfo(T)) {
            .@"struct" => |info| {
                if (info.layout == .@"packed") return value;
                var copied: T = undefined;
                inline for (info.fields) |field| @field(copied, field.name) = self.copy(field.type, @field(value, field.name));
                return copied;
            },
            .@"union" => switch (value) {
                inline else => |payload, tag| return @unionInit(T, @tagName(tag), self.copy(@TypeOf(payload), payload)),
            },
            .optional => |optional| return if (value) |payload| self.copy(optional.child, payload) else null,
            .pointer => |pointer| {
                comptime std.debug.assert(pointer.size == .slice);
                return self.copySlice(pointer.child, value);
            },
            else => return value,
        }
    }

    fn copySlice(self: *DeepCopy, comptime Item: type, items: []const Item) []const Item {
        if (items.len == 0) return &.{};
        const room = self.take(Item, items.len);
        if (Item == u8) {
            if (room) |copied| @memcpy(copied, items);
        } else for (items, 0..) |item, index| {
            const copied_item = self.copy(Item, item);
            if (room) |copied| copied[index] = copied_item;
        }
        return room orelse &.{};
    }

    fn take(self: *DeepCopy, comptime Item: type, count: usize) ?[]Item {
        const base = @intFromPtr(self.bytes.ptr);
        const start = std.mem.alignForward(usize, base + self.used, @alignOf(Item)) - base;
        self.used = start + count * @sizeOf(Item);
        if (!self.fits()) return null;
        const items: [*]Item = @ptrCast(@alignCast(self.bytes.ptr + start));
        return items[0..count];
    }
};

pub const Notification = struct {
    /// UTF-8. What does not fit the system's notification is cut at a character.
    title: []const u8,
    body: []const u8 = "",
};

pub const FileDialog = struct {
    kind: Kind = .open_file,
    title: []const u8 = "",
    /// Where it opens; empty for the system's choice.
    directory: []const u8 = "",
    /// The name a save dialog suggests.
    file_name: []const u8 = "",
    filters: []const FileFilter = &.{},

    pub const Kind = enum { open_file, open_files, save_file, choose_folder };
};

pub const FileFilter = struct {
    /// "Themes"
    name: []const u8,
    /// Without the dot: `&.{ "zon", "json" }`.
    extensions: []const []const u8,
};

/// The application's number for a menu item, given back when it is chosen.
pub const MenuItemId = enum(u32) { _ };

pub const MenuItem = struct {
    /// Ignored for a separator and for an item with a submenu.
    id: MenuItemId = @enumFromInt(0),
    /// UTF-8; empty for a separator.
    label: []const u8 = "",
    /// Opens beside it instead of being chosen.
    submenu: []const MenuItem = &.{},
    enabled: bool = true,
    /// Null for an item that is not checkable.
    checked: ?bool = null,
    /// Shown beside the label; the application still handles the keys.
    shortcut: ?Chord = null,

    pub const separator: MenuItem = .{};
};

/// Whether `url` has a scheme a URL opener may hand to the system: two
/// letters or more, and not `file`.
///
/// ```zig
/// if (!zui.isOpenableUrl(url)) return error.InvalidUrl;
/// ```
pub fn isOpenableUrl(url: []const u8) bool {
    const colon = std.mem.indexOfScalar(u8, url, ':') orelse return false;
    const scheme = url[0..colon];
    if (scheme.len < 2 or !std.ascii.isAlphabetic(scheme[0])) return false;
    for (scheme) |byte| {
        if (!(std.ascii.isAlphanumeric(byte) or byte == '+' or byte == '-' or byte == '.')) return false;
    }
    return !std.ascii.eqlIgnoreCase(scheme, "file");
}

/// Whether `name` has the form of the IANA database's names: parts of
/// letters, digits, `_`, `-` and `+` between slashes, so as a path it never
/// leaves the database's directory.
pub fn isTimeZoneName(name: []const u8) bool {
    if (name.len > longest_time_zone_name) return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (part.len == 0) return false;
        for (part) |byte| if (!std.ascii.isAlphanumeric(byte) and std.mem.indexOfScalar(u8, "_-+", byte) == null) return false;
    }
    return true;
}

pub const longest_time_zone_name = 64;
