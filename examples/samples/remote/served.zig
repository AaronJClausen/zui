const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_appearance = @import("zui_appearance");
const zui_wire = @import("zui_wire");
const ui_types = @import("ui.zig");

/// A thermostat panel, run in one process and drawn by a viewer in
/// another. Nothing in it knows about the connection: `zui_app` runs it on
/// a `zui_wire.Host`, and whoever starts the session attaches one.
///
/// ```zig
/// try session.start(.{ .gpa = gpa, .io = io }, .{});
/// try session.host.attach(gpa, try server.accept(io));
/// while (try session.frame()) {}
/// ```
pub const Served = struct {
    pub const Ui = ui_types.Ui;
    pub const Host = zui_wire.Host(Ui);
    pub const Renderer = zui_wire.Renderer(Ui);
    pub const Text = ui_types.Text;

    pub const cooler_id: zui.Id = .of("thermostat.cooler");
    pub const warmer_id: zui.Id = .of("thermostat.warmer");
    pub const eco_id: zui.Id = .of("thermostat.eco");

    const coldest_tenths = 120;
    const warmest_tenths = 300;
    const room_tenths = 195;

    target_tenths: u16 = 210,
    eco: bool = false,
    designs: [1]zui.design.Design = undefined,
    appearance: zui_appearance.State(ui_types.Tokens) = undefined,

    pub fn init(app: *Served, start: zui_app.Start(Served)) !void {
        try app.setUp(start.text);
        start.host.fingerprint = zui_wire.fingerprintOf(start.text);
    }

    /// Everything `init` does but the stream's fingerprint, for a test or a look without a host.
    pub fn setUp(app: *Served, text: *ui_types.Text) !void {
        app.* = .{};
        app.designs = .{try ui_types.design(text)};
        app.appearance = .{ .designs = &app.designs };
    }

    pub fn zuiDeclare(app: *Served, ui: *Ui) void {
        app.declare(ui);
    }

    pub fn declare(app: *Served, ui: *Ui) void {
        _ = app.appearance.follow(ui.environment());
        const tokens = &app.appearance.tokens;
        const widgets: ui_types.Widgets = .{ .skin = .{ .tokens = tokens } };
        ui.open(.{
            .id = .of("window"),
            .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(tokens.space(.l)), .child_gap = tokens.space(.m) },
            .decoration = .{ .background = tokens.colors.get(.idle).get(.background) },
        });
        defer ui.close();

        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_alignment = .{ .y = .center } } });
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
        widgets.labelWith(ui, "Thermostat", .{ .role = .headline });
        ui.close();
        const heating = app.target_tenths > room_tenths;
        widgets.badge(ui, .of("thermostat.state"), if (heating) "Heating" else "Idle", .{ .tone = if (heating) .warning else .neutral });
        ui.close();

        var line: [48]u8 = undefined;
        widgets.labelWith(ui, std.fmt.bufPrint(&line, "Target {d}.{d} degrees", .{ app.target_tenths / 10, app.target_tenths % 10 }) catch unreachable, .{ .role = .title });
        widgets.labelWith(ui, std.fmt.bufPrint(&line, "The room is {d}.{d} degrees", .{ room_tenths / 10, room_tenths % 10 }) catch unreachable, .{ .tone = .muted });

        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = tokens.space(.s) } });
        defer ui.close();
        if (widgets.button(ui, cooler_id, "Cooler", .{ .variant = .secondary, .disabled = app.target_tenths <= coldest_tenths })) app.target_tenths -= 5;
        if (widgets.button(ui, warmer_id, "Warmer", .{ .variant = .secondary, .disabled = app.target_tenths >= warmest_tenths })) app.target_tenths += 5;
        _ = widgets.toggle(ui, eco_id, "Eco mode", &app.eco, .{});
    }
};
