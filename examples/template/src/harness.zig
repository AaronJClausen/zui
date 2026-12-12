const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_testing = @import("zui_testing");
const ui_types = @import("ui.zig");
const App = @import("app.zig").App;
const Components = @import("components.zig").Components;

const Ui = ui_types.Ui;
const Driver = zui_testing.Driver(Ui);

/// The app without a window, for tests and `zig build look`. It points into
/// itself, so it stays where `init` found it.
///
/// ```zig
/// var harness: Harness = undefined;
/// try harness.init(.settings);
/// defer harness.deinit();
/// _ = try harness.click(.of("settings.save"));
/// ```
pub const Harness = struct {
    pub const Shown = union(enum) { screen: App.ScreenName, components };

    /// A window as people have it. Every screen is checked in all of them.
    pub const View = struct {
        name: []const u8,
        size: [2]u32,
        theme: zui.Environment.Theme = .light,
        contrast: zui.Environment.Contrast = .normal,
        text_scale: f32 = 1,
    };

    pub const views = [_]View{
        .{ .name = "wide", .size = .{ 1100, 720 } },
        .{ .name = "wide-dark", .size = .{ 1100, 720 }, .theme = .dark },
        .{ .name = "wide-contrast", .size = .{ 1100, 720 }, .contrast = .high },
        .{ .name = "wide-large-text", .size = .{ 1100, 720 }, .text_scale = 2 },
        .{ .name = "half", .size = .{ 640, 720 } },
        .{ .name = "narrow", .size = .{ 360, 640 } },
        .{ .name = "narrow-dark-contrast", .size = .{ 360, 640 }, .theme = .dark, .contrast = .high },
        .{ .name = "narrow-large-text", .size = .{ 360, 640 }, .text_scale = 2 },
    };

    const most_frames_to_settle = 240;

    gpa: std.mem.Allocator,
    text: ui_types.Text,
    app: App,
    ui: Ui,
    driver: Driver,
    shown: Shown,
    last_frame: *const Ui.Frame,

    pub fn init(harness: *Harness, screen: App.ScreenName) !void {
        try harness.initShowing(std.testing.allocator, std.testing.io, .{ .screen = screen });
    }

    pub fn initShowing(harness: *Harness, gpa: std.mem.Allocator, io: std.Io, shown: Shown) !void {
        harness.gpa = gpa;
        harness.text = .{};
        try harness.app.init(&harness.text);
        harness.ui = try .init(gpa, io, &harness.text);
        errdefer harness.ui.deinit(gpa);
        harness.driver = .{ .ui = &harness.ui };
        if (Ui.has_sources) harness.driver.sources = &harness.app.sources;
        harness.show(shown);
        try harness.look(views[0]);
    }

    pub fn deinit(harness: *Harness) void {
        harness.ui.deinit(harness.gpa);
    }

    pub fn show(harness: *Harness, shown: Shown) void {
        harness.shown = shown;
        if (shown == .screen) harness.app.show(shown.screen);
    }

    pub fn look(harness: *Harness, view: View) !void {
        harness.driver.viewport = .{ @floatFromInt(view.size[0]), @floatFromInt(view.size[1]) };
        harness.last_frame = try harness.driver.frame(harness, declare, &.{
            .{ .environment = .{ .theme = view.theme } },
            .{ .environment = .{ .contrast = view.contrast } },
            .{ .environment = .{ .text_scale = view.text_scale } },
            .{ .environment = .{ .reduced_motion = true } },
        });
        try harness.settle();
    }

    /// Draws frames until the app asks for no more; one that never stops
    /// asking would drain a battery.
    pub fn settle(harness: *Harness) !void {
        for (0..most_frames_to_settle) |_| {
            harness.last_frame = try harness.driver.frame(harness, declare, &.{});
            if (harness.nextFrame() == .on_event) return;
        }
        return error.NeverIdle;
    }

    fn nextFrame(harness: *const Harness) zui.NextFrame {
        return if (Ui.has_sources) harness.ui.nextFrame(&harness.app.sources) else harness.ui.nextFrame();
    }

    pub fn click(harness: *Harness, id: zui.Id) !void {
        harness.last_frame = try harness.driver.click(harness, declare, id);
    }

    pub fn focus(harness: *Harness, id: zui.Id) !void {
        harness.last_frame = try harness.driver.focus(harness, declare, id);
    }

    pub fn typeText(harness: *Harness, text: []const u8) !void {
        harness.last_frame = try harness.driver.typeText(harness, declare, text);
    }

    /// One frame in which each source named receives what background work
    /// would have sent it.
    pub fn deliver(harness: *Harness, deliveries: Driver.OptionalDeliveries) !void {
        harness.last_frame = try harness.driver.frameDelivering(harness, declare, deliveries);
    }

    pub fn shows(harness: *const Harness, content: []const u8) bool {
        for (harness.last_frame.commands()) |command| {
            if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
        }
        return false;
    }

    pub fn audit(harness: *const Harness, room: []zui_design.Finding) zui_design.Findings {
        const appearance = &harness.app.appearance;
        return zui_design.audit(harness.last_frame, .fromTokensAt(&appearance.tokens, appearance.preferences.?.contrast), room);
    }

    fn declare(harness: *Harness, ui: *Ui) void {
        switch (harness.shown) {
            .screen => harness.app.declare(ui),
            .components => declareComponents(ui, &harness.app),
        }
    }

    fn declareComponents(ui: *Ui, app: *App) void {
        const kit = app.kitFor(ui);
        ui.open(.{ .id = .of("window"), .layout = .{ .sizing = .grow_both }, .decoration = .{ .background = kit.tokens.colors.get(.idle).get(.background) } });
        defer ui.close();
        const page = kit.page(ui, .of("components"), "Components");
        defer page.end(ui);
        inline for (@typeInfo(Components).@"struct".decls) |component| {
            kit.widgets.labelWith(ui, component.name, .{ .role = .code, .tone = .muted });
            @field(Components, component.name).preview(ui, kit);
        }
    }
};
