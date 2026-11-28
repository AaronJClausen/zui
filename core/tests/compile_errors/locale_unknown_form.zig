const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .unread_messages = .{ .plural = "count", .lots = "{count:int} unread", .other = "{count:int} unread" } } } });

export fn size() usize {
    return @sizeOf(Messages);
}
