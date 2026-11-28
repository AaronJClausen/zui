const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = @import("locale_fixtures/en.zon") }, .runtime = .{ .locales = .{.de}, .bytes_per_locale = 100 } });

export fn size() usize {
    return @sizeOf(Messages);
}
