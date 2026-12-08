const std = @import("std");
const zui_draw = @import("zui_draw");
const App = @import("app.zig").App;
const Harness = @import("harness.zig").Harness;

/// Draws every screen in every view into PNG files, or those whose file
/// names contain one of the words given.
pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const directory = try std.Io.Dir.cwd().createDirPathOpen(init.io, arguments[1], .{});
    defer directory.close(init.io);
    const harness = try init.gpa.create(Harness);
    defer init.gpa.destroy(harness);
    try harness.initShowing(init.gpa, init.io, .components);
    defer harness.deinit();

    var drawn: usize = 0;
    for (Harness.views) |view| {
        drawn += try draw(init, harness, directory, arguments[2..], .components, view);
        for (std.enums.values(App.ScreenName)) |screen| drawn += try draw(init, harness, directory, arguments[2..], .{ .screen = screen }, view);
    }
    if (drawn == 0) return error.NothingMatches;
    std.debug.print("drew {d} images into {s}\n", .{ drawn, arguments[1] });
}

fn draw(init: std.process.Init, harness: *Harness, directory: std.Io.Dir, words: []const [:0]const u8, shown: Harness.Shown, view: Harness.View) !usize {
    var name_storage: [256]u8 = undefined;
    const name = try std.fmt.bufPrint(&name_storage, "{s}-{s}.png", .{ if (shown == .screen) @tagName(shown.screen) else "components", view.name });
    const wanted = words.len == 0 or for (words) |word| {
        if (std.mem.indexOf(u8, name, word) != null) break true;
    } else false;
    if (!wanted) return 0;

    harness.show(shown);
    try harness.look(view);
    var renderer: zui_draw.CpuRenderer = try .init(init.gpa, &harness.text, .{ .target_size_limit = view.size });
    defer renderer.deinit(init.gpa);
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = view.size }), harness.last_frame);
    var encoded: std.Io.Writer.Allocating = .init(init.gpa);
    defer encoded.deinit();
    try zui_draw.png.write(init.gpa, &encoded.writer, .{ .width = view.size[0], .height = view.size[1], .texels = renderer.sdrTarget().texels });
    try directory.writeFile(init.io, .{ .sub_path = name, .data = encoded.written() });
    return 1;
}
