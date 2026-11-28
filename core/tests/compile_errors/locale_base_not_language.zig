const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .de, .languages = .{ .en = @import("locale_fixtures/en.zon"), .fr = @import("locale_fixtures/fr.zon") } });

export fn size() usize {
    return @sizeOf(Messages);
}
