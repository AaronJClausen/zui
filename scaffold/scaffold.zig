const std = @import("std");
const Io = std.Io;
const parts_list = @import("parts.zig");
const edits = @import("edits.zig");

const Part = parts_list.Part;
const Name = edits.Name;

const usage =
    \\usage:
    \\  new <directory> [--zui <path to a zui checkout> [--with-every-part]]
    \\  add <part> <name>
    \\  guides <directory>
    \\
;

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const tool: Tool = .{ .io = init.io, .arena = init.arena.allocator() };
    if (arguments.len < 2) return tool.fail("{s}", .{usage});
    const command = arguments[1];
    const rest = arguments[2..];
    if (std.mem.eql(u8, command, "new")) return tool.new(rest);
    if (std.mem.eql(u8, command, "add")) return tool.add(rest);
    if (std.mem.eql(u8, command, "guides") and rest.len == 1) return tool.listGuides(rest[0]);
    return tool.fail("{s}", .{usage});
}

const PendingFile = struct { path: []const u8, content: []const u8 };

const Tool = struct {
    io: Io,
    arena: std.mem.Allocator,

    fn fail(_: Tool, comptime format: []const u8, arguments: anytype) noreturn {
        std.debug.print(format ++ "\n", arguments);
        std.process.exit(1);
    }

    fn print(tool: Tool, comptime format: []const u8, arguments: anytype) !void {
        const text = try std.fmt.allocPrint(tool.arena, format, arguments);
        try Io.File.stdout().writeStreamingAll(tool.io, text);
    }

    fn nameFrom(tool: Tool, text: []const u8) Name {
        return Name.parse(tool.arena, text) catch |err| switch (err) {
            error.OutOfMemory => tool.fail("out of memory", .{}),
            error.InvalidName => tool.fail("\"{s}\" cannot be a name: use lower case letters, digits and _, starting with a letter, and no Zig keyword, as in port_calls", .{text}),
        };
    }

    fn add(tool: Tool, arguments: []const [:0]const u8) !void {
        if (arguments.len != 2) {
            try tool.print("zig build add -- <part> <name>, as in: zig build add -- browse port_calls\n\n", .{});
            for (parts_list.parts) |part| try tool.print("  {s: <10} {s}\n", .{ part.name, part.description });
            if (arguments.len != 0) std.process.exit(1);
            return;
        }
        const name = tool.nameFrom(arguments[1]);
        inline for (parts_list.parts) |part| {
            if (std.mem.eql(u8, part.name, arguments[0])) return tool.addPart(Io.Dir.cwd(), part, name);
        }
        tool.fail("there is no part \"{s}\"; zig build add lists them", .{arguments[0]});
    }

    /// Everything is read and checked before anything is written.
    fn addPart(tool: Tool, directory: Io.Dir, comptime part: Part, name: Name) !void {
        var pending: std.ArrayList(PendingFile) = .empty;
        inline for (part.kinds) |kind| {
            const path = try std.mem.concat(tool.arena, u8, &.{ kind.directory(), name.snake, ".zig" });
            if (directory.access(tool.io, path, .{})) tool.fail("{s} is already there; choose another name", .{path}) else |_| {}
            const source = @embedFile("template/" ++ comptime kind.file(part.original));
            try pending.append(tool.arena, .{ .path = path, .content = try edits.renamed(tool.arena, source, part.original, name, kind) });
        }
        inline for (part.kinds) |kind| {
            const registry_path = switch (kind) {
                .screen => "src/screens.zig",
                .work => "src/work.zig",
                .component => "src/components.zig",
            };
            const registry = directory.readFileAlloc(tool.io, registry_path, tool.arena, .limited(1 << 20)) catch |err|
                tool.fail("{s} cannot be read ({t}); run this in an app made by zui's template", .{ registry_path, err });
            const registered = edits.register(tool.arena, registry, kind, name) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.NoRegistry => tool.fail("{s} no longer has the struct a {t} is listed in, so nothing was added", .{ registry_path, kind }),
                error.AlreadyRegistered => tool.fail("{s} already lists {s}; choose another name", .{ registry_path, name.snake }),
            };
            try pending.append(tool.arena, .{ .path = registry_path, .content = registered });
        }
        for (pending.items) |file| {
            try tool.writeFile(directory, file);
            try tool.print("wrote {s}\n", .{file.path});
        }
        try tool.print("Replace its sample content, then run zig build test and zig build look -- {s}\n", .{if (part.kinds[0] == .component) "components" else name.snake});
    }

    fn new(tool: Tool, arguments: []const [:0]const u8) !void {
        const on_checkout = arguments.len >= 3 and std.mem.eql(u8, arguments[1], "--zui");
        const with_every_part = arguments.len == 4 and std.mem.eql(u8, arguments[3], "--with-every-part");
        if (arguments.len != 1 and !(on_checkout and (arguments.len == 3 or with_every_part))) tool.fail("{s}", .{usage});
        const current_directory = try std.process.currentPathAlloc(tool.io, tool.arena);
        const path = try std.fs.path.resolve(tool.arena, &.{ current_directory, arguments[0] });
        const base_name = try tool.arena.dupe(u8, std.fs.path.basename(path));
        for (base_name) |*character| character.* = if (character.* == '-') '_' else std.ascii.toLower(character.*);
        const name = tool.nameFrom(base_name);
        if (name.snake.len > 32) tool.fail("\"{s}\" is longer than the 32 characters a Zig package's name may have", .{name.snake});

        const directory = try Io.Dir.cwd().createDirPathOpen(tool.io, path, .{ .open_options = .{ .iterate = true } });
        defer directory.close(tool.io);
        var entries = directory.iterate();
        while (try entries.next(tool.io)) |entry| {
            if (!std.mem.eql(u8, entry.name, ".git")) tool.fail("{s} is not empty, so nothing was written", .{path});
        }

        const zui_path: ?[]const u8 = if (on_checkout) try std.fs.path.relative(tool.arena, current_directory, null, path, arguments[2]) else null;
        inline for (parts_list.shell_files) |file| {
            try tool.writeFile(directory, .{ .path = file, .content = try edits.shellFile(tool.arena, file, @embedFile("template/" ++ file), name) });
        }
        inline for (parts_list.app_documents) |document| {
            try tool.writeFile(directory, .{ .path = document.destination, .content = try std.mem.replaceOwned(u8, tool.arena, @embedFile(document.source), "{app}", name.title) });
        }
        const home = try Name.parse(tool.arena, "home");
        try tool.writeFile(directory, .{ .path = "src/screens/home.zig", .content = try edits.renamed(tool.arena, @embedFile("template/src/screens/blank.zig"), "blank", home, .screen) });

        var id_bytes: [4]u8 = undefined;
        tool.io.random(&id_bytes);
        try tool.writeFile(directory, .{ .path = "build.zig.zon", .content = try edits.manifest(tool.arena, name, std.mem.readInt(u32, &id_bytes, .little), zui_path) });
        if (with_every_part) inline for (parts_list.parts) |part| {
            try tool.addPart(directory, part, try Name.parse(tool.arena, "sample_" ++ part.name));
        };
        if (zui_path == null) try tool.print("Made {s}. Give it zui, then open it:\n  cd {s}\n  zig fetch --save=zui git+https://github.com/AaronJClausen/zui\n  zig build run\n", .{ name.title, path });
        if (zui_path != null) try tool.print("Made {s} on the zui at {s}:\n  cd {s}\n  zig build run\n", .{ name.title, arguments[2], path });
    }

    fn writeFile(tool: Tool, directory: Io.Dir, file: PendingFile) !void {
        if (std.fs.path.dirname(file.path)) |parent| try directory.createDirPath(tool.io, parent);
        try directory.writeFile(tool.io, .{ .sub_path = file.path, .data = file.content });
    }

    fn listGuides(tool: Tool, path: []const u8) !void {
        const directory = try Io.Dir.cwd().openDir(tool.io, path, .{ .iterate = true });
        defer directory.close(tool.io);
        var entries = directory.iterate();
        while (try entries.next(tool.io)) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".md")) continue;
            const content = try directory.readFileAlloc(tool.io, entry.name, tool.arena, .limited(1 << 20));
            const first_line = content[0 .. std.mem.indexOfScalar(u8, content, '\n') orelse content.len];
            try tool.print("{s}/{s}: {s}\n", .{ path, entry.name, std.mem.trimStart(u8, first_line, "# ") });
        }
    }
};
