const std = @import("std");
const zui = @import("zui");

pub const PathBuffer = [zui.FileChange.Path.capacity]u8;

/// The path of `name` inside `directory` (empty at the root), joined with `/`
/// into `buffer`; null when `name` is not UTF-8 or the path is longer than
/// `FileChange.Path.capacity`.
pub fn joinedPathIfNameable(buffer: *PathBuffer, directory: []const u8, name: []const u8) ?[]const u8 {
    if (!std.unicode.utf8ValidateSlice(name)) return null;
    const separator_length: usize = if (directory.len > 0) 1 else 0;
    const path_length = directory.len + separator_length + name.len;
    if (path_length > buffer.len) return null;
    @memcpy(buffer[0..directory.len], directory);
    if (separator_length == 1) buffer[directory.len] = '/';
    @memcpy(buffer[directory.len + separator_length ..][0..name.len], name);
    return buffer[0..path_length];
}

test "a name inside a directory is joined with a forward slash" {
    var buffer: PathBuffer = undefined;
    try std.testing.expectEqualStrings("themes/dark.zon", joinedPathIfNameable(&buffer, "themes", "dark.zon").?);
}

test "a name at the root of the watch gets no separator" {
    var buffer: PathBuffer = undefined;
    try std.testing.expectEqualStrings("theme.zon", joinedPathIfNameable(&buffer, "", "theme.zon").?);
    try std.testing.expectEqualStrings("caf\u{E9}.zon", joinedPathIfNameable(&buffer, "", "caf\u{E9}.zon").?);
}

test "a name that is not UTF-8 cannot be named" {
    var buffer: PathBuffer = undefined;
    try std.testing.expectEqual(@as(?[]const u8, null), joinedPathIfNameable(&buffer, "themes", "caf\xe9.zon"));
    try std.testing.expectEqual(@as(?[]const u8, null), joinedPathIfNameable(&buffer, "", "caf\xe9.zon"));
}

test "a path that does not fit cannot be named" {
    var buffer: PathBuffer = undefined;
    try std.testing.expectEqual(@as(?[]const u8, null), joinedPathIfNameable(&buffer, "d" ** 200, "n" ** 60));
    const longest_name = "n" ** zui.FileChange.Path.capacity;
    try std.testing.expectEqualStrings(longest_name, joinedPathIfNameable(&buffer, "", longest_name).?);
    try std.testing.expectEqual(@as(?[]const u8, null), joinedPathIfNameable(&buffer, "", longest_name ++ "n"));
}
