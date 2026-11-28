const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .unread_messages = "{count:int.2} unread" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
