const zui = @import("zui");
const zui_appearance = @import("zui_appearance");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const zui_widgets_views = @import("zui_widgets_views");
const ui_types = @import("ui.zig");
const Work = @import("work.zig").Work;

const Ui = ui_types.Ui;
const Widgets = ui_types.Widgets;

pub const Appearance = zui_appearance.State(ui_types.Tokens);

/// What every screen and component draws with, made anew each frame.
pub const Kit = struct {
    widgets: Widgets,
    tokens: *const ui_types.Tokens,
    appearance: *Appearance,
    work: *Work,
    notices: *zui_widgets.ToastQueue,
    /// The width and height the screen has, beside the navigation.
    room: [2]f32,
    text_scale: f32,

    pub fn data(kit: Kit) zui_widgets_data.Data(Ui, zui_widgets.DesignSkin(Ui)) {
        return zui_widgets_data.of(kit.widgets);
    }

    pub fn views(kit: Kit) @TypeOf(zui_widgets_views.of(@as(Widgets, undefined))) {
        return zui_widgets_views.of(kit.widgets);
    }

    /// Whether content that needs `width` at normal text size has it here.
    /// Choose an arrangement by this, never by the kind of device.
    pub fn fits(kit: Kit, width: f32) bool {
        return kit.room[0] >= width * kit.text_scale;
    }

    /// A screen that scrolls as one; close it with `end`.
    pub fn page(kit: Kit, ui: *Ui, id: zui.Id, title: []const u8) Widgets.ScrollArea {
        const area = kit.widgets.scrollArea(ui, id, .{ .label = title, .padding = kit.pagePadding(), .child_gap = kit.tokens.space(.l) });
        kit.heading(ui, title);
        return area;
    }

    /// A screen that fills its room, whose parts scroll by themselves;
    /// close it with `ui.close()`.
    pub fn filledPage(kit: Kit, ui: *Ui, id: zui.Id, title: []const u8) void {
        ui.open(.{ .id = id, .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = kit.pagePadding(), .child_gap = kit.tokens.space(.l) } });
        kit.heading(ui, title);
    }

    pub fn heading(kit: Kit, ui: *Ui, title: []const u8) void {
        ui.open(.{ .semantics = .{ .role = .heading, .label = title }, .layout = .{ .sizing = .{ .width = .grow } } });
        kit.widgets.labelWith(ui, title, .{ .role = .headline, .wrap = .words });
        ui.close();
    }

    fn pagePadding(kit: Kit) zui.Edges {
        return .all(kit.tokens.space(if (kit.fits(480)) .xl else .l));
    }
};
