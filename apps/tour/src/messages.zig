const std = @import("std");
const zui_locale = @import("zui_locale");
const shared = @import("shared.zig");
const port = @import("port_feed.zig").port;

pub const Messages = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{ .en = @import("locales/en.zon") },
    .pseudo = true,
});

pub const tags = [_][]const u8{ "en", "en-XA", "ar-XB" };

pub fn isOffered(tag: []const u8) bool {
    for (tags) |offered| {
        if (std.ascii.eqlIgnoreCase(offered, tag)) return true;
    }
    return false;
}

const allocation_slack = 256;

/// The bytes `Messages.init` takes from an allocator.
pub const memory_bytes = bytes: {
    @setEvalBranchQuota(1_000_000);
    var total: usize = allocation_slack;
    for (.{ "strings", "plurals", "diagnostics_state" }) |field| total += @sizeOf(@typeInfo(@FieldType(Messages, field)).pointer.child);
    for (std.enums.values(Messages.Key)) |key| total += Messages.capacity(key);
    break :bytes total;
};

pub fn initIn(memory: *[memory_bytes]u8) Messages {
    var fixed: std.heap.FixedBufferAllocator = .init(memory);
    return Messages.init(fixed.allocator()) catch @panic("the tour's messages need more room than memory_bytes");
}

pub const vessel_name_bytes = 32;

pub fn textOf(value: anytype, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{f}", .{value}) catch buffer;
}

/// For a `key` known only at run time; a message with placeholders comes back
/// as its template.
pub fn plainText(messages: *const Messages, key: Messages.Key) []const u8 {
    return messages.strings[@intFromEnum(key)];
}

pub fn titleOf(messages: *Messages, screen: shared.Screen) []const u8 {
    return switch (screen) {
        inline else => |named| messages.text(@field(Messages.Key, @tagName(named) ++ "_title"), .{}),
    };
}

pub fn taglineOf(messages: *Messages, screen: shared.Screen) []const u8 {
    return switch (screen) {
        inline else => |named| messages.text(@field(Messages.Key, @tagName(named) ++ "_tagline"), .{}),
    };
}

pub fn featuresOf(messages: *Messages, screen: shared.Screen) []const u8 {
    return switch (screen) {
        inline else => |named| messages.text(@field(Messages.Key, @tagName(named) ++ "_features"), .{}),
    };
}

const scenario_keys = keys: {
    var keys: [port.scenarios.all.len]Messages.Key = undefined;
    for (port.scenarios.all, &keys) |scenario, *key| {
        key.* = for (@typeInfo(port.scenarios).@"struct".decls) |declaration| {
            if (@TypeOf(@field(port.scenarios, declaration.name)) != port.Scenario) continue;
            if (&@field(port.scenarios, declaration.name) == scenario) break @field(Messages.Key, "scenario_" ++ declaration.name);
        } else @compileError("every scenario in port.scenarios.all must be declared in port.scenarios");
    }
    break :keys keys;
};

pub fn scenarioNameOf(messages: *const Messages, scenario: *const port.Scenario) []const u8 {
    const index = std.mem.indexOfScalar(*const port.Scenario, &port.scenarios.all, scenario) orelse return "";
    return plainText(messages, scenario_keys[index]);
}

/// In the order of `port.scenarios.all`.
pub fn scenarioNames(messages: *const Messages) [port.scenarios.all.len][]const u8 {
    var names: [port.scenarios.all.len][]const u8 = undefined;
    for (scenario_keys, &names) |key, *name| name.* = plainText(messages, key);
    return names;
}

pub fn sectionNameOf(messages: *Messages, section: shared.Section) []const u8 {
    return switch (section) {
        inline else => |named| messages.text(@field(Messages.Key, "section_" ++ @tagName(named)), .{}),
    };
}

pub fn roleNameOf(messages: *Messages, role: shared.Role) []const u8 {
    return switch (role) {
        inline else => |named| messages.text(@field(Messages.Key, "role_" ++ @tagName(named)), .{}),
    };
}
