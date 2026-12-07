const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const shm = @import("shm.zig");
const chrome = @import("chrome.zig");
const Proxy = wayland.Proxy;

pub const HostTitleBar = struct {
    pub const height = 32;
    pub const button_width = 40;
    pub const largest_scale = 3;
    const widest_pixels = 8192;
    const resize_band = 5;
    const corner_width = 12;

    pub fn Memory(comptime windows: usize) type {
        return shm.Pool(windows, widest_pixels * height * largest_scale * 4);
    }

    surface: *Proxy,
    subsurface: *Proxy,
    window_index: usize,
    drawn: ?Look = null,
    awaits_buffer_release: bool = false,
    presses: chrome.ChromePresses = .{},

    pub const Look = struct {
        width: u32,
        scale: i32,
        theme: zui.Environment.Theme,
        resizable: bool,
    };

    pub fn open(compositor: *Proxy, subcompositor: *Proxy, parent: *Proxy, window_index: usize) ?HostTitleBar {
        const surface = wayland.create(compositor, wayland.compositor_create_surface, &wayland.wl_surface_interface, wayland.wl_proxy_get_version(compositor), .{wayland.no_id}) orelse return null;
        const subsurface = wayland.create(subcompositor, wayland.subcompositor_get_subsurface, &wayland.wl_subsurface_interface, 1, .{ wayland.no_id, surface, parent }) orelse {
            wayland.destroy(surface, wayland.surface_destroy);
            return null;
        };
        const left: i32 = 0;
        const above: i32 = -height;
        wayland.send(subsurface, wayland.subsurface_set_position, .{ left, above });
        wayland.send(subsurface, wayland.subsurface_set_desync, .{});
        return .{ .surface = surface, .subsurface = subsurface, .window_index = window_index };
    }

    pub fn close(self: *HostTitleBar) void {
        wayland.destroy(self.subsurface, wayland.subsurface_destroy);
        wayland.destroy(self.surface, wayland.surface_destroy);
    }

    /// While the compositor holds every buffer, draws nothing and sets
    /// `awaits_buffer_release`.
    pub fn draw(self: *HostTitleBar, memory: anytype, look: Look) void {
        self.awaits_buffer_release = false;
        if (std.meta.eql(self.drawn, @as(?Look, look))) return;
        var scale = look.scale;
        while (scale > 1 and look.width * @as(u32, @intCast(scale)) > widest_pixels) scale -= 1;
        const scale_pixels: u32 = @intCast(scale);
        const size: [2]u32 = .{ @min(look.width * scale_pixels, widest_pixels), height * scale_pixels };
        const slot = memory.writableSlot(self.window_index) orelse {
            self.awaits_buffer_release = true;
            return;
        };
        const pixels = memory.pixels(slot, size) orelse return;
        paint(pixels, size, @floatFromInt(scale), look);
        memory.show(slot, size, self.surface, scale) catch return;
        self.drawn = look;
    }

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

const FakeCompositor = @import("compositor_testing.zig").FakeCompositor;

test "a title bar's pixels are not written while the compositor holds them, and the latest look is drawn once it releases a buffer" {
    var fake: FakeCompositor = try .open();
    defer fake.close();
    const compositor = try fake.bind(&wayland.wl_compositor_interface);
    defer wayland.wl_proxy_destroy(compositor);
    const subcompositor = try fake.bind(&wayland.wl_subcompositor_interface);
    defer wayland.wl_proxy_destroy(subcompositor);
    const wl_shm = try fake.bind(&wayland.wl_shm_interface);
    defer wayland.wl_proxy_destroy(wl_shm);
    const window_surface = wayland.create(compositor, wayland.compositor_create_surface, &wayland.wl_surface_interface, 1, .{wayland.no_id}) orelse return error.NoSurface;
    defer wayland.wl_proxy_destroy(window_surface);
    var memory = try HostTitleBar.Memory(1).init(wl_shm);
    defer memory.deinit();
    var bar = HostTitleBar.open(compositor, subcompositor, window_surface, 0) orelse return error.NoTitleBar;
    defer bar.close();

    const light: HostTitleBar.Look = .{ .width = 300, .scale = 1, .theme = .light, .resizable = true };
    var dark = light;
    dark.theme = .dark;
    bar.draw(&memory, light);
    bar.draw(&memory, dark);
    const held_pixels = std.hash.Wyhash.hash(0, memory.memory);
    var narrower = light;
    narrower.width = 250;
    var narrowest = dark;
    narrowest.width = 200;
    bar.draw(&memory, narrower);
    bar.draw(&memory, narrowest);
    try std.testing.expect(bar.awaits_buffer_release);
    try std.testing.expectEqual(held_pixels, std.hash.Wyhash.hash(0, memory.memory));
    try std.testing.expectEqual(dark, bar.drawn.?);

    const dark_slot = 1;
    const dark_pixels = memory.pixels(dark_slot, .{ dark.width, HostTitleBar.height }).?;
    const held_dark_pixels = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(dark_pixels));
    try fake.releaseBuffer(memory.buffers[0].?);
    bar.draw(&memory, narrowest);
    try std.testing.expectEqual(narrowest, bar.drawn.?);
    try std.testing.expectEqual(held_dark_pixels, std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(dark_pixels)));
}
