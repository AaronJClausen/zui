const std = @import("std");
const zui_reflect = @import("zui_reflect");
const Personality = @import("personalities.zig").Personality;

pub const Theme = enum { system, light, dark };

pub const Editor = struct {
    font_size: u8 = 14,
    tab_width: u8 = 4,
    wrap_lines: bool = true,
    show_line_numbers: bool = false,

    pub const zui_inspector: zui_reflect.Options(@This()) = .{ .fields = .{
        .font_size = .{ .min = 10, .max = 28 },
        .tab_width = .{ .min = 2, .max = 8 },
    } };
};

pub const Sync = struct {
    enabled: bool = false,
    interval_minutes: u16 = 15,
    metered_networks: bool = false,

    pub const zui_inspector: zui_reflect.Options(@This()) = .{ .fields = .{
        .interval_minutes = .{ .min = 5, .max = 120, .step = 5 },
    } };
};

/// What the application keeps in its settings file, and the screen it edits them on.
pub const Settings = struct {
    personality: Personality = .quiet_instrument,
    theme: Theme = .system,
    autosave: bool = true,
    autosave_minutes: u8 = 5,
    history_entries: u16 = 200,
    editor: Editor = .{},
    sync: Sync = .{},

    pub const zui_inspector: zui_reflect.Options(@This()) = .{ .fields = .{
        .personality = .{ .label = "Design" },
        .autosave_minutes = .{ .min = 1, .max = 60 },
        .history_entries = .{ .min = 50, .step = 50 },
    } };
};

/// What reading the settings file found.
pub const Loaded = union(enum) {
    settings: Settings,
    missing,
    problem: Problem,
};

/// Why a file is not settings.
pub const Problem = union(enum) {
    /// What the parser reports, with the line and column of each mistake.
    malformed: Message,
    unreadable: anyerror,

    pub fn text(problem: *const Problem) []const u8 {
        return switch (problem.*) {
            .malformed => |*message| message.bytes[0..message.len],
            .unreadable => |failure| @errorName(failure),
        };
    }
};

const Message = struct {
    bytes: [512]u8 = undefined,
    len: usize = 0,

    fn of(text: []const u8) Message {
        var message: Message = .{ .len = text.len };
        @memcpy(message.bytes[0..text.len], text);
        return message;
    }
};

const longest_file = 16 * 1024;

pub fn load(io: std.Io, directory: std.Io.Dir, path: []const u8) Loaded {
    var source_bytes: [longest_file + 1]u8 = undefined;
    const read = directory.readFile(io, path, source_bytes[0..longest_file]) catch |failure| return switch (failure) {
        error.FileNotFound => .missing,
        else => .{ .problem = .{ .unreadable = failure } },
    };
    if (read.len == longest_file) return .{ .problem = .{ .malformed = .of("the file is longer than settings can be") } };
    source_bytes[read.len] = 0;

    var parse_memory: [32 * 1024]u8 = undefined;
    var allocator: std.heap.FixedBufferAllocator = .init(&parse_memory);
    var diagnostics: std.zon.parse.Diagnostics = .{};
    defer diagnostics.deinit(allocator.allocator());
    const settings = std.zon.parse.fromSlice(Settings, allocator.allocator(), source_bytes[0..read.len :0], &diagnostics, .{}) catch |failure| switch (failure) {
        error.ParseZon => {
            var message: Message = .{};
            var writer: std.Io.Writer = .fixed(&message.bytes);
            diagnostics.format(&writer) catch {};
            message.len = writer.end;
            return .{ .problem = .{ .malformed = message } };
        },
        error.OutOfMemory => return .{ .problem = .{ .malformed = .of("the file is too complex to read") } },
    };
    return .{ .settings = settings };
}

/// Replaces the file whole, so a failure leaves the one that was there.
pub fn save(io: std.Io, directory: std.Io.Dir, path: []const u8, settings: Settings) !void {
    var bytes: [longest_file]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&bytes);
    try std.zon.stringify.serialize(settings, .{}, &writer);
    var file = try directory.createFileAtomic(io, path, .{ .replace = true });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, writer.buffered());
    try file.replace(io);
}
