const zui_stats = @import("zui_stats");

const Fonts = struct {};

comptime {
    _ = zui_stats.ZoneTimer(Fonts);
}
