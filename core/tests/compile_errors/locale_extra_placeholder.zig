const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .greeting = "Welcome back, {name:text.32}" }, .fr = .{ .greeting = "Bon retour, {nom:text.32}{name:text.32}" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
