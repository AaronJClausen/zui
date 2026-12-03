//! zui's test card on this host in TrueType fonts, drawn by the renderer
//! the tour is drawn by.
//!
//! ```sh
//! zig build test-card                          # interactive window, at rest
//! zig build test-card -- --scene focused       # hold one scene
//! zig build test-card -- --frames 6            # draw every scene once, then quit
//! zig build test-card -- --script              # run the script through the host's event handlers, checking each step (Linux)
//! ```

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const zui_truetype = @import("zui_truetype");
const zui_test_card = @import("zui_test_card");
const window_renderer = @import("window_renderer.zig");

const App = zui_test_card.App(.{
    .Host = zui_host.Host,
    .Renderer = window_renderer.WindowRenderer,
    .Text = zui_truetype.Text,
    .renderer_name = window_renderer.name,
    .host_name = "zui_host",
    .ScriptDriver = if (builtin.os.tag == .linux) ScriptThroughDisplayServerEvents else void,
});

/// The window is always shown, `--hidden` or not, as the sokol renderer
/// draws only into a window the compositor shows.
pub fn main(init: std.process.Init) !void {
    const options = try zui_test_card.Options.parse(try init.minimal.args.toSlice(init.arena.allocator()));
    if (options.screenshot_path != null) {
        std.log.err("this host's test card saves no screenshot", .{});
        return error.UnknownArgument;
    }
    try zui_test_card.run(App, init, .{ .title = "zui test card (zui_host, " ++ window_renderer.name ++ ")", .size = zui_test_card.window_size, .resizable = false });
}

/// The script as the compositor's or the X server's events would arrive:
/// each handed to the handler the host's listener calls for it, so the
/// host decodes it, its keys through its keymap, as it decodes theirs.
const ScriptThroughDisplayServerEvents = struct {
    pub fn deliver(_: *ScriptThroughDisplayServerEvents, host: *zui_host.Host, delivery: zui_test_card.script.Delivery) void {
        const input = delivery.input orelse return;
        switch (host.backend) {
            .wayland => |*wayland_host| deliverToWayland(wayland_host, input),
            .x11 => |*x11_host| deliverToX11(x11_host, input),
        }
    }

    fn deliverToWayland(host: *zui_host.linux.WaylandHost, input: zui_test_card.script.Input) void {
        const window = host.windowById(.main) orelse return;
        if (host.keymap == null and (input == .key or input == .text)) {
            host.useKeymap(null) catch |err| return std.log.err("a compositor without a seat sends no keymap, and the system's default would not load: {t}", .{err});
        }
        const per_unit = host.surfaceCoordinatesPerUnit(.main);
        switch (input) {
            .pointer_move => |position| {
                const at = inSurfaceCoordinates(position, per_unit);
                if (host.pointer_window == window and !host.pointer_on_title_bar) return host.onPointerMotion(at);
                host.onPointerLeave();
                host.onPointerEnter(window.surface, 0, at);
            },
            .press, .release => host.onPointerButton(zui_host.linux.keys.evdev_button_left, input == .press),
            .key => |key| {
                if (host.keyboard_window != window) {
                    host.onKeyboardLeave();
                    host.onKeyboardEnter(window.surface);
                }
                strikeOnWayland(host, key);
            },
            .text => |typed| for (typed) |character| strikeOnWayland(host, keyTyping(character)),
        }
    }

    fn strikeOnWayland(host: *zui_host.linux.WaylandHost, key: zui.Key) void {
        const evdev_code = evdevCodeOf(host, key) orelse return std.log.err("the keymap has no key {t} for the script to press", .{key});
        host.onKey(evdev_code, true);
        host.onKey(evdev_code, false);
    }

    fn deliverToX11(host: *zui_host.linux.X11Host, input: zui_test_card.script.Input) void {
        const window = host.windowById(.main) orelse return;
        const per_unit = host.surfaceCoordinatesPerUnit(.main);
        switch (input) {
            .pointer_move => |position| {
                const at = inSurfaceCoordinates(position, per_unit);
                if (host.pointer_window == window) return host.onPointerMotion(at);
                host.onPointerLeave();
                host.onPointerEnter(window, at);
            },
            .press, .release => host.onButton(primary_x_button, input == .press, host.pointer_position),
            .key => |key| {
                if (host.keyboard_window != window) host.onFocus(window, true);
                strikeOnX11(host, key);
            },
            .text => |typed| for (typed) |character| strikeOnX11(host, keyTyping(character)),
        }
    }

    const primary_x_button = 1;
    const x_keycode_offset = 8;

    fn strikeOnX11(host: *zui_host.linux.X11Host, key: zui.Key) void {
        const evdev_code = evdevCodeOf(host, key) orelse return std.log.err("the keymap has no key {t} for the script to press", .{key});
        const x_keycode: u8 = @intCast(evdev_code + x_keycode_offset);
        host.onKey(x_keycode, true);
        host.onKey(x_keycode, false);
    }

    /// The evdev code the host's keymap puts `key` at.
    fn evdevCodeOf(host: anytype, key: zui.Key) ?u32 {
        for (1..248) |evdev_code| {
            if (host.keyOf(@intCast(evdev_code)) == key) return @intCast(evdev_code);
        }
        return null;
    }

    fn keyTyping(character: u8) zui.Key {
        return switch (character) {
            'a'...'z' => @enumFromInt(@intFromEnum(zui.Key.a) + (character - 'a')),
            ' ' => .space,
            else => std.debug.panic("the script types {c}, which keyTyping does not strike", .{character}),
        };
    }

    fn inSurfaceCoordinates(position: [2]f32, per_unit: f32) [2]f32 {
        return .{ position[0] * per_unit, position[1] * per_unit };
    }
};
