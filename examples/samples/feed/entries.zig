const std = @import("std");
const zui_widgets = @import("zui_widgets");

pub const Level = enum { info, warning, failure };

/// One line of the feed: plain data, copied into the UI's frame.
pub const Entry = struct {
    number: u32,
    level: Level,
    message_bytes: [message_capacity]u8,
    message_len: u8,

    pub const message_capacity = 48;

    pub fn init(number: u32, level: Level, text: []const u8) Entry {
        var entry: Entry = .{ .number = number, .level = level, .message_bytes = undefined, .message_len = @intCast(@min(text.len, message_capacity)) };
        @memcpy(entry.message_bytes[0..entry.message_len], text[0..entry.message_len]);
        return entry;
    }

    pub fn message(entry: *const Entry) []const u8 {
        return entry.message_bytes[0..entry.message_len];
    }
};

/// The newest entries received. Older ones are overwritten.
pub const Log = struct {
    pub const capacity = 256;

    entries: [capacity]Entry = undefined,
    /// How many entries were ever appended; an entry is named by its place in that count.
    total: u64 = 0,

    pub fn append(log: *Log, entry: Entry) void {
        log.entries[log.total % capacity] = entry;
        log.total += 1;
    }

    pub fn oldestKept(log: *const Log) u64 {
        return log.total -| capacity;
    }

    pub fn at(log: *const Log, place: u64) *const Entry {
        return &log.entries[place % capacity];
    }
};

/// Which entries the list shows. It points into itself, so it stays where `init` found it.
pub const Filter = struct {
    query_storage: [32]u8 = undefined,
    query: zui_widgets.EditableText = undefined,
    shows_level: std.EnumArray(Level, bool) = .initFill(true),

    pub fn init(filter: *Filter) void {
        filter.* = .{};
        filter.query = .init(&filter.query_storage, "");
    }

    pub fn matches(filter: *const Filter, entry: *const Entry) bool {
        return filter.shows_level.get(entry.level) and std.ascii.indexOfIgnoreCase(entry.message(), filter.query.slice()) != null;
    }

    pub fn narrows(filter: *const Filter) bool {
        return filter.query.len != 0 or std.mem.indexOfScalar(bool, &filter.shows_level.values, false) != null;
    }

    pub fn clear(filter: *Filter) void {
        filter.query.set("");
        filter.shows_level = .initFill(true);
    }
};
