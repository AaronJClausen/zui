const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .unread_messages = "Unread" }, .fr = .{ .unread_messages = "Non lus", .unread_mesages = "Non lus" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
