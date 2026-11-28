const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .window_title = "Harbor\xff" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
