const zui_stats = @import("zui_stats");

export fn entry() usize {
    return @sizeOf(zui_stats.Sample(.off));
}
