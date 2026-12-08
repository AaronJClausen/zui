const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const Proxy = wayland.Proxy;

pub const ChromeSnapshot = struct {
    pub const capacity = 256;

    regions: [capacity]SurfaceRegion = undefined,
    count: usize = 0,
    dropped: usize = 0,

    pub const SurfaceRegion = struct {
        left: f32,
        top: f32,
        right: f32,
        bottom: f32,
        kind: zui.ChromeKind,

        fn contains(self: SurfaceRegion, point: [2]f32) bool {
            return point[0] >= self.left and point[0] < self.right and point[1] >= self.top and point[1] < self.bottom;
        }
    };

    /// Copies `regions`, which are valid only during the call.
    pub fn publish(self: *ChromeSnapshot, regions: []const zui.ChromeRegion, surface_coordinates_per_unit: f32) void {
        const kept = @min(regions.len, capacity);
        for (regions[0..kept], self.regions[0..kept]) |region, *in_surface| {
            const bounds = region.bounds;
            in_surface.* = .{
                .left = bounds.x * surface_coordinates_per_unit,
                .top = bounds.y * surface_coordinates_per_unit,
                .right = (bounds.x + bounds.width) * surface_coordinates_per_unit,
                .bottom = (bounds.y + bounds.height) * surface_coordinates_per_unit,
                .kind = region.kind,
            };
        }
        self.count = kept;
        self.dropped = regions.len - kept;
    }

    pub fn kindAt(self: *const ChromeSnapshot, point: [2]f32) ?zui.ChromeKind {
        var index = self.count;
        while (index > 0) {
            index -= 1;
            if (self.regions[index].contains(point)) return self.regions[index].kind;
        }
        return null;
    }

    pub fn windowManagerKindAt(self: *const ChromeSnapshot, resizable: bool, point: [2]f32) ?zui.ChromeKind {
        const kind = self.kindAt(point) orelse return null;
        if (!resizable and isResizeKind(kind)) return null;
        return if (kind == .client) null else kind;
    }

    pub fn clear(self: *ChromeSnapshot) void {
        self.count = 0;
        self.dropped = 0;
    }
};

pub fn isResizeKind(kind: zui.ChromeKind) bool {
    return switch (kind) {
        .resize_top, .resize_bottom, .resize_left, .resize_right, .resize_top_left, .resize_top_right, .resize_bottom_left, .resize_bottom_right => true,
        .title_bar, .minimize_button, .maximize_button, .close_button, .client => false,
    };
}

pub const ChromeGesture = union(enum) {
    move,
    resize: zui.ChromeKind,
    show_window_menu: [2]f32,
    toggle_maximized,
};

pub const ChromePresses = struct {
    pressed_caption_button: ?zui.ChromeKind = null,
    handed_buttons: std.EnumSet(zui.Button) = .initEmpty(),
    last_title_bar_press_at: ?zui.Instant = null,
    /// Between presses, because the host sees no release of a press handed to
    /// the window manager.
    double_click_seconds: f32 = (zui.Environment{}).double_click_seconds,

    pub const Press = union(enum) {
        reaches_zui,
        handed_to_window_manager: ChromeGesture,
    };

    pub const Release = union(enum) {
        reaches_zui,
        swallowed,
        /// The caption button to work, or null when the release is not on it.
        cancels_press: ?zui.ChromeKind,
    };

    pub fn press(self: *ChromePresses, button: zui.Button, kind_at_point: ?zui.ChromeKind, point: [2]f32, at: zui.Instant) Press {
        self.handed_buttons.remove(button);
        const kind = kind_at_point orelse return .reaches_zui;
        switch (button) {
            .primary => switch (kind) {
                .title_bar => {
                    if (self.last_title_bar_press_at) |last| if (at.isBefore(last.addSeconds(self.double_click_seconds))) {
                        self.last_title_bar_press_at = null;
                        return self.handed(button, .toggle_maximized);
                    };
                    self.last_title_bar_press_at = at;
                    return self.handed(button, .move);
                },
                .minimize_button, .maximize_button, .close_button => {
                    self.pressed_caption_button = kind;
                    return .reaches_zui;
                },
                else => return self.handed(button, .{ .resize = kind }),
            },
            .secondary => if (kind == .title_bar) return self.handed(button, .{ .show_window_menu = point }),
            .middle, .back, .forward, _ => {},
        }
        return .reaches_zui;
    }

    pub fn release(self: *ChromePresses, button: zui.Button, kind_at_point: ?zui.ChromeKind) Release {
        if (self.handed_buttons.contains(button)) {
            self.handed_buttons.remove(button);
            return .swallowed;
        }
        if (button != .primary) return .reaches_zui;
        const pressed = self.pressed_caption_button orelse return .reaches_zui;
        self.pressed_caption_button = null;
        return .{ .cancels_press = if (kind_at_point == pressed) pressed else null };
    }

    pub fn onPointerLeave(self: *ChromePresses) bool {
        const cancelled = self.pressed_caption_button != null;
        self.pressed_caption_button = null;
        return cancelled;
    }

    /// A press handed to the window manager may end without a release the
    /// window sees.
    pub fn onPointerEnter(self: *ChromePresses) void {
        self.handed_buttons = .initEmpty();
    }

    pub fn forget(self: *ChromePresses) void {
        self.* = .{ .double_click_seconds = self.double_click_seconds };
    }

    fn handed(self: *ChromePresses, button: zui.Button, gesture: ChromeGesture) Press {
        self.handed_buttons.insert(button);
        return .{ .handed_to_window_manager = gesture };
    }
};

pub const DecorationMode = enum(u32) {
    client_side = 1,
    server_side = 2,
    _,
};

pub const ResizeEdge = enum(u32) {
    top = 1,
    bottom = 2,
    left = 4,
    top_left = 5,
    bottom_left = 6,
    right = 8,
    top_right = 9,
    bottom_right = 10,

    pub fn of(kind: zui.ChromeKind) ?ResizeEdge {
        return switch (kind) {
            .resize_top => .top,
            .resize_bottom => .bottom,
            .resize_left => .left,
            .resize_right => .right,
            .resize_top_left => .top_left,
            .resize_top_right => .top_right,
            .resize_bottom_left => .bottom_left,
            .resize_bottom_right => .bottom_right,
            .title_bar, .minimize_button, .maximize_button, .close_button, .client => null,
        };
    }
};

pub const WindowManagerRequest = union(enum) {
    move: u32,
    resize: struct { serial: u32, edge: ResizeEdge },
    show_window_menu: struct { serial: u32, position: [2]i32 },
    set_maximized,
    unset_maximized,
    set_minimized,
};

pub const WindowManager = struct {
    toplevel: ?*Proxy,
    seat: ?*Proxy,
};

pub const WindowChrome = struct {
    asked_for_custom: bool = false,
    resizable: bool = true,
    decoration: ?*Proxy = null,
    decoration_mode: ?DecorationMode = null,
    snapshot: ChromeSnapshot = .{},
    maximized: bool = false,
    fullscreen: bool = false,
    /// Applied by the `xdg_surface.configure` that follows.
    configured_maximized: bool = false,
    configured_fullscreen: bool = false,
    presses: ChromePresses = .{},
    last_request: ?WindowManagerRequest = null,
    requests_sent: u32 = 0,

    pub const Press = enum { reaches_zui, handed_to_window_manager };
    pub const Release = ChromePresses.Release;

    pub fn isCustom(self: *const WindowChrome) bool {
        return self.asked_for_custom and self.decoration_mode != .server_side;
    }

    /// Call before the toplevel's first commit.
    pub fn decorate(self: *WindowChrome, manager: *Proxy, toplevel: *Proxy) ?*Proxy {
        const decoration = wayland.create(manager, wayland.decoration_manager_get_toplevel_decoration, &wayland.toplevel_decoration_interface, 1, .{ wayland.no_id, toplevel }) orelse return null;
        self.decoration = decoration;
        const mode: DecorationMode = if (self.asked_for_custom) .client_side else .server_side;
        wayland.send(decoration, wayland.toplevel_decoration_set_mode, .{@intFromEnum(mode)});
        return decoration;
    }

    pub fn deinit(self: *WindowChrome) void {
        if (self.decoration) |decoration| wayland.destroy(decoration, wayland.toplevel_decoration_destroy);
        self.decoration = null;
    }

    pub fn onDecorationMode(self: *WindowChrome, mode: DecorationMode) void {
        self.decoration_mode = mode;
        if (!self.isCustom()) {
            self.snapshot.clear();
            self.presses.forget();
        }
    }

    pub fn publish(self: *WindowChrome, regions: []const zui.ChromeRegion, surface_coordinates_per_unit: f32) void {
        if (!self.isCustom()) return;
        self.snapshot.publish(regions, surface_coordinates_per_unit);
    }

    pub fn kindAt(self: *const WindowChrome, point: [2]f32) ?zui.ChromeKind {
        if (!self.isCustom()) return null;
        return self.snapshot.windowManagerKindAt(self.resizable, point);
    }

    pub fn press(self: *WindowChrome, button: zui.Button, point: [2]f32, serial: u32, at: zui.Instant, window_manager: WindowManager) Press {
        const gesture = switch (self.presses.press(button, self.kindAt(point), point, at)) {
            .reaches_zui => return .reaches_zui,
            .handed_to_window_manager => |gesture| gesture,
        };
        self.workGesture(gesture, serial, window_manager);
        return .handed_to_window_manager;
    }

    pub fn workGesture(self: *WindowChrome, gesture: ChromeGesture, serial: u32, window_manager: WindowManager) void {
        switch (gesture) {
            .move => self.request(window_manager, .{ .move = serial }),
            .resize => |kind| self.request(window_manager, .{ .resize = .{ .serial = serial, .edge = ResizeEdge.of(kind).? } }),
            .show_window_menu => |menu_point| self.request(window_manager, .{ .show_window_menu = .{ .serial = serial, .position = .{ surfaceLocal(menu_point[0]), surfaceLocal(menu_point[1]) } } }),
            .toggle_maximized => self.toggleMaximized(window_manager),
        }
    }

    pub fn release(self: *WindowChrome, button: zui.Button, point: [2]f32) Release {
        return self.presses.release(button, self.kindAt(point));
    }

    pub fn onPointerLeave(self: *WindowChrome) bool {
        return self.presses.onPointerLeave();
    }

    pub fn onPointerEnter(self: *WindowChrome) void {
        self.presses.onPointerEnter();
    }

    pub fn toggleMaximized(self: *WindowChrome, window_manager: WindowManager) void {
        self.request(window_manager, if (self.maximized) .unset_maximized else .set_maximized);
    }

    pub fn minimize(self: *WindowChrome, window_manager: WindowManager) void {
        self.request(window_manager, .set_minimized);
    }

    pub fn applyConfigure(self: *WindowChrome) bool {
        if (self.maximized == self.configured_maximized and self.fullscreen == self.configured_fullscreen) return false;
        self.maximized = self.configured_maximized;
        self.fullscreen = self.configured_fullscreen;
        return true;
    }

    fn request(self: *WindowChrome, window_manager: WindowManager, sent: WindowManagerRequest) void {
        self.last_request = sent;
        self.requests_sent += 1;
        const toplevel = window_manager.toplevel orelse return;
        switch (sent) {
            .set_maximized => wayland.send(toplevel, wayland.xdg_toplevel_set_maximized, .{}),
            .unset_maximized => wayland.send(toplevel, wayland.xdg_toplevel_unset_maximized, .{}),
            .set_minimized => wayland.send(toplevel, wayland.xdg_toplevel_set_minimized, .{}),
            .move => |serial| if (window_manager.seat) |seat| wayland.send(toplevel, wayland.xdg_toplevel_move, .{ seat, serial }),
            .resize => |resize| if (window_manager.seat) |seat| wayland.send(toplevel, wayland.xdg_toplevel_resize, .{ seat, resize.serial, @intFromEnum(resize.edge) }),
            .show_window_menu => |menu| if (window_manager.seat) |seat| wayland.send(toplevel, wayland.xdg_toplevel_show_window_menu, .{ seat, menu.serial, menu.position[0], menu.position[1] }),
        }
    }

    fn surfaceLocal(coordinate: f32) i32 {
        const farthest = 1 << 30;
        return @intFromFloat(std.math.clamp(@floor(coordinate), -farthest, farthest));
    }
};

pub const ToplevelState = enum(u32) { maximized = 1, fullscreen = 2, suspended = 9 };

pub fn statesHold(states: []const u32, state: ToplevelState) bool {
    return std.mem.indexOfScalar(u32, states, @intFromEnum(state)) != null;
}

const no_window_manager: WindowManager = .{ .toplevel = null, .seat = null };

fn customChrome() WindowChrome {
    var chrome: WindowChrome = .{ .asked_for_custom = true };
    const title_bar: zui.ChromeRegion = .{ .id = 1, .bounds = .{ .width = 400, .height = 32 }, .kind = .title_bar };
    const search: zui.ChromeRegion = .{ .id = 2, .bounds = .{ .x = 100, .y = 4, .width = 120, .height = 24 }, .kind = .client };
    const close: zui.ChromeRegion = .{ .id = 3, .bounds = .{ .x = 360, .width = 40, .height = 32 }, .kind = .close_button };
    chrome.publish(&.{ title_bar, search, close }, 2);
    return chrome;
}

test "the region on top is the last one holding the point, and what does not fit is counted" {
    var chrome = customChrome();
    try std.testing.expectEqual(zui.ChromeKind.title_bar, chrome.kindAt(.{ 10, 10 }).?);
    try std.testing.expectEqual(@as(?zui.ChromeKind, null), chrome.kindAt(.{ 250, 20 }));
    try std.testing.expectEqual(zui.ChromeKind.close_button, chrome.kindAt(.{ 790, 20 }).?);
    try std.testing.expectEqual(zui.ChromeKind.title_bar, chrome.kindAt(.{ 450, 20 }).?);
    try std.testing.expectEqual(@as(?zui.ChromeKind, null), chrome.kindAt(.{ 10, 64 }));

    var many: [ChromeSnapshot.capacity + 3]zui.ChromeRegion = @splat(.{ .id = 1, .bounds = .{ .width = 1, .height = 1 }, .kind = .title_bar });
    chrome.publish(&many, 1);
    try std.testing.expectEqual(@as(usize, ChromeSnapshot.capacity), chrome.snapshot.count);
    try std.testing.expectEqual(@as(usize, 3), chrome.snapshot.dropped);
}

test "a caption button released off itself cancels the press and works nothing" {
    var chrome = customChrome();
    try std.testing.expectEqual(WindowChrome.Press.reaches_zui, chrome.press(.primary, .{ 790, 20 }, 7, .zero, no_window_manager));
    try std.testing.expectEqual(WindowChrome.Release{ .cancels_press = null }, chrome.release(.primary, .{ 10, 10 }));
    try std.testing.expectEqual(@as(u32, 0), chrome.requests_sent);
}

test "a compositor that insists on its own decorations takes the chrome back" {
    var chrome = customChrome();
    chrome.onDecorationMode(.server_side);
    try std.testing.expect(!chrome.isCustom());
    try std.testing.expectEqual(@as(?zui.ChromeKind, null), chrome.kindAt(.{ 10, 10 }));
    try std.testing.expectEqual(WindowChrome.Press.reaches_zui, chrome.press(.primary, .{ 10, 10 }, 7, .zero, no_window_manager));
}

test "the maximized state is found among a configure's states" {
    try std.testing.expect(statesHold(&.{ 4, 1 }, .maximized));
    try std.testing.expect(!statesHold(&.{ 4, 5 }, .maximized));
    try std.testing.expect(!statesHold(&.{}, .maximized));
}

test "the title bar's second press within the double click's time toggles maximize, and a third starts again with a move" {
    var presses: ChromePresses = .{ .double_click_seconds = 0.5 };
    const at: zui.Instant = .zero;
    try std.testing.expectEqual(ChromePresses.Press{ .handed_to_window_manager = .move }, presses.press(.primary, .title_bar, .{ 1, 1 }, at));
    try std.testing.expectEqual(ChromePresses.Release.swallowed, presses.release(.primary, null));
    try std.testing.expectEqual(ChromePresses.Press{ .handed_to_window_manager = .toggle_maximized }, presses.press(.primary, .title_bar, .{ 1, 1 }, at.addSeconds(0.4)));
    try std.testing.expectEqual(ChromePresses.Press{ .handed_to_window_manager = .move }, presses.press(.primary, .title_bar, .{ 1, 1 }, at.addSeconds(0.5)));
    const late = at.addSeconds(0.5 + presses.double_click_seconds);
    try std.testing.expectEqual(ChromePresses.Press{ .handed_to_window_manager = .move }, presses.press(.primary, .title_bar, .{ 1, 1 }, late));
}
