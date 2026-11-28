const std = @import("std");
const Io = std.Io;

/// `path`, absolute on the machine, under the directory that stands for its
/// root: `/` itself, or a test's directory laid out like it.
pub fn under(arena: std.mem.Allocator, root: []const u8, path: []const u8) ![]const u8 {
    return std.fs.path.join(arena, &.{ root, std.mem.trimStart(u8, path, "/") });
}

/// Reads a file whose reported size cannot be trusted, as with `/proc` and
/// `/sys`; null when it cannot be read.
pub fn readTrimmed(io: Io, arena: std.mem.Allocator, path: []const u8) ?[]const u8 {
    const file = Io.Dir.cwd().openFile(io, path, .{}) catch return null;
    defer file.close(io);
    var buffer: [4096]u8 = undefined;
    var reader = file.readerStreaming(io, &buffer);
    const contents = reader.interface.allocRemaining(arena, .limited(1024 * 1024)) catch return null;
    return std.mem.trim(u8, contents, " \t\r\n");
}

pub fn readNumber(io: Io, arena: std.mem.Allocator, path: []const u8) ?u32 {
    return std.fmt.parseInt(u32, readTrimmed(io, arena, path) orelse return null, 10) catch null;
}

pub fn readSignedNumber(io: Io, arena: std.mem.Allocator, path: []const u8) ?i64 {
    return std.fmt.parseInt(i64, readTrimmed(io, arena, path) orelse return null, 10) catch null;
}

/// The names in a directory, sorted.
pub fn entries(io: Io, arena: std.mem.Allocator, path: []const u8) ![]const []const u8 {
    var directory = try Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer directory.close(io);
    var names: std.ArrayList([]const u8) = .empty;
    var iterator = directory.iterate();
    while (try iterator.next(io)) |entry| try names.append(arena, try arena.dupe(u8, entry.name));
    std.mem.sort([]const u8, names.items, {}, lessThan);
    return names.items;
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

/// The numbers of the directories in `path` named `prefix` and a number,
/// such as each `cpu<n>` of `/sys/devices/system/cpu`, in order.
pub fn numberedEntries(io: Io, arena: std.mem.Allocator, path: []const u8, prefix: []const u8) ![]const u32 {
    const names = entries(io, arena, path) catch return &.{};
    var numbers: std.ArrayList(u32) = .empty;
    for (names) |name| {
        if (!std.mem.startsWith(u8, name, prefix)) continue;
        const number = std.fmt.parseInt(u32, name[prefix.len..], 10) catch continue;
        try numbers.append(arena, number);
    }
    std.mem.sort(u32, numbers.items, {}, std.sort.asc(u32));
    return numbers.items;
}

/// Each logical CPU's number, as `/sys/devices/system/cpu` lists them.
pub fn cores(io: Io, arena: std.mem.Allocator, root: []const u8) ![]const u32 {
    return numberedEntries(io, arena, try under(arena, root, "/sys/devices/system/cpu"), "cpu");
}

/// Writes cores as ranges, such as `cpu0-3,8,10-11`.
pub fn writeCoreRanges(writer: *Io.Writer, sorted_cores: []const u32) Io.Writer.Error!void {
    try writer.writeAll("cpu");
    var index: usize = 0;
    while (index < sorted_cores.len) {
        const first = sorted_cores[index];
        var last = first;
        while (index + 1 < sorted_cores.len and sorted_cores[index + 1] == last + 1) : (index += 1) last = sorted_cores[index + 1];
        index += 1;
        if (first != sorted_cores[0]) try writer.writeByte(',');
        if (first == last) try writer.print("{d}", .{first}) else try writer.print("{d}-{d}", .{ first, last });
    }
}
