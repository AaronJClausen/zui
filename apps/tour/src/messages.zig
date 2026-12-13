//! The tour's messages: one catalog in English, which the pseudo-locales
//! `en-XA` and `ar-XB` are made from, and the names of the screens, the
//! rail's sections and the roles in the language shown.

const std = @import("std");
const zui_locale = @import("zui_locale");
const shared = @import("shared.zig");

/// Every message the shell and the screens already moved into a catalog say.
pub const Messages = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{ .en = @import("locales/en.zon") },
    .pseudo = true,
});

/// The tags the tour offers, as `--locale` takes them.
pub const tags = [_][]const u8{ "en", "en-XA", "ar-XB" };

/// Whether `tag` is one of `tags`, in any case.
pub fn isOffered(tag: []const u8) bool {
    for (tags) |offered| {
        if (std.ascii.eqlIgnoreCase(offered, tag)) return true;
    }
    return false;
}

const allocation_slack = 256;

/// The bytes `Messages.init` takes from an allocator: its table of
/// messages, its plurals, its diagnostics and a buffer for each key's
/// longest result.
pub const memory_bytes = bytes: {
    @setEvalBranchQuota(1_000_000);
    var total: usize = allocation_slack;
    for (.{ "strings", "plurals", "diagnostics_state" }) |field| total += @sizeOf(@typeInfo(@FieldType(Messages, field)).pointer.child);
    for (std.enums.values(Messages.Key)) |key| total += Messages.capacity(key);
    break :bytes total;
};

/// A `Messages` made in `memory`, which stays where it is.
pub fn initIn(memory: *[memory_bytes]u8) Messages {
    var fixed: std.heap.FixedBufferAllocator = .init(memory);
    return Messages.init(fixed.allocator()) catch @panic("the tour's messages need more room than memory_bytes");
}

/// The most bytes of a vessel's name that a message takes.
pub const vessel_name_bytes = 32;

/// What `value`, which formats itself with `{f}`, writes into `buffer`, for
/// a message's `text` placeholder.
pub fn textOf(value: anytype, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{f}", .{value}) catch buffer;
}

/// The message `key` in the language shown, for a `key` known only at run
/// time. It names a message with no placeholders; one with placeholders
/// comes back as its template.
pub fn plainText(messages: *const Messages, key: Messages.Key) []const u8 {
    return messages.strings[@intFromEnum(key)];
}

/// The name of `screen` in the language shown.
pub fn titleOf(messages: *Messages, screen: shared.Screen) []const u8 {
    return switch (screen) {
        inline else => |named| messages.text(@field(Messages.Key, @tagName(named) ++ "_title"), .{}),
    };
}

/// The one line that says what `screen` is for, in the language shown.
pub fn taglineOf(messages: *Messages, screen: shared.Screen) []const u8 {
    return switch (screen) {
        inline else => |named| messages.text(@field(Messages.Key, @tagName(named) ++ "_tagline"), .{}),
    };
}

/// The heading of `section` in the rail, in the language shown.
pub fn sectionNameOf(messages: *Messages, section: shared.Section) []const u8 {
    return switch (section) {
        inline else => |named| messages.text(@field(Messages.Key, "section_" ++ @tagName(named)), .{}),
    };
}

/// What a user of `role` is called, in the language shown.
pub fn roleNameOf(messages: *Messages, role: shared.Role) []const u8 {
    return switch (role) {
        inline else => |named| messages.text(@field(Messages.Key, "role_" ++ @tagName(named)), .{}),
    };
}
