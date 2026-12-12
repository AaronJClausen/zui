const std = @import("std");
const zui = @import("zui");
const zui_appearance = @import("zui_appearance");
const zui_reflect = @import("zui_reflect");
const zui_widgets = @import("zui_widgets");
const personalities = @import("personalities.zig");
const settings_file = @import("settings.zig");
const ui_types = @import("ui.zig");

const Settings = settings_file.Settings;

/// The settings screen of an application, over a settings file in ZON.
/// It points into itself, so it stays where `init` found it.
pub const App = struct {
    pub const Ui = ui_types.Ui;
    pub const Text = ui_types.Text;

    pub const save_id: zui.Id = .of("settings.save");
    pub const reload_id: zui.Id = .of("settings.reload");
    pub const defaults_id: zui.Id = .of("settings.defaults");
    pub const replace_id: zui.Id = zui.Id.of("settings.problem").child("action");

    directory: std.Io.Dir,
    path: []const u8,
    settings: Settings,
    /// What the file holds; null while there is no file, or none that can be read.
    on_disk: ?Settings,
    problem: ?settings_file.Problem,
    save_failure: ?anyerror,
    save_requested: bool,
    reload_requested: bool,
    designs: [2]zui.design.Design,
    appearance: zui_appearance.State(ui_types.Tokens),
    notice_storage: [4]zui_widgets.ToastEntry,
    notices: zui_widgets.ToastQueue,

    pub fn init(app: *App, text: *ui_types.Text, io: std.Io, directory: std.Io.Dir, path: []const u8) !void {
        app.* = .{
            .directory = directory,
            .path = path,
            .settings = .{},
            .on_disk = null,
            .problem = null,
            .save_failure = null,
            .save_requested = false,
            .reload_requested = false,
            .designs = try personalities.designs(text),
            .appearance = .{ .designs = &app.designs },
            .notice_storage = undefined,
            .notices = .init(&app.notice_storage),
        };
        app.reload(io);
    }

    pub fn declare(app: *App, ui: *Ui) void {
        app.followSettings(ui);
        const tokens = &app.appearance.tokens;
        const widgets: ui_types.Widgets = .{ .skin = .{ .tokens = tokens, .personality = app.settings.personality } };
        if (ui.chordPressed(.{ .key = .s, .modifiers = .{ .control = true } }) and app.canSave()) app.save_requested = true;

        ui.open(.{
            .id = .of("window"),
            .layout = .{ .sizing = .grow_both, .padding = .all(tokens.space(.l)), .child_alignment = .{ .x = .center } },
            .decoration = .{ .background = tokens.colors.get(.idle).get(.background) },
        });
        defer ui.close();
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .{ .rule = .grow, .amount = 1, .max = 640 }, .height = .grow }, .child_gap = tokens.space(.m) } });
        defer ui.close();

        ui.open(.{ .semantics = .{ .role = .heading, .label = "Settings" }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
        widgets.labelWith(ui, "Settings", .{ .role = .headline });
        widgets.labelWith(ui, std.fs.path.basename(app.path), .{ .role = .code, .tone = .muted });
        ui.close();

        app.declareProblems(ui, widgets);
        const fields = widgets.scrollArea(ui, .of("settings.scroll"), .{ .label = "Settings" });
        _ = zui_reflect.inspector(widgets, ui, .of("settings.fields"), &app.settings);
        fields.end(ui);
        app.declareActions(ui, widgets);
        _ = widgets.toasts(ui, .of("settings.notices"), &app.notices);
    }

    /// Reads and writes the file, which a frame's declaration must not.
    pub fn afterFrame(app: *App, io: std.Io) void {
        if (app.reload_requested) app.reload(io);
        if (app.save_requested) app.save(io);
    }

    pub fn isSaved(app: *const App) bool {
        return if (app.on_disk) |on_disk| std.meta.eql(on_disk, app.settings) else false;
    }

    /// The file is only written over when it is one the app could read, or
    /// when the person asked to replace one it could not.
    fn canSave(app: *const App) bool {
        return app.problem == null and !app.isSaved();
    }

    fn followSettings(app: *App, ui: *Ui) void {
        const personality: usize = @intFromEnum(app.settings.personality);
        if (app.appearance.chosen_design != personality) app.appearance.chooseDesign(personality);
        app.appearance.choices.theme = switch (app.settings.theme) {
            .system => null,
            .light => .light,
            .dark => .dark,
        };
        _ = app.appearance.follow(ui.environment());
    }

    fn declareProblems(app: *App, ui: *Ui, widgets: ui_types.Widgets) void {
        if (app.problem) |*problem| {
            const shown = widgets.banner(ui, .of("settings.problem"), .{ .tone = .danger, .title = "The settings file cannot be read", .message = problem.text(), .action = "Replace it" });
            if (shown.acted) app.save_requested = true;
        }
        if (app.save_failure) |failure| {
            const shown = widgets.banner(ui, .of("settings.failure"), .{ .tone = .danger, .title = "The settings could not be saved", .message = @errorName(failure), .dismissible = true });
            if (shown.dismissed) app.save_failure = null;
        }
    }

    fn declareActions(app: *App, ui: *Ui, widgets: ui_types.Widgets) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = app.appearance.tokens.space(.s), .child_alignment = .{ .y = .center } } });
        defer ui.close();
        if (widgets.button(ui, save_id, "Save", .{ .disabled = !app.canSave() })) app.save_requested = true;
        if (widgets.button(ui, reload_id, "Reload", .{ .variant = .secondary })) app.reload_requested = true;
        if (widgets.button(ui, defaults_id, "Defaults", .{ .variant = .secondary })) app.settings = .{};
        widgets.labelWith(ui, if (app.on_disk == null) "Not saved yet" else if (app.isSaved()) "Saved" else "Unsaved changes", .{ .role = .caption, .tone = .muted });
    }

    fn reload(app: *App, io: std.Io) void {
        app.reload_requested = false;
        switch (settings_file.load(io, app.directory, app.path)) {
            .settings => |loaded| {
                app.settings = loaded;
                app.on_disk = loaded;
                app.problem = null;
            },
            .missing => {
                app.on_disk = null;
                app.problem = null;
            },
            .problem => |problem| {
                app.on_disk = null;
                app.problem = problem;
            },
        }
    }

    fn save(app: *App, io: std.Io) void {
        app.save_requested = false;
        settings_file.save(io, app.directory, app.path, app.settings) catch |failure| {
            app.save_failure = failure;
            return;
        };
        app.save_failure = null;
        app.problem = null;
        app.on_disk = app.settings;
        _ = app.notices.push(.{ .message = "Settings saved", .tone = .success });
    }
};
