const zui_appearance = @import("zui_appearance");
const zui_design = @import("zui_design");
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

pub const Screen = struct {
    pub const title = "Settings";

    const offered: []const zui_design.Setting = &.{ .theme, .density, .contrast, .text_scale, .reduced_motion };

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("settings"), title);
        defer page.end(ui);
        _ = zui_appearance.of(kit.widgets).panel(ui, .of("settings.appearance"), offered, kit.appearance);
    }
};
