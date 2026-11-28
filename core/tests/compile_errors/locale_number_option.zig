const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .depth = "{depth:number.9} m" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
