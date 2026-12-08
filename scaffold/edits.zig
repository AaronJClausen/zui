const std = @import("std");
const parts_list = @import("parts.zig");

const Allocator = std.mem.Allocator;
const Kind = parts_list.Kind;

/// A name in the forms an app writes it in: `port_calls`, `PortCalls` and
/// "Port calls".
pub const Name = struct {
    snake: []const u8,
    pascal: []const u8,
    title: []const u8,

    pub fn parse(arena: Allocator, text: []const u8) error{ InvalidName, OutOfMemory }!Name {
        if (text.len == 0 or !std.ascii.isLower(text[0]) or std.zig.Token.keywords.has(text)) return error.InvalidName;
        for (text) |character| {
            if (!std.ascii.isLower(character) and !std.ascii.isDigit(character) and character != '_') return error.InvalidName;
        }
        const title = try arena.dupe(u8, text);
        std.mem.replaceScalar(u8, title, '_', ' ');
        title[0] = std.ascii.toUpper(title[0]);
        var pascal: std.ArrayList(u8) = .empty;
        var words = std.mem.tokenizeScalar(u8, text, '_');
        while (words.next()) |word| {
            try pascal.append(arena, std.ascii.toUpper(word[0]));
            try pascal.appendSlice(arena, word[1..]);
        }
        return .{ .snake = text, .pascal = pascal.items, .title = title };
    }
};

/// `source` with `original` renamed wherever it stands as a whole word.
pub fn renamed(arena: Allocator, source: []const u8, original: []const u8, name: Name, kind: Kind) Allocator.Error![]const u8 {
    const original_name = Name.parse(arena, original) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidName => unreachable,
    };
    const in_snake = try replaceWord(arena, source, original, name.snake);
    if (kind == .component) return replaceWord(arena, in_snake, original_name.pascal, name.pascal);
    return replaceWord(arena, in_snake, original_name.title, name.title);
}

fn replaceWord(arena: Allocator, source: []const u8, word: []const u8, replacement: []const u8) Allocator.Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var copied_to: usize = 0;
    var search_from: usize = 0;
    while (std.mem.indexOfPos(u8, source, search_from, word)) |start| {
        const end = start + word.len;
        search_from = end;
        const inside_a_word = (start > 0 and isWordCharacter(source[start - 1])) or (end < source.len and isWordCharacter(source[end]));
        if (inside_a_word) continue;
        try result.appendSlice(arena, source[copied_to..start]);
        try result.appendSlice(arena, replacement);
        copied_to = end;
    }
    try result.appendSlice(arena, source[copied_to..]);
    return result.items;
}

fn isWordCharacter(character: u8) bool {
    return std.ascii.isAlphanumeric(character) or character == '_';
}

const Entry = struct { container: []const u8, line: []const u8 };

fn entriesFor(arena: Allocator, kind: Kind, name: []const u8) Allocator.Error![]const Entry {
    const entry = struct {
        fn of(allocator: Allocator, container: []const u8, comptime format: []const u8, entry_name: []const u8) Allocator.Error!Entry {
            return .{ .container = container, .line = try std.fmt.allocPrint(allocator, "    " ++ format ++ "\n", .{ entry_name, entry_name }) };
        }
    }.of;
    return switch (kind) {
        .screen => try arena.dupe(Entry, &.{try entry(arena, "Screens", "{s}: @import(\"screens/{s}.zig\").Screen = .{{}},", name)}),
        .component => try arena.dupe(Entry, &.{try entry(arena, "Components", "pub const {s} = @import(\"components/{s}.zig\");", name)}),
        .work => try arena.dupe(Entry, &.{
            try entry(arena, "Sources", "{s}: @import(\"work/{s}.zig\").Source = .{{}},", name),
            try entry(arena, "Work", "{s}: @import(\"work/{s}.zig\").Work = .{{}},", name),
        }),
    };
}

/// `registry` with `name` listed last, but before the settings.
pub fn register(arena: Allocator, registry: []const u8, kind: Kind, name: Name) error{ NoRegistry, AlreadyRegistered, OutOfMemory }![]const u8 {
    var result = registry;
    for (try entriesFor(arena, kind, name.snake)) |entry| {
        if (std.mem.indexOf(u8, result, entry.line) != null) return error.AlreadyRegistered;
        const opening = try std.fmt.allocPrint(arena, "pub const {s} = struct {{", .{entry.container});
        const body = (std.mem.indexOf(u8, result, opening) orelse return error.NoRegistry) + opening.len;
        const end = std.mem.indexOfPos(u8, result, body, "};") orelse return error.NoRegistry;
        if (std.mem.indexOfScalar(u8, result[body..end], '\n') == null) {
            result = try std.mem.concat(arena, u8, &.{ result[0..body], "\n", entry.line, result[end..] });
            continue;
        }
        const settings = std.mem.indexOf(u8, result[body..end], "    settings: ");
        const at = if (settings) |offset| body + offset else end;
        result = try std.mem.concat(arena, u8, &.{ result[0..at], entry.line, result[at..] });
    }
    return result;
}

/// One of the template's shell files as a new app named `name` has it.
pub fn shellFile(arena: Allocator, path: []const u8, content: []const u8, name: Name) Allocator.Error![]const u8 {
    if (std.mem.eql(u8, path, "build.zig")) {
        const executable = try arena.dupe(u8, name.snake);
        std.mem.replaceScalar(u8, executable, '_', '-');
        return std.mem.replaceOwned(u8, arena, try withoutTemplateOnly(arena, content), "zui-template", executable);
    }
    if (std.mem.eql(u8, path, "src/main.zig")) return std.mem.replaceOwned(u8, arena, content, "zui template", name.title);
    var result = content;
    inline for (parts_list.parts) |part| {
        inline for (part.kinds) |kind| {
            for (try entriesFor(arena, kind, part.original)) |entry| result = try std.mem.replaceOwned(u8, arena, result, entry.line, "");
        }
    }
    if (std.mem.eql(u8, path, "src/screens.zig")) {
        return register(arena, result, .screen, .{ .snake = "home", .pascal = "Home", .title = "Home" }) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.NoRegistry, error.AlreadyRegistered => unreachable,
        };
    }
    return std.mem.replaceOwned(u8, arena, result, "struct {\n};", "struct {};");
}

/// `content` without what only the template in zui's repository needs.
fn withoutTemplateOnly(arena: Allocator, content: []const u8) Allocator.Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, content, '\n');
    var leaving_out = false;
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " ");
        if (std.mem.eql(u8, trimmed, "// scaffold:template-only")) {
            leaving_out = true;
        } else if (std.mem.eql(u8, trimmed, "// scaffold:end")) {
            leaving_out = false;
            if (line.len == trimmed.len) _ = lines.next();
        } else if (!leaving_out) {
            try result.appendSlice(arena, line);
            if (lines.peek() != null) try result.append(arena, '\n');
        }
    }
    return result.items;
}

/// The app's `build.zig.zon`, without zui when `zui_path` is null, which
/// `zig fetch --save=zui` then adds.
pub fn manifest(arena: Allocator, name: Name, id: u32, zui_path: ?[]const u8) Allocator.Error![]const u8 {
    const usable_id = std.math.clamp(id, 1, std.math.maxInt(u32) - 1);
    const fingerprint = @as(u64, std.hash.Crc32.hash(name.snake)) << 32 | usable_id;
    const dependency = if (zui_path) |path| dependency: {
        const portable_path = try arena.dupe(u8, path);
        std.mem.replaceScalar(u8, portable_path, '\\', '/');
        break :dependency try std.fmt.allocPrint(arena, ".{{\n        .zui = .{{ .path = \"{s}\" }},\n    }}", .{portable_path});
    } else ".{}";
    return std.fmt.allocPrint(arena,
        \\.{{
        \\    .name = .{s},
        \\    .version = "0.1.0",
        \\    .fingerprint = 0x{x}, // Changing this has security and trust implications.
        \\    .minimum_zig_version = "0.16.0",
        \\    .dependencies = {s},
        \\    .paths = .{{ "build.zig", "build.zig.zon", "src" }},
        \\}}
        \\
    , .{ name.snake, fingerprint, dependency });
}
