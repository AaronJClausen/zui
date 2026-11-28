const std = @import("std");
const builtin = @import("builtin");
const format = @import("trace_format.zig");

/// The bytes of paths each module may take on average; a module whose
/// path does not fit beside the others is left out and counted.
const path_bytes_per_module = 256;
pub const most_build_id_bytes = 64;
const most_path_bytes = 4096;

const Entry = struct {
    base: u64,
    end: u64,
    build_id: [most_build_id_bytes]u8 = undefined,
    build_id_length: u8 = 0,
    path_start: u32,
    path_length: u16,
};

/// The executables and libraries loaded, as `MODS` names them, in storage
/// made at `init`.
pub const Table = struct {
    entries: []Entry,
    paths: []u8,
    count: usize = 0,
    paths_used: usize = 0,
    /// The modules the last `read` found and could not keep.
    left_out: usize = 0,
    /// The most modules a `read` found, and the most it left out.
    most_found: usize = 0,
    most_left_out: usize = 0,

    pub fn init(gpa: std.mem.Allocator, max_modules: u16) std.mem.Allocator.Error!Table {
        const entries = try gpa.alloc(Entry, max_modules);
        errdefer gpa.free(entries);
        const paths = try gpa.alloc(u8, @as(usize, max_modules) * path_bytes_per_module);
        return .{ .entries = entries, .paths = paths };
    }

    pub fn deinit(table: *Table, gpa: std.mem.Allocator) void {
        gpa.free(table.paths);
        gpa.free(table.entries);
        table.* = undefined;
    }

    /// Reads the modules mapped executable now, from `/proc/self/maps` and each
    /// one's ELF build id; finds none off Linux.
    pub fn read(table: *Table, io: std.Io) void {
        table.count = 0;
        table.paths_used = 0;
        table.left_out = 0;
        if (builtin.os.tag != .linux) return;
        const maps = std.Io.Dir.openFileAbsolute(io, "/proc/self/maps", .{}) catch return;
        defer maps.close(io);
        var buffer: [8192]u8 = undefined;
        var reader = maps.readerStreaming(io, &buffer);
        var found: usize = 0;
        var building: ?Building = null;
        while (reader.interface.takeDelimiter('\n') catch null) |line| {
            const mapping = Mapping.parse(line) orelse continue;
            if (mapping.path.len == 0 or mapping.path[0] != '/') continue;
            if (building) |*built| {
                if (std.mem.eql(u8, built.path(), mapping.path)) {
                    built.end = @max(built.end, mapping.end);
                    built.executable = built.executable or mapping.executable;
                    continue;
                }
                found += table.keep(built);
            }
            building = Building.init(mapping);
        }
        if (building) |*built| found += table.keep(built);
        table.most_found = @max(table.most_found, found);
        table.most_left_out = @max(table.most_left_out, table.left_out);
        for (table.entries[0..table.count]) |*entry| {
            entry.build_id_length = @intCast(readBuildId(io, table.paths[entry.path_start..][0..entry.path_length], &entry.build_id).len);
        }
    }

    /// Keeps a module built from its mappings when it is executable;
    /// 1 when it was, whether it fitted or not.
    fn keep(table: *Table, built: *const Building) usize {
        if (!built.executable) return 0;
        const path = built.path();
        if (table.count == table.entries.len or table.paths.len - table.paths_used < path.len) {
            table.left_out += 1;
            return 1;
        }
        @memcpy(table.paths[table.paths_used..][0..path.len], path);
        table.entries[table.count] = .{ .base = built.start, .end = built.end, .path_start = @intCast(table.paths_used), .path_length = @intCast(path.len) };
        table.paths_used += path.len;
        table.count += 1;
        return 1;
    }

    fn moduleOf(table: *const Table, entry: *const Entry) format.Module {
        return .{ .base = entry.base, .size = entry.end - entry.base, .build_id = entry.build_id[0..entry.build_id_length], .path = table.paths[entry.path_start..][0..entry.path_length] };
    }

    pub fn payloadLength(table: *const Table) u64 {
        var length: u64 = 0;
        for (table.entries[0..table.count]) |*entry| length += table.moduleOf(entry).length();
        return length;
    }

    pub fn write(table: *const Table, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (table.entries[0..table.count]) |*entry| try table.moduleOf(entry).write(writer);
    }
};

/// The mappings of one file, consecutive in `/proc/self/maps`.
const Building = struct {
    start: u64,
    end: u64,
    executable: bool,
    path_bytes: [most_path_bytes]u8 = undefined,
    path_length: u16,

    fn init(mapping: Mapping) Building {
        var building: Building = .{ .start = mapping.start, .end = mapping.end, .executable = mapping.executable, .path_length = @intCast(@min(mapping.path.len, most_path_bytes)) };
        @memcpy(building.path_bytes[0..building.path_length], mapping.path[0..building.path_length]);
        return building;
    }

    fn path(building: *const Building) []const u8 {
        return building.path_bytes[0..building.path_length];
    }
};

/// A line of `/proc/self/maps`: `start-end perms offset device inode path`.
const Mapping = struct {
    start: u64,
    end: u64,
    executable: bool,
    path: []const u8,

    fn parse(line: []const u8) ?Mapping {
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const range = fields.next() orelse return null;
        const dash = std.mem.indexOfScalar(u8, range, '-') orelse return null;
        const permissions = fields.next() orelse return null;
        for (0..3) |_| _ = fields.next() orelse return null;
        return .{
            .start = std.fmt.parseInt(u64, range[0..dash], 16) catch return null,
            .end = std.fmt.parseInt(u64, range[dash + 1 ..], 16) catch return null,
            .executable = permissions.len >= 3 and permissions[2] == 'x',
            .path = std.mem.trim(u8, fields.rest(), " "),
        };
    }
};

/// The build id of the ELF at `path`, from the GNU note among its program
/// headers' notes, copied into `into`; empty for a file that has none or
/// cannot be read.
pub fn readBuildId(io: std.Io, path: []const u8, into: *[most_build_id_bytes]u8) []const u8 {
    const file = std.Io.Dir.openFileAbsolute(io, path, .{}) catch return "";
    defer file.close(io);
    var header: [64]u8 = undefined;
    if ((file.readPositionalAll(io, &header, 0) catch return "") < 52) return "";
    if (!std.mem.eql(u8, header[0..4], "\x7fELF") or header[5] != 1) return "";
    const wide = switch (header[4]) {
        1 => false,
        2 => true,
        else => return "",
    };
    const program_headers_at: u64 = if (wide) std.mem.readInt(u64, header[32..40], .little) else std.mem.readInt(u32, header[28..32], .little);
    const entry_size: usize = std.mem.readInt(u16, header[if (wide) 54 else 42..][0..2], .little);
    const entry_count: usize = std.mem.readInt(u16, header[if (wide) 56 else 44..][0..2], .little);
    if (entry_size < (if (wide) @as(usize, 56) else 32)) return "";
    var program_headers: [64 * 56]u8 = undefined;
    const table_bytes = @min(entry_size * entry_count, program_headers.len);
    const read = file.readPositionalAll(io, program_headers[0..table_bytes], program_headers_at) catch return "";
    var at: usize = 0;
    while (at + entry_size <= read) : (at += entry_size) {
        const program_header = program_headers[at..][0..entry_size];
        const note_segment = 4;
        if (std.mem.readInt(u32, program_header[0..4], .little) != note_segment) continue;
        const offset: u64 = if (wide) std.mem.readInt(u64, program_header[8..16], .little) else std.mem.readInt(u32, program_header[4..8], .little);
        const size: u64 = if (wide) std.mem.readInt(u64, program_header[32..40], .little) else std.mem.readInt(u32, program_header[16..20], .little);
        var notes: [1024]u8 = undefined;
        const notes_read = file.readPositionalAll(io, notes[0..@intCast(@min(size, notes.len))], offset) catch return "";
        if (buildIdIn(notes[0..notes_read])) |build_id| {
            const kept = @min(build_id.len, most_build_id_bytes);
            @memcpy(into[0..kept], build_id[0..kept]);
            return into[0..kept];
        }
    }
    return "";
}

fn buildIdIn(notes: []const u8) ?[]const u8 {
    const gnu_build_id = 3;
    var at: usize = 0;
    while (notes.len - at >= 12) {
        const name_size = std.mem.readInt(u32, notes[at..][0..4], .little);
        const description_size = std.mem.readInt(u32, notes[at + 4 ..][0..4], .little);
        const note_type = std.mem.readInt(u32, notes[at + 8 ..][0..4], .little);
        const name_at = at + 12;
        const description_at = name_at + std.mem.alignForward(usize, name_size, 4);
        const next = description_at + std.mem.alignForward(usize, description_size, 4);
        if (next > notes.len) return null;
        if (note_type == gnu_build_id and name_size == 4 and std.mem.eql(u8, notes[name_at..][0..4], "GNU\x00")) return notes[description_at..][0..description_size];
        at = next;
    }
    return null;
}
