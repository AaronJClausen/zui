const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{
    .en = .{ .unread_messages = .{ .plural = "count", .one = "{count:int} unread message", .few = "{count:int} unread messages", .other = "{count:int} unread messages" } },
} });

export fn size() usize {
    return @sizeOf(Messages);
}
