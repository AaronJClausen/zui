const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .unread_messages = .{ .plural = "count", .one = "{count:text} unread message", .other = "{count:text} unread messages" } } } });

export fn size() usize {
    return @sizeOf(Messages);
}
