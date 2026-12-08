const std = @import("std");
const zui_draw = @import("zui_draw");
const support = @import("support");
const SettingsApp = @import("settings/app.zig").App;
const FeedApp = @import("feed/app.zig").App;
const feed_tests = @import("feed/tests.zig");
const windows_tests = @import("windows/tests.zig");
const Served = @import("remote/served.zig").Served;

/// Draws each sample's screens in every view into PNG files, or those whose
/// file names contain one of the words given.
pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const directory = try std.Io.Dir.cwd().createDirPathOpen(init.io, arguments[1], .{});
    defer directory.close(init.io);
    const looks: Looks = .{ .init = init, .directory = directory, .words = arguments[2..] };
    var drawn: usize = 0;
    drawn += try looks.settings();
    drawn += try looks.feed();
    drawn += try looks.windows();
    drawn += try looks.remote();
    if (drawn == 0) return error.NothingMatches;
    std.debug.print("drew {d} images into {s}\n", .{ drawn, arguments[1] });
}

const Looks = struct {
    init: std.process.Init,
    directory: std.Io.Dir,
    words: []const [:0]const u8,

    fn settings(looks: Looks) !usize {
        var drawn: usize = 0;
        const Harness = support.Harness(SettingsApp);
        const harness = try looks.init.gpa.create(Harness);
        defer looks.init.gpa.destroy(harness);
        const scenes = [_]struct { name: []const u8, file: []const u8, personality: u1 }{
            .{ .name = "settings-quiet", .file = "", .personality = 0 },
            .{ .name = "settings-crisp", .file = "", .personality = 1 },
            .{ .name = "settings-malformed", .file = ".{ .autosave = maybe }", .personality = 0 },
        };
        for (scenes) |scene| {
            try looks.directory.writeFile(looks.init.io, .{ .sub_path = "settings-look.zon", .data = scene.file });
            if (scene.file.len == 0) try looks.directory.deleteFile(looks.init.io, "settings-look.zon");
            harness.* = .{ .gpa = looks.init.gpa, .io = looks.init.io };
            try harness.app.init(&harness.text, looks.init.io, looks.directory, "settings-look.zon");
            harness.app.settings.personality = @enumFromInt(scene.personality);
            try harness.open();
            defer harness.close();
            drawn += try looks.draw(harness, scene.name);
        }
        looks.directory.deleteFile(looks.init.io, "settings-look.zon") catch {};
        return drawn;
    }

    fn feed(looks: Looks) !usize {
        const Harness = support.Harness(FeedApp);
        const harness = try looks.init.gpa.create(Harness);
        defer looks.init.gpa.destroy(harness);
        var drawn: usize = 0;
        const names = [_][]const u8{ "feed-connecting", "feed-live", "feed-no-matches", "feed-lost" };
        for (names) |name| {
            harness.* = .{ .gpa = looks.init.gpa, .io = looks.init.io };
            try harness.app.init(&harness.text);
            try harness.open();
            defer harness.close();
            try feed_tests.stage(harness, name["feed-".len..]);
            drawn += try looks.draw(harness, name);
        }
        return drawn;
    }

    fn remote(looks: Looks) !usize {
        const Harness = support.Harness(Served);
        const harness = try looks.init.gpa.create(Harness);
        defer looks.init.gpa.destroy(harness);
        harness.* = .{ .gpa = looks.init.gpa, .io = looks.init.io };
        try harness.app.setUp(&harness.text);
        try harness.open();
        defer harness.close();
        return looks.draw(harness, "remote-served");
    }

    fn windows(looks: Looks) !usize {
        const rig = try looks.init.gpa.create(windows_tests.Rig);
        defer looks.init.gpa.destroy(rig);
        try rig.start(looks.init.gpa, looks.init.io);
        defer rig.stop();
        var drawn: usize = 0;
        const size: [2]u32 = .{ 360, 480 };
        const names = [_][]const u8{ "windows-main-narrow.png", "windows-inspector-narrow.png" };
        for (names, rig.last) |file_name, frame| {
            if (!looks.wants(file_name)) continue;
            try looks.write(&rig.text, frame, size, file_name);
            drawn += 1;
        }
        return drawn;
    }

    fn write(looks: Looks, text: anytype, frame: anytype, size: [2]u32, file_name: []const u8) !void {
        var renderer: zui_draw.CpuRenderer = try .init(looks.init.gpa, text, .{ .target_size_limit = size });
        defer renderer.deinit(looks.init.gpa);
        try renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
        var encoded: std.Io.Writer.Allocating = .init(looks.init.gpa);
        defer encoded.deinit();
        try zui_draw.png.write(looks.init.gpa, &encoded.writer, .{ .width = size[0], .height = size[1], .texels = renderer.sdrTarget().texels });
        try looks.directory.writeFile(looks.init.io, .{ .sub_path = file_name, .data = encoded.written() });
    }

    fn draw(looks: Looks, harness: anytype, name: []const u8) !usize {
        var drawn: usize = 0;
        for (support.views.all) |view| {
            var name_storage: [256]u8 = undefined;
            const file_name = try std.fmt.bufPrint(&name_storage, "{s}-{s}.png", .{ name, view.name });
            if (!looks.wants(file_name)) continue;
            try harness.look(view);
            try looks.write(&harness.text, harness.last_frame, view.size, file_name);
            drawn += 1;
        }
        return drawn;
    }

    fn wants(looks: Looks, file_name: []const u8) bool {
        if (looks.words.len == 0) return true;
        for (looks.words) |word| {
            if (std.mem.indexOf(u8, file_name, word) != null) return true;
        }
        return false;
    }
};
