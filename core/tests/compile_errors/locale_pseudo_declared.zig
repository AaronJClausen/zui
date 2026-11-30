const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{ .en = @import("locale_fixtures/en.zon"), .@"en-XA" = @import("locale_fixtures/en.zon") },
    .pseudo = true,
});

export fn size() usize {
    return @sizeOf(Messages);
}
