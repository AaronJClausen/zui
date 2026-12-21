const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_draw = @import("zui_draw");
const App = @import("app.zig").App;
const Harness = @import("harness.zig").Harness;
const Kit = @import("kit.zig").Kit;
const Ui = @import("ui.zig").Ui;

const testing = std.testing;

fn expectGoodInEveryView(shown: Harness.Shown) !void {
    var harness: Harness = undefined;
    try harness.initShowing(testing.allocator, testing.io, shown);
    defer harness.deinit();
    for (Harness.views) |view| {
        errdefer std.debug.print("in the {s} view of {any}\n", .{ view.name, shown });
        try harness.look(view);
        try testing.expectEqual(null, harness.last_frame.sweep());
        try testing.expectEqual(0, harness.last_frame.diagnostics.missing_icons);
        var room: [16]zui_design.Finding = undefined;
        const findings = harness.audit(&room);
        for (findings.slice()) |finding| {
            const rect = if (finding.element) |element| harness.last_frame.inspect(@intCast(element)).rect else null;
            std.debug.print("{t} at {any}: {any}\n", .{ finding.check(), rect, finding.measured });
        }
        try testing.expect(findings.isEmpty());
    }
}

test "every screen is legible, fits, can be hit and goes idle in every view" {
    for (std.enums.values(App.ScreenName)) |screen| try expectGoodInEveryView(.{ .screen = screen });
}

test "every component is legible, fits, can be hit and goes idle in every view" {
    try expectGoodInEveryView(.components);
}

test "a view passes when compared with its own look, and fails a changed one, naming the area changed" {
    var harness: Harness = undefined;
    try harness.init(.settings);
    defer harness.deinit();
    const view = Harness.views[0];
    const areas = [_]Harness.ReferenceArea{
        .{ .name = "page", .id = .of("settings") },
        .{ .name = "appearance", .id = .of("settings.appearance") },
    };
    var own_look: std.Io.Writer.Allocating = .init(testing.allocator);
    defer own_look.deinit();
    try harness.writeLook(view, &own_look.writer);
    try harness.expectLooksLike(view, own_look.written(), &areas, "settings-wide-itself", 0);

    const changed = try zui_draw.png.read(testing.allocator, own_look.written());
    defer changed.deinit(testing.allocator);
    const appearance = harness.last_frame.rectOf(.of("settings.appearance")).?;
    const left: usize = @intFromFloat(appearance.x);
    const top: usize = @intFromFloat(appearance.y);
    for (top..top + 24) |y| for (left..left + 24) |x| {
        const texel = &changed.texels[y * view.size[0] + x];
        texel.* = .{ 255 - texel[0], 255 - texel[1], 255 - texel[2], 255 };
    };
    var changed_look: std.Io.Writer.Allocating = .init(testing.allocator);
    defer changed_look.deinit();
    try zui_draw.png.write(testing.allocator, &changed_look.writer, changed.pixels());

    const comparison = try harness.compareWithReference(view, changed_look.written(), &areas, "settings-wide-changed");
    try testing.expectEqualStrings("appearance", comparison.worstBeyond(0).?.name);
    try testing.expect(comparison.worstBeyond(0).?.largest > 100);
}

/// Draws what a thread of the app's own would, at its own rate: video, a
/// game's view or a live plot. Here, red on the left half and blue on the
/// right.
const Painter = struct {
    const red: [4]u8 = .{ 200, 40, 40, 255 };
    const blue: [4]u8 = .{ 40, 40, 200, 255 };

    fn drawFrame(_: *Painter, frame: zui.StreamFrame, placement: zui.StreamPlacement, _: zui.Instant) [2]u32 {
        const pixels = frame.pixels;
        const width = @min(placement.pixel_size[0], pixels.stride / 4);
        const height = @min(placement.pixel_size[1], pixels.bytes.len / pixels.stride);
        for (0..height) |y| {
            const row = std.mem.bytesAsSlice([4]u8, pixels.bytes[y * pixels.stride ..][0 .. width * 4]);
            for (row, 0..) |*texel, x| texel.* = if (x < width / 2) red else blue;
        }
        return .{ width, @intCast(height) };
    }
};

const PictureScreen = struct {
    stream: zui.StreamHandle,

    const picture: zui.Id = .of("picture");

    fn declare(context: *anyopaque, ui: *Ui, kit: Kit) void {
        const screen: *PictureScreen = @ptrCast(@alignCast(context));
        const page = kit.page(ui, .of("pictures"), "Picture");
        defer page.end(ui);
        ui.stream(.{ .handle = screen.stream }, .{ .id = picture, .layout = .{ .sizing = .{ .width = .fixed(320), .height = .fixed(180) } } });
    }
};

test "a screen with a stream shows what its producer drew, the same each time" {
    const view = Harness.views[0];
    var first: ?[]const [4]u8 = null;
    defer if (first) |texels| testing.allocator.free(texels);
    for (0..2) |_| {
        var harness: Harness = undefined;
        try harness.initShowing(testing.allocator, testing.io, .components);
        defer harness.deinit();
        var painter: Painter = .{};
        var screen: PictureScreen = .{ .stream = try harness.makeStream(.{ .producer = .cpu, .max_pixel_size = .{ 640, 360 } }, &painter, Painter.drawFrame) };
        harness.show(.{ .own = .{ .context = &screen, .declareFn = PictureScreen.declare } });
        const drawn = try harness.draw(view);

        const rect = harness.last_frame.rectOf(PictureScreen.picture).?;
        const middle: usize = @intFromFloat(rect.y + rect.height / 2);
        const leading: usize = @intFromFloat(rect.x + rect.width / 4);
        const trailing: usize = @intFromFloat(rect.x + rect.width * 3 / 4);
        try testing.expectEqual(Painter.red, drawn[middle * view.size[0] + leading]);
        try testing.expectEqual(Painter.blue, drawn[middle * view.size[0] + trailing]);
        if (first) |texels| try testing.expectEqualSlices([4]u8, texels, drawn) else first = try testing.allocator.dupe([4]u8, drawn);
    }
}
