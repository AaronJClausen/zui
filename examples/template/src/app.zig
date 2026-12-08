const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const design = @import("design.zig");
const kit_types = @import("kit.zig");
const ui_types = @import("ui.zig");
const Screens = @import("screens.zig").Screens;
const work_types = @import("work.zig");

const Ui = ui_types.Ui;
const Kit = kit_types.Kit;

/// The app's state, kept across frames, and the shell around its screens.
/// It points into itself, so it stays where `init` found it.
pub const App = struct {
    pub const ScreenName = std.meta.FieldEnum(Screens);
    const screen_fields = @typeInfo(Screens).@"struct".fields;

    screens: Screens,
    shown: usize,
    sources: work_types.Sources,
    work: work_types.Work,
    running_work: std.Io.Group,
    designs: [1]zui.design.Design,
    appearance: kit_types.Appearance,
    environment_change: ?zui.EnvironmentChange,
    notice_storage: [4]zui_widgets.ToastEntry,
    notices: zui_widgets.ToastQueue,

    pub fn init(app: *App, text: *ui_types.Text) !void {
        app.* = .{
            .screens = .{},
            .shown = 0,
            .sources = .{},
            .work = .{},
            .running_work = .init,
            .designs = .{try design.load(text)},
            .appearance = .{ .designs = &app.designs },
            .environment_change = null,
            .notice_storage = undefined,
            .notices = .init(&app.notice_storage),
        };
        inline for (screen_fields) |field| {
            if (@hasDecl(field.type, "init")) @field(app.screens, field.name).init();
        }
    }

    pub fn deinit(app: *App, io: std.Io) void {
        app.running_work.cancel(io);
    }

    pub fn show(app: *App, screen: ScreenName) void {
        app.shown = @intFromEnum(screen);
    }

    /// Runs between frames, where work may start.
    pub fn startWork(app: *App, io: std.Io, waker: zui.Waker) void {
        inline for (@typeInfo(work_types.Work).@"struct".fields) |field| {
            @field(app.work, field.name).start(&@field(app.sources, field.name), &app.running_work, io, waker);
        }
    }

    pub fn declare(app: *App, ui: *Ui) void {
        var kit = app.kitFor(ui);
        const navigation: Navigation = .fitting(ui.viewport(), kit.text_scale);
        kit.room = navigation.roomBeside(ui.viewport());

        ui.open(.{
            .id = .of("window"),
            .layout = .{ .direction = if (navigation == .sidebar) .left_to_right else .top_to_bottom, .sizing = .grow_both },
            .decoration = .{ .background = kit.tokens.colors.get(.idle).get(.background) },
        });
        defer ui.close();
        if (screen_fields.len > 1) app.declareNavigation(ui, kit, navigation);
        inline for (screen_fields, 0..) |field, index| {
            if (app.shown == index) @field(app.screens, field.name).declare(ui, kit);
        }
        _ = kit.widgets.toasts(ui, .of("notices"), &app.notices);
    }

    /// A kit with the whole window's room, in the look the user and the
    /// system ask for this frame.
    pub fn kitFor(app: *App, ui: *Ui) Kit {
        if (app.appearance.follow(ui.environment()).pass_on) |change| app.environment_change = change;
        return .{
            .widgets = .{ .skin = .{ .tokens = &app.appearance.tokens } },
            .tokens = &app.appearance.tokens,
            .appearance = &app.appearance,
            .work = &app.work,
            .notices = &app.notices,
            .room = ui.viewport(),
            .text_scale = app.appearance.preferences.?.text_scale * app.appearance.factors().text_size.factor(),
        };
    }

    /// The one place that decides how the navigation is arranged.
    const Navigation = union(enum) {
        none,
        sidebar: f32,
        menu,

        fn fitting(viewport: [2]f32, text_scale: f32) Navigation {
            if (screen_fields.len <= 1) return .none;
            return if (viewport[0] >= 720 * text_scale) .{ .sidebar = 200 * text_scale } else .menu;
        }

        fn roomBeside(navigation: Navigation, viewport: [2]f32) [2]f32 {
            return .{ if (navigation == .sidebar) viewport[0] - navigation.sidebar else viewport[0], viewport[1] };
        }
    };

    const titles: [screen_fields.len][]const u8 = titles: {
        var listed: [screen_fields.len][]const u8 = undefined;
        for (screen_fields, &listed) |field, *title| title.* = field.type.title;
        break :titles listed;
    };

    const places: [screen_fields.len]zui_widgets.NavigationItem = places: {
        var listed: [screen_fields.len]zui_widgets.NavigationItem = undefined;
        for (titles, &listed) |title, *place| place.* = .{ .label = title };
        break :places listed;
    };

    fn declareNavigation(app: *App, ui: *Ui, kit: Kit, navigation: Navigation) void {
        const tokens = kit.tokens;
        ui.open(.{
            .id = .of("navigation"),
            .layout = .{
                .direction = .top_to_bottom,
                .sizing = if (navigation == .sidebar) .{ .width = .fixed(navigation.sidebar), .height = .grow } else .{ .width = .grow },
                .padding = .all(tokens.space(.m)),
            },
            .decoration = .{ .background = tokens.colors.get(.idle).get(.surface_chrome) },
        });
        defer ui.close();
        switch (navigation) {
            .none => {},
            .sidebar => _ = kit.widgets.navigationList(ui, .of("places"), &places, &app.shown, .{ .label = "Screens" }),
            .menu => _ = kit.widgets.dropdown(ui, .of("places.menu"), &app.shown, &titles, .{ .label = "Screen", .width = .grow }),
        }
    }
};
