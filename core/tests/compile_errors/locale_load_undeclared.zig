const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = @import("locale_fixtures/en.zon"), .fr = @import("locale_fixtures/fr.zon") }, .runtime = .{ .locales = .{ .de, .ja } } });

export fn show(messages: *Messages) usize {
    messages.load(.nl, "") catch return 1;
    return 0;
}
