const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

pub const Screen = struct {
    pub const title = "Blank";

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("blank"), title);
        defer page.end(ui);
        _ = kit.widgets.emptyState(ui, .of("blank.empty"), .{
            .icon = .info,
            .title = "Nothing here yet",
            .message = "Say what belongs here, and offer the first step.",
        });
    }
};
