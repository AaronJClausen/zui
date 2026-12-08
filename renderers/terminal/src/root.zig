const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");

const cells = @import("cells.zig");
pub const scale = cells.scale;
pub const units_per_cell = cells.units_per_cell;
pub const Cell = cells.Cell;
pub const CellBuffer = cells.CellBuffer;
pub const CellRect = cells.CellRect;
pub const render = cells.render;
pub const countTextLinesCutShort = cells.countTextLinesCutShort;

const snapshot = @import("snapshot.zig");
pub const SnapshotRegion = snapshot.SnapshotRegion;
pub const writeSnapshot = snapshot.writeSnapshot;
pub const readSnapshot = snapshot.readSnapshot;
pub const ReadSnapshotError = snapshot.ReadSnapshotError;
pub const cellsLookAlike = snapshot.cellsLookAlike;
pub const writeSnapshotDifferences = snapshot.writeSnapshotDifferences;

pub const Screen = @import("screen.zig").Screen;
pub const InputDecoder = @import("input.zig").InputDecoder;
pub const Terminal = @import("terminal.zig").Terminal;
pub const panic = @import("terminal.zig").panic;
pub const restoreTerminal = @import("terminal.zig").restoreTerminal;
pub const Host = @import("host.zig").Host;
pub const HostWith = @import("host.zig").HostWith;
pub const HostOptions = @import("host.zig").HostOptions;

/// A `zui.Config` for `Renderer`: text measured in cells, and only the
/// base commands, which are all a terminal draws. Override any other field:
/// `zui.Context(zui_terminal.config(.{ .limits = .{ .max_elements = 8192 } }))`.
pub fn config(overrides: zui.Config) zui.Config {
    comptime zui.checkRenderer(Renderer);
    var result = overrides;
    result.Text = Text;
    result.commands = .initEmpty();
    result.ImageHandle = void;
    result.CustomData = void;
    result.MaterialHandle = void;
    return result;
}

/// The renderer contract for a terminal: paints each frame into its
/// screen's cells and writes what changed to the surface's output. Its
/// surface is `.terminal`, which carries the terminal's size in cells and
/// that writer. It paints in the cells the frame's record declares: its
/// scale times its zoom is cells per layout unit, and emission has snapped
/// every edge to them. `zui_app` calls `init`; on a loop of your own, call
/// it too, or let the first frame size the screen:
///
/// ```zig
/// var renderer: zui_terminal.Renderer = .{ .gpa = gpa };
/// defer renderer.deinit();
/// const frame = ui.endFrame();
/// try renderer.zuiSubmit(terminal.surface(&stdout_writer.interface), frame);
/// ui.release(frame);
/// ```
pub const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.terminal);
    /// Every glyph one cell, whatever its font: text laid out in
    /// `zui_glyphs`' cells of `units_per_cell` is drawn where it was
    /// measured.
    pub const glyph_placement: zui_glyphs.Placement = .{ .cells = units_per_cell };

    /// Holds the screen's cells, which grow when the terminal does; `init`
    /// sets it to the allocator it is started with.
    gpa: std.mem.Allocator = std.heap.page_allocator,
    screen: Screen = .{},
    /// The color of cells no command paints.
    background: zui.Color = .black,

    /// Sizes the screen to `setup.surface` from `setup.gpa`, so frames at
    /// that size allocate nothing.
    pub fn init(self: *Renderer, setup: zui.RendererSetup, text: anytype) !void {
        _ = text;
        const surface = setup.surface orelse return error.SurfaceRequired;
        if (surface.path != .cells) return error.UnsupportedSurface;
        self.gpa = setup.gpa;
        _ = try self.screen.begin(self.gpa, gridOf(surface), self.background);
    }

    pub fn deinit(self: *Renderer) void {
        self.screen.deinit(self.gpa);
    }

    pub fn zuiSubmit(self: *Renderer, surface: zui.Surface, frame: anytype) !void {
        const grid = switch (surface.path) {
            .cells => |cells_path| cells_path,
            else => return error.UnsupportedSurface,
        };
        const cells_per_unit = cellsPerUnit(frame.params);
        render(try self.screen.begin(self.gpa, gridOf(surface), self.background), cells_per_unit, frame.commands());
        self.screen.caret = if (frame.requests().text_input) |session| cellOf(session.caret, cells_per_unit) else null;
        try self.screen.present(grid.output);
    }

    fn cellOf(caret: zui.Rect, cells_per_unit: [2]f32) [2]u16 {
        return .{ std.math.lossyCast(u16, caret.x * cells_per_unit[0]), std.math.lossyCast(u16, caret.y * cells_per_unit[1]) };
    }

    fn gridOf(surface: zui.Surface) [2]u16 {
        return .{ std.math.lossyCast(u16, surface.pixel_size[0]), std.math.lossyCast(u16, surface.pixel_size[1]) };
    }
};

/// Cells per layout unit on each axis in a frame drawn from `params`.
pub fn cellsPerUnit(params: zui.FrameParams) [2]f32 {
    return .{ params.scale[0] * params.zoom, params.scale[1] * params.zoom };
}

/// The text contract of a terminal, which has one font at one size: text
/// laid out in `zui_glyphs`' cells, every code point one cell wide, plus the
/// letter spacing after it, and one cell tall.
pub const Text = struct {
    pub fn zuiMeasure(_: *Text, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return zui_glyphs.measure({}, run, key, Renderer.glyph_placement).?;
    }
};

fn measure(text: *Text, run: []const u8, size: f32, letter_spacing: f32) [2]f32 {
    return text.zuiMeasure(run, .{ .font = 0, .size = size, .letter_spacing = letter_spacing });
}

test "measurement is additive and ignores the font size" {
    var text: Text = .{};
    const one = measure(&text, "one", 16, 0);
    const space = measure(&text, " ", 16, 0);
    const two = measure(&text, "two", 40, 0);
    try std.testing.expectEqual(measure(&text, "one two", 16, 0)[0], one[0] + space[0] + two[0]);
    try std.testing.expectEqual(@as(f32, 16), two[1]);
}

test "the renderer draws the base commands only, into a terminal" {
    const Ui = zui.Context(config(.{ .limits = .{ .max_elements = 8 }, .ImageHandle = u32 }));
    try std.testing.expectEqual(5, @typeInfo(Ui.RenderCommand.Payload).@"union".fields.len);
    var text: Text = .{};
    var ui = try Ui.init(std.testing.allocator, std.testing.io, &text);
    defer ui.deinit(std.testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 32, 16 }, .scale = scale } });
    ui.text("zui", .{ .color = .white });
    const frame = ui.endFrame();
    defer ui.release(frame);

    var written: [256]u8 = undefined;
    var output: std.Io.Writer = .fixed(&written);
    var renderer: Renderer = .{ .gpa = std.testing.allocator };
    defer renderer.deinit();
    try std.testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 1, 1 } }), frame));
    try renderer.zuiSubmit(.cells(.main, 4, 1, &output), frame);
    try std.testing.expect(std.mem.indexOf(u8, output.buffered(), "zui") != null);
}

test "the renderer places the terminal's hidden cursor at the caret of the focused field, and keeps it there" {
    const Ui = zui.Context(config(.{ .limits = .{ .max_elements = 8 } }));
    var text: Text = .{};
    var ui = try Ui.init(std.testing.allocator, std.testing.io, &text);
    defer ui.deinit(std.testing.allocator);
    var written: [512]u8 = undefined;
    var output: std.Io.Writer = .fixed(&written);
    var renderer: Renderer = .{ .gpa = std.testing.allocator };
    defer renderer.deinit();
    const field: zui.Id = .of("field");

    for (0..4) |frame_number| {
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 80, 64 }, .scale = scale } });
        if (frame_number == 1) ui.requestFocus(field);
        ui.open(.{ .id = field, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(64) }, .padding = .{ .left = 24, .top = 32 } } });
        ui.box(.{ .id = field.child("caret"), .layout = .{ .sizing = .{ .width = .fixed(2), .height = .fixed(16) } } });
        ui.close();
        ui.requestTextInput(.{ .editable = field, .caret = field.child("caret") });
        const frame = ui.endFrame();
        defer ui.release(frame);

        output.end = 0;
        try renderer.zuiSubmit(.cells(.main, 10, 4, &output), frame);
        const written_frame = output.buffered();
        switch (frame_number) {
            0, 1 => try std.testing.expectEqual(@as(?[2]u16, null), renderer.screen.caret),
            2 => {
                try std.testing.expectEqual(@as(?[2]u16, .{ 3, 2 }), renderer.screen.caret);
                try std.testing.expect(std.mem.indexOf(u8, written_frame, "\x1b[3;4H\x1b[?2026l") != null);
            },
            else => {
                try std.testing.expectEqual(@as(?[2]u16, .{ 3, 2 }), renderer.screen.caret);
                try std.testing.expectEqualStrings("\x1b[?2026h\x1b[?2026l", written_frame);
            },
        }
    }
}

test "init sizes the screen to its surface from the allocator it is given, and needs a surface" {
    var discarding: std.Io.Writer.Discarding = .init(&.{});
    var renderer: Renderer = .{};
    defer renderer.deinit();
    const text: Text = .{};
    const setup: zui.RendererSetup = .{ .gpa = std.testing.allocator, .io = std.testing.io, .surface = .cells(.main, 6, 2, &discarding.writer) };
    try std.testing.expectError(error.SurfaceRequired, renderer.init(.{ .gpa = setup.gpa, .io = setup.io, .surface = null }, &text));
    try std.testing.expectError(error.UnsupportedSurface, renderer.init(.{ .gpa = setup.gpa, .io = setup.io, .surface = .offscreen(.{ .pixel_size = .{ 1, 1 } }) }, &text));
    try renderer.init(setup, &text);
    try std.testing.expectEqual(@as(usize, 12), renderer.screen.back.cells.len);
}

test "the renderer paints the cells the record declares, its zoom included" {
    try std.testing.expectEqual([2]f32{ 1.0 / 8.0, 1.0 / 16.0 }, cellsPerUnit(.{ .now = .zero, .viewport = .{ 640, 384 }, .scale = scale }));
    try std.testing.expectEqual([2]f32{ 1.0 / 4.0, 1.0 / 8.0 }, cellsPerUnit(.{ .now = .zero, .viewport = .{ 320, 192 }, .scale = scale, .zoom = 2 }));
}

test "letter spacing follows every code point, so measurement stays additive" {
    var text: Text = .{};
    try std.testing.expectEqual(@as(f32, 4 * 8), measure(&text, "café", 16, 0)[0]);
    try std.testing.expectEqual(@as(f32, 4 * 16), measure(&text, "café", 16, 8)[0]);
    try std.testing.expectEqual(measure(&text, "ab", 16, 8)[0], measure(&text, "a", 16, 8)[0] + measure(&text, "b", 16, 8)[0]);
}

test "an invalid byte measures as the one cell it is drawn in" {
    var text: Text = .{};
    try std.testing.expectEqual(@as(f32, 3 * 8), measure(&text, "a\xffb", 16, 0)[0]);
}

test {
    std.testing.refAllDecls(@This());
    _ = cells;
    _ = snapshot;
    _ = @import("screen.zig");
    _ = @import("input.zig");
    _ = @import("terminal.zig");
    _ = @import("host.zig");
    _ = @import("presentation.zig");
}
