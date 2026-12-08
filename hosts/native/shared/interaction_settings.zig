const std = @import("std");
const zui = @import("zui");

/// Null where the platform gives no value, which is never sent.
pub const InteractionSettings = struct {
    hour_cycle: ?zui.HourCycle = null,
    first_weekday: ?zui.Weekday = null,
    ui_font: ?zui.UiFont = null,
    double_click_seconds: ?f32 = null,
    double_click_distance: ?f32 = null,
    drag_threshold: ?f32 = null,
    caret_blink_seconds: ?f32 = null,
    wheel_scroll: ?zui.WheelScroll = null,
    key_repeat_delay_seconds: ?f32 = null,
    /// 0 where keys do not repeat.
    key_repeat_interval_seconds: ?f32 = null,
    scroll_bars: ?zui.ScrollBars = null,

    pub fn includes(setting: std.meta.Tag(zui.EnvironmentChange)) bool {
        inline for (std.meta.fields(InteractionSettings)) |field| if (setting == @field(std.meta.Tag(zui.EnvironmentChange), field.name)) return true;
        return false;
    }

    /// A pushed `ui_font`'s family points into `current`.
    pub fn deliverChanges(
        reported: *const InteractionSettings,
        current: *const InteractionSettings,
        context: anytype,
        comptime push: fn (@TypeOf(context), zui.EnvironmentChange) void,
    ) bool {
        var changed = false;
        inline for (std.meta.fields(InteractionSettings)) |field| {
            if (@field(current, field.name)) |*value| if (!std.meta.eql(@field(reported, field.name), value.*)) {
                push(context, if (comptime std.mem.eql(u8, field.name, "ui_font"))
                    .{ .ui_font = .{ .family = value.family(), .size = value.size } }
                else
                    @unionInit(zui.EnvironmentChange, field.name, value.*));
                changed = true;
            };
        }
        return changed;
    }
};

/// Null for a family that is not UTF-8.
pub fn uiFont(family: []const u8, size: f32) ?zui.UiFont {
    if (!std.unicode.utf8ValidateSlice(family)) return null;
    var environment: zui.Environment = .{};
    environment.apply(.{ .ui_font = .{ .family = family, .size = size } });
    return environment.ui_font;
}

const testing = std.testing;

const Applied = struct {
    environment: zui.Environment = .{},
    count: usize = 0,

    fn push(self: *Applied, change: zui.EnvironmentChange) void {
        self.environment.apply(change);
        self.count += 1;
    }
};

test "only settings with a value are sent, each once until it changes" {
    var applied: Applied = .{};
    const none: InteractionSettings = .{};
    try testing.expect(!InteractionSettings.deliverChanges(&none, &none, &applied, Applied.push));

    const first: InteractionSettings = .{
        .hour_cycle = .h23,
        .first_weekday = .sunday,
        .ui_font = uiFont("Adwaita Sans", 14),
        .wheel_scroll = .page,
        .caret_blink_seconds = 0,
    };
    try testing.expect(InteractionSettings.deliverChanges(&none, &first, &applied, Applied.push));
    try testing.expectEqual(5, applied.count);
    try testing.expectEqual(zui.HourCycle.h23, applied.environment.hour_cycle.?);
    try testing.expectEqual(zui.Weekday.sunday, applied.environment.first_weekday.?);
    try testing.expectEqualStrings("Adwaita Sans", applied.environment.ui_font.family());
    try testing.expectEqual(zui.WheelScroll.page, applied.environment.wheel_scroll);

    var second = first;
    second.ui_font = uiFont("Adwaita Sans", 16);
    second.hour_cycle = null;
    applied.count = 0;
    try testing.expect(InteractionSettings.deliverChanges(&first, &second, &applied, Applied.push));
    try testing.expectEqual(1, applied.count);
    try testing.expectEqual(@as(f32, 16), applied.environment.ui_font.size);
    try testing.expectEqual(zui.HourCycle.h23, applied.environment.hour_cycle.?);
}

test "a font family that is not UTF-8 is none" {
    try testing.expectEqual(null, uiFont("\xff", 12));
}
