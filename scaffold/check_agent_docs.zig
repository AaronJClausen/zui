const std = @import("std");
const Io = std.Io;

const most_description_bytes = 1024;
const skill_frontmatter_names = [_][]const u8{ "name", "description", "license", "compatibility" };

/// Where an agent working on zui itself would load what is written for
/// agents that build applications with it.
const places_that_instruct_work_on_zui = [_][]const u8{ "AGENTS.md", "CLAUDE.md", ".claude/skills", ".agents/skills" };
const directories_for_applications = [_][]const u8{ "examples/template", "plugins", "plugins/zui", "scaffold", "scaffold/app" };

/// Fails when a Zig example in the guides, the skills or a new app's
/// instructions is not code of the template, or a skill or manifest is
/// malformed.
pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const root = try Io.Dir.cwd().openDir(init.io, arguments[1], .{});
    defer root.close(init.io);
    var check: Check = .{ .io = init.io, .arena = init.arena.allocator(), .root = root };

    const sources = try check.readAll("examples/template/src", ".zig");
    for (sources) |*source| source.content = try withoutIndentation(check.arena, source.content);
    const guides = try check.readAll("plugins/zui", ".md");
    for (guides) |document| try check.examplesAreIn(document, sources);
    try check.examplesAreIn(try check.read("scaffold/app/agents.md"), sources);
    for (guides) |document| if (std.mem.endsWith(u8, document.path, "/SKILL.md")) check.skill(document);
    for ([_][]const u8{ "plugins/zui/plugin.json", "plugins/zui/.claude-plugin/plugin.json", ".claude-plugin/marketplace.json", ".agents/plugins/marketplace.json" }) |path| try check.manifestIsNamedZui(path);
    for (places_that_instruct_work_on_zui) |place| {
        for (directories_for_applications) |directory| check.isAbsent(try std.fs.path.join(check.arena, &.{ directory, place }));
    }
    for ([_][]const u8{ ".agents/skills/zui", ".claude/skills/zui" }) |path| check.isAbsent(path);
    if (check.problems != 0) std.process.exit(1);
}

const Document = struct { path: []const u8, content: []const u8 };

const Check = struct {
    io: Io,
    arena: std.mem.Allocator,
    root: Io.Dir,
    problems: usize = 0,

    fn report(check: *Check, comptime format: []const u8, arguments: anytype) void {
        std.debug.print(format ++ "\n", arguments);
        check.problems += 1;
    }

    fn read(check: *Check, path: []const u8) !Document {
        return .{ .path = path, .content = try check.root.readFileAlloc(check.io, path, check.arena, .limited(1 << 22)) };
    }

    fn readAll(check: *Check, directory_path: []const u8, extension: []const u8) ![]Document {
        const directory = try check.root.openDir(check.io, directory_path, .{ .iterate = true });
        defer directory.close(check.io);
        var documents: std.ArrayList(Document) = .empty;
        var walker = try directory.walk(check.arena);
        while (try walker.next(check.io)) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, extension)) continue;
            const path = try std.fs.path.join(check.arena, &.{ directory_path, entry.path });
            std.mem.replaceScalar(u8, path, '\\', '/');
            try documents.append(check.arena, try check.read(path));
        }
        return documents.items;
    }

    fn examplesAreIn(check: *Check, document: Document, sources: []const Document) !void {
        const opening = "```zig\n";
        var position: usize = 0;
        while (std.mem.indexOfPos(u8, document.content, position, opening)) |fence| {
            const start = fence + opening.len;
            const end = std.mem.indexOfPos(u8, document.content, start, "```") orelse document.content.len;
            position = @min(end + 3, document.content.len);
            const example = try withoutIndentation(check.arena, document.content[start..end]);
            const found = for (sources) |source| {
                if (std.mem.indexOf(u8, source.content, example) != null) break true;
            } else false;
            const line = 1 + std.mem.count(u8, document.content[0..start], "\n");
            if (!found) check.report("{s}:{d}: this example is no longer code of examples/template/src; copy it from there", .{ document.path, line });
        }
    }

    fn skill(check: *Check, document: Document) void {
        const directory = std.fs.path.basename(std.fs.path.dirname(document.path).?);
        const end = std.mem.indexOfPos(u8, document.content, 4, "\n---\n") orelse return check.report("{s}: no frontmatter", .{document.path});
        var name: []const u8 = "";
        var description: []const u8 = "";
        var lines = std.mem.splitScalar(u8, document.content[4..end], '\n');
        while (lines.next()) |line| {
            const colon = std.mem.indexOf(u8, line, ": ") orelse return check.report("{s}: \"{s}\" is not `name: value`", .{ document.path, line });
            const value = line[colon + 2 ..];
            const known = for (skill_frontmatter_names) |known_name| {
                if (std.mem.eql(u8, known_name, line[0..colon])) break true;
            } else false;
            if (!known) check.report("{s}: not every agent knows the frontmatter `{s}`", .{ document.path, line[0..colon] });
            if (std.mem.indexOf(u8, value, ": ") != null) check.report("{s}: `{s}` holds \": \", which YAML reads as another field", .{ document.path, line[0..colon] });
            if (std.mem.eql(u8, line[0..colon], "name")) name = value;
            if (std.mem.eql(u8, line[0..colon], "description")) description = value;
        }
        if (!std.mem.eql(u8, name, directory)) check.report("{s}: named `{s}`, not its directory's `{s}`", .{ document.path, name, directory });
        if (description.len == 0 or description.len > most_description_bytes) check.report("{s}: its description is {d} bytes, not 1 to {d}", .{ document.path, description.len, most_description_bytes });
        if (!std.mem.endsWith(u8, description, "Not for developing zui itself.")) check.report("{s}: its description must end \"Not for developing zui itself.\"", .{document.path});
    }

    fn manifestIsNamedZui(check: *Check, path: []const u8) !void {
        const manifest = try check.read(path);
        const parsed = std.json.parseFromSliceLeaky(struct { name: []const u8 }, check.arena, manifest.content, .{ .ignore_unknown_fields = true }) catch |err| return check.report("{s}: {t}", .{ path, err });
        if (!std.mem.eql(u8, parsed.name, "zui")) check.report("{s}: its name is `{s}`, not `zui`", .{ path, parsed.name });
    }

    fn isAbsent(check: *Check, path: []const u8) void {
        if (check.root.access(check.io, path, .{})) check.report("{s}: agents working on zui would load this; what is for applications lives in plugins/zui/ and scaffold/app/", .{path}) else |_| {}
    }
};

fn withoutIndentation(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        try result.appendSlice(arena, std.mem.trim(u8, line, " \r"));
        if (lines.peek() != null) try result.append(arena, '\n');
    }
    return result.items;
}
