const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{
    .en = .{ .unread_messages = .{ .plural = "count", .one = "{count:int} unread message", .other = "{count:int} unread messages" } },
    .fr = .{ .unread_messages = .{ .plural = "count", .one = "{count:int} message non lu", .other = "{count:int} messages non lus" } },
} });

export fn size() usize {
    return @sizeOf(Messages);
}
