const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = @import("locale_fixtures/en.zon") }, .runtime = .{ .bytes = 1024 } });

export fn size() usize {
    return @sizeOf(Messages);
}
