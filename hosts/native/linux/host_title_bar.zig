const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const shm = @import("shm.zig");
const chrome = @import("chrome.zig");
const Proxy = wayland.Proxy;

/// A title bar the host draws above a window the compositor decorates
/// nothing of: a subsurface of the window's, with minimize, maximize and
/// close buttons, which moves the window, maximizes it on a double click,
/// opens the window menu on a secondary click and resizes it from its top
/// and side edges.
pub const HostTitleBar = struct {
    /// In surface coordinates.
    pub const height = 32;
    pub const button_width = 40;
    pub const largest_scale = 3;
    const widest_pixels = 8192;
    const resize_band = 5;
    const corner_width = 12;
    /// Two buffers for each window, so the one drawn is never the one shown.
    pub fn Memory(comptime windows: usize) type {
        return shm.Pool(2 * windows, widest_pixels * height * largest_scale * 4);
    }

    surface: *Proxy,
    subsurface: *Proxy,
    /// The first of this window's two slots in the host's `Memory`.
    first_slot: usize,
    next_slot: usize = 0,
    drawn: ?Look = null,
    presses: chrome.ChromePresses = .{},

    /// What the bar is drawn for.
    pub const Look = struct {
        /// In surface coordinates.
        width: u32,
        scale: i32,
        theme: zui.Environment.Theme,
        resizable: bool,
    };

    pub fn open(compositor: *Proxy, subcompositor: *Proxy, parent: *Proxy, first_slot: usize) ?HostTitleBar {
        const surface = wayland.create(compositor, wayland.compositor_create_surface, &wayland.wl_surface_interface, wayland.wl_proxy_get_version(compositor), .{wayland.no_id}) orelse return null;
        const subsurface = wayland.create(subcompositor, wayland.subcompositor_get_subsurface, &wayland.wl_subsurface_interface, 1, .{ wayland.no_id, surface, parent }) orelse {
            wayland.destroy(surface, wayland.surface_destroy);
            return null;
        };
        const left: i32 = 0;
        const above: i32 = -height;
        wayland.send(subsurface, wayland.subsurface_set_position, .{ left, above });
        wayland.send(subsurface, wayland.subsurface_set_desync, .{});
        return .{ .surface = surface, .subsurface = subsurface, .first_slot = first_slot };
    }

    pub fn close(self: *HostTitleBar) void {
        wayland.destroy(self.subsurface, wayland.subsurface_destroy);
        wayland.destroy(self.surface, wayland.surface_destroy);
    }

    /// Draws the bar again when `look` differs from what it was drawn for.
    pub fn draw(self: *HostTitleBar, memory: anytype, look: Look) void {
        if (std.meta.eql(self.drawn, @as(?Look, look))) return;
        var scale = look.scale;
        while (scale > 1 and look.width * @as(u32, @intCast(scale)) > widest_pixels) scale -= 1;
        const scale_pixels: u32 = @intCast(scale);
        const size: [2]u32 = .{ @min(look.width * scale_pixels, widest_pixels), height * scale_pixels };
        const slot = self.first_slot + self.next_slot;
        const pixels = memory.pixels(slot, size) orelse return;
        paint(pixels, size, @floatFromInt(scale), look);
        const buffer = memory.replaceBuffer(slot, size) orelse return;
        self.next_slot = 1 - self.next_slot;
        shm.show(self.surface, buffer, scale);
        self.drawn = look;
    }

    /// What a press at `point`, in the bar's surface coordinates, does in a
    /// bar `width` wide.
    pub fn kindAt(width: u32, resizable: bool, point: [2]f32) zui.ChromeKind {
        const right: f32 = @floatFromInt(width);
        const x = point[0];
        if (resizable) {
            if (point[1] < resize_band) {
                if (x < corner_width) return .resize_top_left;
                if (x >= right - corner_width) return .resize_top_right;
                return .resize_top;
            }
            if (x < resize_band) return .resize_left;
            if (x >= right - resize_band) return .resize_right;
        }
        const from_right = right - x;
        if (from_right <= button_width) return .close_button;
        if (resizable and from_right <= 2 * button_width) return .maximize_button;
        if (from_right <= @as(f32, if (resizable) 3 else 2) * button_width) return .minimize_button;
        return .title_bar;
    }

    /// The cursor the pointer shows over `kind`.
    pub fn cursorOver(kind: zui.ChromeKind) zui.Cursor {
        return switch (kind) {
            .resize_top, .resize_bottom => .resize_vertical,
            .resize_left, .resize_right => .resize_horizontal,
            .resize_top_left, .resize_bottom_right => .resize_nwse,
            .resize_top_right, .resize_bottom_left => .resize_nesw,
            .title_bar, .minimize_button, .maximize_button, .close_button, .client => .default,
        };
    }

    fn paint(pixels: []u32, size: [2]u32, scale: f32, look: Look) void {
        const background: u32 = if (look.theme == .dark) 0xff2b_2b2b else 0xffeb_ebeb;
        const glyph: u32 = if (look.theme == .dark) 0xffe0_e0e0 else 0xff33_3333;
        const width: f32 = @floatFromInt(look.width);
        for (0..size[1]) |row| for (0..size[0]) |column| {
            const point: [2]f32 = .{ (@as(f32, @floatFromInt(column)) + 0.5) / scale, (@as(f32, @floatFromInt(row)) + 0.5) / scale };
            const on_glyph = switch (kindAt(look.width, look.resizable, point)) {
                .close_button => onCross(point, buttonCenter(width, 0)),
                .maximize_button => onSquare(point, buttonCenter(width, 1)),
                .minimize_button => onLine(point, buttonCenter(width, if (look.resizable) 2 else 1)),
                else => false,
            };
            pixels[row * size[0] + column] = if (on_glyph) glyph else background;
        };
    }

    fn buttonCenter(width: f32, from_right: f32) [2]f32 {
        return .{ width - (from_right + 0.5) * button_width, height / 2 };
    }

    const glyph_half = 5;
    const stroke_half = 0.6;

    fn onCross(point: [2]f32, center: [2]f32) bool {
        const dx = point[0] - center[0];
        const dy = point[1] - center[1];
        if (@abs(dx) > glyph_half or @abs(dy) > glyph_half) return false;
        return @abs(dx - dy) <= stroke_half * std.math.sqrt2 or @abs(dx + dy) <= stroke_half * std.math.sqrt2;
    }

    fn onSquare(point: [2]f32, center: [2]f32) bool {
        const reach = @max(@abs(point[0] - center[0]), @abs(point[1] - center[1]));
        return @abs(reach - glyph_half) <= stroke_half;
    }

    fn onLine(point: [2]f32, center: [2]f32) bool {
        return @abs(point[0] - center[0]) <= glyph_half and @abs(point[1] - center[1]) <= stroke_half;
    }
};

test "the bar's top edge and corners resize, its buttons sit at the right, and the rest moves the window" {
    const width = 400;
    try std.testing.expectEqual(zui.ChromeKind.resize_top_left, HostTitleBar.kindAt(width, true, .{ 3, 2 }));
    try std.testing.expectEqual(zui.ChromeKind.resize_top, HostTitleBar.kindAt(width, true, .{ 200, 2 }));
    try std.testing.expectEqual(zui.ChromeKind.resize_top_right, HostTitleBar.kindAt(width, true, .{ 395, 2 }));
    try std.testing.expectEqual(zui.ChromeKind.resize_left, HostTitleBar.kindAt(width, true, .{ 2, 20 }));
    try std.testing.expectEqual(zui.ChromeKind.close_button, HostTitleBar.kindAt(width, true, .{ 380, 20 }));
    try std.testing.expectEqual(zui.ChromeKind.maximize_button, HostTitleBar.kindAt(width, true, .{ 340, 20 }));
    try std.testing.expectEqual(zui.ChromeKind.minimize_button, HostTitleBar.kindAt(width, true, .{ 300, 20 }));
    try std.testing.expectEqual(zui.ChromeKind.title_bar, HostTitleBar.kindAt(width, true, .{ 200, 20 }));
}

test "a bar that cannot resize has no edges and no maximize button" {
    try std.testing.expectEqual(zui.ChromeKind.title_bar, HostTitleBar.kindAt(400, false, .{ 200, 2 }));
    try std.testing.expectEqual(zui.ChromeKind.minimize_button, HostTitleBar.kindAt(400, false, .{ 340, 20 }));
    try std.testing.expectEqual(zui.ChromeKind.close_button, HostTitleBar.kindAt(400, false, .{ 398, 20 }));
}

test "the close button's cross is drawn in the glyph's color on the bar's background" {
    const look: HostTitleBar.Look = .{ .width = 200, .scale = 1, .theme = .light, .resizable = true };
    var pixels: [200 * HostTitleBar.height]u32 = undefined;
    HostTitleBar.paint(&pixels, .{ 200, HostTitleBar.height }, 1, look);
    const center_x = 200 - HostTitleBar.button_width / 2;
    try std.testing.expectEqual(@as(u32, 0xff33_3333), pixels[(HostTitleBar.height / 2) * 200 + center_x]);
    try std.testing.expectEqual(@as(u32, 0xffeb_ebeb), pixels[(HostTitleBar.height / 2) * 200 + 40]);
}
