const std = @import("std");
const zui = @import("zui");
const zui_widgets_views = @import("zui_widgets_views");
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

const Measure = struct { name: []const u8, value: f32, widest: []const u8, unit: []const u8, history: []const f32 };

const sample_measures = [_]Measure{
    .{ .name = "Orders", .value = 128, .widest = "9999", .unit = "today", .history = &.{ 90, 96, 110, 104, 118, 121, 128 } },
    .{ .name = "Waiting", .value = 7, .widest = "9999", .unit = "orders", .history = &.{ 12, 9, 14, 11, 8, 9, 7 } },
    .{ .name = "Packing time", .value = 14, .widest = "9999", .unit = "min", .history = &.{ 19, 18, 18, 16, 15, 15, 14 } },
};

const days = [_][]const u8{ "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" };
const sample_week = [_]zui_widgets_views.Series{
    .{ .name = "Orders", .values = sample_measures[0].history },
    .{ .name = "Waiting", .values = sample_measures[1].history },
};

/// The few numbers that decide what to do next, then how they got there.
pub const Screen = struct {
    pub const title = "Dashboard";

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("dashboard"), title);
        defer page.end(ui);

        const in_a_row = kit.fits(600);
        ui.open(.{ .layout = .{ .direction = if (in_a_row) .left_to_right else .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = kit.tokens.space(.m) } });
        for (sample_measures, 0..) |measure, index| declareMeasure(ui, kit, .indexed("dashboard.measure", index), measure, if (in_a_row) .grow_equal else .grow);
        ui.close();

        _ = kit.widgets.card(ui, .of("dashboard.week"), .{});
        kit.widgets.cardTitle(ui, "This week");
        _ = kit.views().chart(ui, .of("dashboard.week.chart"), &sample_week, .{ .x_labels = &days, .label = "Orders and waiting orders this week" });
        ui.close();
    }

    fn declareMeasure(ui: *Ui, kit: Kit, id: zui.Id, measure: Measure, width: zui.Sizing) void {
        _ = kit.widgets.card(ui, id, .{ .width = width });
        defer ui.close();
        kit.widgets.labelWith(ui, measure.name, .{ .role = .label, .tone = .muted });
        kit.widgets.readout(ui, id.child("value"), .{ .widest = measure.widest, .unit = measure.unit, .label = measure.name }, "{d:.0}", .{measure.value});
        kit.views().sparkline(ui, id.child("history"), measure.history, .{ .label = measure.name });
    }
};
