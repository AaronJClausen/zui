const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .window_title = "Harbor" }, .tlh = .{ .window_title = "Duj" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
