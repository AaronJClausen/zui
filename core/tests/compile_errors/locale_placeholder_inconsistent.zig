const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .greeting = "{name:text} and {name:int}" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
