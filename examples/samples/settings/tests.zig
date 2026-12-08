const std = @import("std");
const zui = @import("zui");
const support = @import("support");
const App = @import("app.zig").App;
const personalities = @import("personalities.zig");
const settings_file = @import("settings.zig");

const testing = std.testing;
const Harness = support.Harness(App);
const file_name = "settings.zon";
const autosave_id: zui.Id = zui.Id.of("settings.fields").child("autosave");
const personality_id: zui.Id = zui.Id.of("settings.fields").child("personality");

fn open(harness: *Harness, directory: std.Io.Dir) !void {
    harness.* = .{ .gpa = testing.allocator, .io = testing.io };
    try harness.app.init(&harness.text, testing.io, directory, file_name);
    try harness.open();
}

fn contentsOf(directory: std.Io.Dir, buffer: []u8) ![]const u8 {
    return directory.readFile(testing.io, file_name, buffer);
}

test "the screen is legible, fits, can be hit and goes idle in every view, in each design" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var harness: Harness = undefined;
    try open(&harness, directory.dir);
    defer harness.close();
    for (std.enums.values(personalities.Personality)) |personality| {
        errdefer std.debug.print("in the {t} design\n", .{personality});
        harness.app.settings.personality = personality;
        try harness.expectGoodInEveryView();
    }
}

test "a change made with the keyboard is saved with Ctrl+S and read back from the file" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    {
        var harness: Harness = undefined;
        try open(&harness, directory.dir);
        defer harness.close();
        try testing.expect(harness.shows("Not saved yet"));

        try harness.tabTo(autosave_id);
        try harness.pressKeys(&.{.space});
        try testing.expect(!harness.app.settings.autosave);

        harness.driver.modifiers = .{ .control = true };
        try harness.pressKeys(&.{.s});
        harness.driver.modifiers = .{};
        try harness.frame(&.{});
        try testing.expect(harness.shows("Saved"));
        try testing.expect(harness.app.isSaved());

        try harness.tabTo(autosave_id);
        try harness.pressKeys(&.{.space});
        try testing.expect(harness.shows("Unsaved changes"));
    }
    var bytes: [1024]u8 = undefined;
    try testing.expect(std.mem.indexOf(u8, try contentsOf(directory.dir, &bytes), ".autosave = false") != null);

    var harness: Harness = undefined;
    try open(&harness, directory.dir);
    defer harness.close();
    try testing.expect(!harness.app.settings.autosave);
    try testing.expect(harness.shows("Saved"));
}

test "every setting survives a round trip through ZON" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    const changed: settings_file.Settings = .{
        .personality = .crisp_technical,
        .theme = .dark,
        .autosave = false,
        .autosave_minutes = 30,
        .history_entries = 650,
        .editor = .{ .font_size = 20, .tab_width = 2, .wrap_lines = false, .show_line_numbers = true },
        .sync = .{ .enabled = true, .interval_minutes = 45, .metered_networks = true },
    };
    try settings_file.save(testing.io, directory.dir, file_name, changed);
    try testing.expectEqual(changed, settings_file.load(testing.io, directory.dir, file_name).settings);
}

test "a file that is not settings is reported in the window and left untouched" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    const malformed = ".{ .autosave = maybe, .volume = 11 }\n";
    try directory.dir.writeFile(testing.io, .{ .sub_path = file_name, .data = malformed });
    var harness: Harness = undefined;
    try open(&harness, directory.dir);
    defer harness.close();

    try testing.expect(harness.app.problem != null);
    try testing.expect(harness.shows("The settings file cannot be read"));
    try testing.expect(harness.showsStartingWith("1:"));
    try harness.expectGoodInEveryView();

    try harness.click(App.defaults_id);
    try harness.click(App.save_id);
    harness.driver.modifiers = .{ .control = true };
    try harness.pressKeys(&.{.s});
    harness.driver.modifiers = .{};
    try harness.frame(&.{});
    var bytes: [128]u8 = undefined;
    try testing.expectEqualStrings(malformed, try contentsOf(directory.dir, &bytes));
    try testing.expect(harness.app.problem != null);

    try harness.click(App.replace_id);
    try harness.frame(&.{});
    try testing.expectEqual(null, harness.app.problem);
    try testing.expectEqual(harness.app.settings, settings_file.load(testing.io, directory.dir, file_name).settings);
}

test "a field the settings do not have is a mistake, told with its place in the file" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(testing.io, .{ .sub_path = file_name, .data = ".{\n    .autosave = true,\n    .volume = 11,\n}\n" });
    const loaded = settings_file.load(testing.io, directory.dir, file_name);
    var problem = loaded.problem;
    try testing.expect(std.mem.startsWith(u8, problem.text(), "3:"));
    try testing.expect(std.mem.indexOf(u8, problem.text(), "volume") != null);
}

test "a file that is not there leaves the defaults, and Save writes it" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var harness: Harness = undefined;
    try open(&harness, directory.dir);
    defer harness.close();
    try testing.expectEqual(null, harness.app.problem);
    try testing.expectEqual(settings_file.Settings{}, harness.app.settings);

    try harness.click(App.save_id);
    try harness.frame(&.{});
    try testing.expect(harness.app.isSaved());
    try testing.expectEqual(settings_file.Settings{}, settings_file.load(testing.io, directory.dir, file_name).settings);
}

test "Reload reads what another program wrote" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var harness: Harness = undefined;
    try open(&harness, directory.dir);
    defer harness.close();

    try settings_file.save(testing.io, directory.dir, file_name, .{ .autosave_minutes = 12 });
    try harness.click(App.reload_id);
    try harness.frame(&.{});
    try testing.expectEqual(12, harness.app.settings.autosave_minutes);
    try testing.expect(harness.app.isSaved());
}

test "each design draws its own look" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var harness: Harness = undefined;
    try open(&harness, directory.dir);
    defer harness.close();
    const tokens = &harness.app.appearance.tokens;

    try testing.expectEqual(zui.CornerShape.round, tokens.corner_shapes.get(.control));
    const quiet_body_size = tokens.text_styles.get(.body).size;

    try harness.tabTo(personality_id);
    try harness.pressKeys(&.{.down});
    try harness.settle();
    try testing.expectEqual(.crisp_technical, harness.app.settings.personality);
    try testing.expectEqual(zui.CornerShape.chamfer, tokens.corner_shapes.get(.control));
    try testing.expect(tokens.text_styles.get(.body).size != quiet_body_size);
}
