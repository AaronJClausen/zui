const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = @import("locale_fixtures/en.zon"), .fr = .{ .window_title = "Port", .greeting = "Bon retour, {name:text.32}", .last_sync = "{when:datetime}" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
