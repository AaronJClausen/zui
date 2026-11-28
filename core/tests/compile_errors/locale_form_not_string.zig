const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .unread_messages = .{ .plural = "count", .one = 1, .other = "{count:int} unread" } } } });

export fn size() usize {
    return @sizeOf(Messages);
}
