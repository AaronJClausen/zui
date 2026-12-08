const std = @import("std");
const zui = @import("zui");
const zui_appearance = @import("zui_appearance");
const ui_types = @import("ui.zig");

const Tint = ui_types.Tint;

/// A color mixed in one window and read out in another. Both windows draw
/// the one `tint`; a change in either wakes the other through its source.
/// It points into itself, so it stays where `init` found it.
pub const App = struct {
    pub const Ui = ui_types.Ui;
    pub const Text = ui_types.Text;
    pub const max_windows = 2;
    pub const inspector_window_title = "zui windows: inspector";

    pub const inspector_toggle_id: zui.Id = .of("windows.inspector_toggle");
    pub const invert_id: zui.Id = .of("windows.invert");
    pub const reset_id: zui.Id = .of("windows.reset");
    pub const close_inspector_id: zui.Id = .of("windows.close_inspector");
    pub const red_id: zui.Id = .of("windows.red");
    pub const green_id: zui.Id = .of("windows.green");
    pub const blue_id: zui.Id = .of("windows.blue");

    const Slot = struct {
        window: ?zui.WindowId = null,
        sources: ui_types.Sources = .{},
        appearance: zui_appearance.State(ui_types.Tokens) = undefined,
        shown: Tint = .{},
        frames: u32 = 0,
    };

    tint: Tint = .{},
    wants_inspector: bool = true,
    publish_needed: bool = false,
    slots: [max_windows]Slot = @splat(.{}),
    designs: [1]zui.design.Design = undefined,

    pub fn init(app: *App, text: *ui_types.Text) !void {
        app.* = .{};
        app.designs = .{try ui_types.design(text)};
    }

    fn slotOf(app: *App, window: zui.WindowId) *Slot {
        for (&app.slots) |*slot| if (slot.window == window) return slot;
        unreachable;
    }

    /// Call once for each window the host opens, the main one included.
    pub fn windowOpened(app: *App, window: zui.WindowId) void {
        const slot = for (&app.slots) |*slot| {
            if (slot.window == null) break slot;
        } else unreachable;
        slot.* = .{ .window = window, .shown = app.tint };
        slot.appearance = .{ .designs = &app.designs };
    }

    pub fn windowClosed(app: *App, window: zui.WindowId) void {
        app.slotOf(window).window = null;
        if (window == .main) return;
        app.wants_inspector = false;
        app.publish_needed = true;
    }

    pub fn sourcesOf(app: *App, window: zui.WindowId) *ui_types.Sources {
        return &app.slotOf(window).sources;
    }

    pub fn framesDrawn(app: *App, window: zui.WindowId) u32 {
        return app.slotOf(window).frames;
    }

    /// The window the inspector is in, if it is open.
    pub fn inspector(app: *const App) ?zui.WindowId {
        for (app.slots) |slot| {
            if (slot.window) |window| if (window != .main) return window;
        }
        return null;
    }

    /// Runs between frames: wakes each window whose view of the tint is out of date.
    pub fn publishChanges(app: *App, waker: zui.Waker) void {
        if (!app.publish_needed) return;
        app.publish_needed = false;
        for (&app.slots) |*slot| {
            if (slot.window != null) waker.wakeIf(slot.sources.tint.publish(app.tint));
        }
    }

    pub fn declare(app: *App, ui: *Ui, window: zui.WindowId) void {
        const slot = app.slotOf(window);
        slot.frames += 1;
        _ = slot.appearance.follow(ui.environment());
        if (ui.source(.tint).get()) |tint| slot.shown = tint;
        const tokens = &slot.appearance.tokens;
        const widgets: ui_types.Widgets = .{ .skin = .{ .tokens = tokens } };

        ui.open(.{
            .id = .of("window"),
            .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(tokens.space(.l)), .child_gap = tokens.space(.m) },
            .decoration = .{ .background = tokens.colors.get(.idle).get(.background) },
        });
        defer ui.close();
        if (window == .main) app.declareMixer(ui, widgets, tokens) else app.declareInspector(ui, widgets, slot.shown, tokens);
    }

    fn declareMixer(app: *App, ui: *Ui, widgets: ui_types.Widgets, tokens: *const ui_types.Tokens) void {
        widgets.labelWith(ui, "Mix a color", .{ .role = .headline });
        inline for (.{ .{ "Red", red_id, "red" }, .{ "Green", green_id, "green" }, .{ "Blue", blue_id, "blue" } }) |channel| {
            widgets.label(ui, channel[0]);
            if (widgets.slider(ui, channel[1], &@field(app.tint, channel[2]), .{ .min = 0, .max = 255, .label = channel[0] })) app.publish_needed = true;
        }
        swatch(ui, tokens, app.tint);
        const label = if (app.wants_inspector) "Hide the inspector" else "Show the inspector";
        if (widgets.button(ui, inspector_toggle_id, label, .{ .variant = .secondary })) app.wants_inspector = !app.wants_inspector;
    }

    fn declareInspector(app: *App, ui: *Ui, widgets: ui_types.Widgets, tint: Tint, tokens: *const ui_types.Tokens) void {
        widgets.labelWith(ui, "Inspector", .{ .role = .headline });
        swatch(ui, tokens, tint);
        var line: [64]u8 = undefined;
        widgets.label(ui, std.fmt.bufPrint(&line, "#{X:0>2}{X:0>2}{X:0>2}", .{ tint.red, tint.green, tint.blue }) catch unreachable);
        widgets.label(ui, std.fmt.bufPrint(&line, "Red {d}, green {d}, blue {d}", .{ tint.red, tint.green, tint.blue }) catch unreachable);
        widgets.label(ui, std.fmt.bufPrint(&line, "Contrast with white {d:.1}:1", .{contrast(luminance(tint), 1)}) catch unreachable);
        widgets.label(ui, std.fmt.bufPrint(&line, "Contrast with black {d:.1}:1", .{contrast(luminance(tint), 0)}) catch unreachable);
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = tokens.space(.s) } });
        defer ui.close();
        if (widgets.button(ui, invert_id, "Invert", .{ .variant = .secondary })) {
            app.tint = .{ .red = 255 - app.tint.red, .green = 255 - app.tint.green, .blue = 255 - app.tint.blue };
            app.publish_needed = true;
        }
        if (widgets.button(ui, reset_id, "Reset", .{ .variant = .secondary })) {
            app.tint = .{};
            app.publish_needed = true;
        }
        if (widgets.button(ui, close_inspector_id, "Close", .{ .variant = .secondary })) app.wants_inspector = false;
    }
};

fn swatch(ui: *App.Ui, tokens: *const ui_types.Tokens, tint: Tint) void {
    const light = luminance(tint);
    const text_color: zui.Color = if (contrast(light, 1) > contrast(light, 0)) .rgb(0xffffff) else .rgb(0x000000);
    ui.open(.{
        .id = .of("swatch"),
        .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(96) }, .child_alignment = .{ .x = .center, .y = .center } },
        .decoration = .{
            .background = .rgb(@as(u24, tint.red) << 16 | @as(u24, tint.green) << 8 | tint.blue),
            .corner_radius = tokens.corner_radii.get(.control),
        },
    });
    defer ui.close();
    var style = tokens.text_styles.get(.body);
    style.color = text_color;
    ui.text("Sample text", style);
}

fn channelLuminance(channel: u8) f32 {
    const unit = @as(f32, @floatFromInt(channel)) / 255;
    return if (unit <= 0.04045) unit / 12.92 else std.math.pow(f32, (unit + 0.055) / 1.055, 2.4);
}

fn luminance(tint: Tint) f32 {
    return 0.2126 * channelLuminance(tint.red) + 0.7152 * channelLuminance(tint.green) + 0.0722 * channelLuminance(tint.blue);
}

fn contrast(first: f32, second: f32) f32 {
    return (@max(first, second) + 0.05) / (@min(first, second) + 0.05);
}
