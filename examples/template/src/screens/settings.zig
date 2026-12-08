const zui = @import("zui");
const zui_appearance = @import("zui_appearance");
const zui_design = @import("zui_design");
const zui_widgets = @import("zui_widgets");
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

pub const Screen = struct {
    pub const title = "Settings";

    const offered: []const zui_design.Setting = &.{ .theme, .density, .contrast, .text_scale, .reduced_motion };

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("settings"), title);
        defer page.end(ui);
        const appearance = zui_appearance.of(kit.widgets);
        if (kit.fits(560)) {
            _ = appearance.panel(ui, .of("settings.appearance"), offered, kit.appearance);
            return;
        }
        const controls = kit.widgets.scrollArea(ui, .of("settings.controls"), .{ .label = title, .axis = .horizontal, .height = .fit });
        defer controls.end(ui);
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .{ .rule = .grow, .amount = 1, .min = 320 * kit.text_scale } }, .child_gap = kit.tokens.space(.l) } });
        defer ui.close();
        inline for (offered) |setting| {
            kit.widgets.labelWith(ui, comptime zui_widgets.labelFromIdentifier(@tagName(setting)), .{ .role = .label_strong });
            _ = appearance.setting(ui, zui.Id.of("settings.appearance").child(@tagName(setting)), setting, kit.appearance);
        }
    }
};
